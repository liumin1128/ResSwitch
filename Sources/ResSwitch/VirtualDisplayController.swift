import CGVirtualDisplayBridge
import CoreGraphics
import Foundation

enum VirtualDisplayError: LocalizedError {
    case busy
    case createFailed
    case applyFailed
    case notOnline
    case modeNotApplied
    case modeUnavailable
    case switchReverted
    case rollbackFailed
    case lastDisplay
    case terminating

    var errorDescription: String? {
        switch self {
        case .busy:
            return "Switch in progress"
        case .createFailed:
            return "Couldn't create the virtual display"
        case .applyFailed:
            return "Couldn't configure the virtual display"
        case .notOnline:
            return "Virtual display didn't come online"
        case .modeNotApplied:
            return "Resolution didn't apply"
        case .modeUnavailable:
            return "This resolution isn’t available on the current display."
        case .switchReverted:
            return "Couldn’t switch resolutions. Your previous mode was restored."
        case .rollbackFailed:
            return "Couldn’t verify the previous resolution"
        case .lastDisplay:
            return "This is the only display"
        case .terminating:
            return "ResSwitch is quitting"
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .busy:
            return "Wait for it to finish."
        case .createFailed, .applyFailed:
            return "Keep a backup display connected before quitting ResSwitch or restarting the Mac."
        case .notOnline:
            return "Try again. Restart the Mac if it keeps failing."
        case .modeNotApplied:
            return "Set any screen-sharing or virtual display app to the same resolution, then try again."
        case .modeUnavailable:
            return "Keep this display or rebuild it to load the new resolution."
        case .switchReverted:
            return "You can keep using this display or rebuild it at the requested resolution."
        case .rollbackFailed:
            return "The original display is still reserved. Check the display settings before trying again."
        case .lastDisplay:
            return "Connect a display first."
        case .terminating:
            return "Wait for it to finish."
        }
    }
}

/// Preset changes keep the device alive. Only an explicit rebuild prepares
/// a replacement while the previous display is still usable.
/// Only the active, provisioning and pending records retain display devices.
/// Verification callbacks capture just DisplayTarget so they cannot defer
/// teardown until after the post-retirement mode check.
final class VirtualDisplayController {
    static let shared = VirtualDisplayController()

    private struct Screen {
        let device: VirtualDisplayDevice
        var target: DisplayTarget
        let bornAt: TimeInterval
        var id: CGDirectDisplayID { target.id }
    }

    private let backend: DisplayBackend
    private let physical: PhysicalDisplays
    private let configurationQueue = DispatchQueue(label: "com.liumin.resswitch.physical")
    private var restoreRequests: [Completion] = []
    enum PhysicalState { case normal, disabling, virtualOnly, restoring, recoveryNeeded }
    private(set) var physicalState: PhysicalState = .normal
    var needsPhysicalRestore: Bool { physicalState != .normal }
    var physicalDisplayBlocker: PhysicalDisplayError? {
        guard physical.supported else { return .unsupported }
        guard !isTerminating, !needsPhysicalRestore, verifiedPreset != nil else { return .unsafeTarget }
        return physical.hasPhysicalDisplay ? nil : .noPhysicalDisplays
    }
    private let defaults: UserDefaults
    private let additionalPresets: [Preset]
    private let minimumLifetime: TimeInterval
    private let modeStabilityWindow: TimeInterval
    private let modeRecoveryTimeout: TimeInterval
    private let maxModeApplyAttempts = 3

    private var active: Screen?
    private var provisioning: Screen?
    private var pending: [Screen] = []
    private var reconfigurationWorkItem: DispatchWorkItem?
    private var staleConfirmationWorkItem: DispatchWorkItem?
    private var terminationCompletion: (() -> Void)?
    private var terminationFailure: ((Error) -> Void)?
    private var terminationDeadline: DispatchTime?
    private var observationGeneration = 0
    private var observedMode: DisplayModeSize?
    private var wakeTarget: CGDirectDisplayID?
    private var initialLayout: [DisplayPlacement] = []
    private var observesReconfiguration = false
    private var readingMode = false
    private var refreshAfterRead = false

    var activePreset: Preset? { active?.target.preset }
    var displayID: CGDirectDisplayID? { active?.id }
    var activeTarget: DisplayTarget? { active?.target }

    /// Owning a display does not imply the requested mode is still in effect.
    var verifiedPreset: Preset? {
        guard !isBusy, let preset = activePreset,
              observedMode == DisplayModeSize(preset) else { return nil }
        return preset
    }

    private(set) var isBusy = false {
        didSet {
            observationGeneration += 1
            if isBusy {
                staleConfirmationWorkItem?.cancel()
                wakeTarget = nil
            }
            stateDidChange?()
        }
    }
    private(set) var isTerminating = false {
        didSet { stateDidChange?() }
    }
    var stateDidChange: (() -> Void)?

    private convenience init() {
        self.init(backend: DisplayBackend(), defaults: .standard)
        observesReconfiguration = CGDisplayRegisterReconfigurationCallback(displayReconfigurationCallback, nil) == .success
    }

    init(
        backend: DisplayBackend,
        defaults: UserDefaults,
        physical: PhysicalDisplays = PhysicalDisplays(),
        minimumLifetime: TimeInterval = 2.5,
        modeStabilityWindow: TimeInterval = 0.8,
        modeRecoveryTimeout: TimeInterval = 6,
        additionalPresets: [Preset] = []
    ) {
        self.backend = backend
        self.defaults = defaults
        self.additionalPresets = additionalPresets
        self.physical = physical
        self.minimumLifetime = minimumLifetime
        self.modeStabilityWindow = modeStabilityWindow
        self.modeRecoveryTimeout = modeRecoveryTimeout
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    // MARK: - State

    var statusTitle: String {
        if isTerminating { return "Quitting…" }
        switch physicalState {
        case .disabling: return "Turning off physical displays…"
        case .restoring: return "Restoring physical displays…"
        case .recoveryNeeded: return "Physical displays · Retry restoration"
        default: break
        }
        if isBusy { return "Switching…" }
        guard let preset = activePreset else { return "No virtual display" }
        guard let observedMode else { return "Resolution unverified · Select preset to retry" }
        guard verifiedPreset != nil else {
            return "Changed · \(observedMode) · Select preset to restore"
        }
        let scale = preset.usesHiDPI ? " · HiDPI" : ""
        let name = preset.isCustom ? "\(preset.name) · " : ""
        let status = physicalState == .virtualOnly ? "Virtual Only" : "On"
        return "\(status) · \(name)\(preset.pixelLabel)\(scale)"
    }

    private var ownedIDs: [CGDirectDisplayID] {
        [active?.id, provisioning?.id].compactMap { $0 } + pending.map(\.id)
    }

    /// Treat an unreadable list conservatively. A retiring screen also
    /// disappears on quit, so it cannot count as a backup.
    var isSoleOnlineDisplay: Bool {
        let owned = ownedIDs
        return !owned.isEmpty && backend.onlineIDs().allSatisfy { owned.contains($0) }
    }

    var hasOnlineDisplay: Bool {
        ownedIDs.contains(where: backend.isOnline) || !backend.onlineIDs().isEmpty
    }

    var canClose: Bool { active != nil && !isBusy && !isTerminating }

    /// Ordinary mode changes can come from the System Settings picker. Show
    /// the real state without continually fighting the user's scale choice.
    func refreshState() {
        guard !isTerminating, !isBusy, let target = active?.target else { return }
        if readingMode {
            refreshAfterRead = true
            return
        }
        observationGeneration += 1
        let generation = observationGeneration
        let id = target.id
        staleConfirmationWorkItem?.cancel()
        if backend.isOnline(id) {
            guard !backend.isAsleep(id) else { return }
            if physicalState == .virtualOnly, !physical.stillIsolated(target) {
                // Reconnecting a physical display is an escape route. Never
                // silently blank a newly attached screen.
                restorePhysicalDisplays()
                return
            }
            readingMode = true
            backend.readMode(target, fresh: false) { [weak self] mode in
                guard let self else { return }
                self.readingMode = false
                if self.refreshAfterRead {
                    self.refreshAfterRead = false
                    return self.refreshState()
                }
                guard !self.isTerminating, self.observationGeneration == generation,
                      self.observedMode != mode else { return }
                self.observedMode = mode
                self.stateDidChange?()
            }
            return
        }

        // A topology change can transiently omit a display. Never retire the
        // last screen or a replacement that reused the same numeric ID.
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.isTerminating, self.observationGeneration == generation,
                  let stale = self.active, !self.backend.isOnline(id) else { return }
            self.observedMode = nil
            if self.physicalState == .virtualOnly {
                self.restorePhysicalDisplays()
                return
            }
            if !self.isSoleOnlineDisplay {
                self.active = nil
                self.retire(stale)
                NSLog("ResSwitch: virtual display #\(id) disappeared")
            }
            self.stateDidChange?()
        }
        staleConfirmationWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: item)
    }

    func screensWillSleep() {
        // If the user had already selected a different mode, keep it.
        staleConfirmationWorkItem?.cancel()
        if verifiedPreset != nil { wakeTarget = displayID }
    }

    func screensDidWake() {
        guard let id = wakeTarget else { return }
        wakeTarget = nil
        guard !isTerminating, !isBusy, let target = active?.target, target.id == id else { return }
        // A wake is one bounded verification, independent of ordinary
        // reconfiguration notifications from the helper itself.
        restoreMode(target) { result in
            if case .failure(let error) = result {
                NSLog("ResSwitch: wake verification for #\(id) failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Public actions

    typealias Completion = (Result<Void, Error>) -> Void

    func apply(
        _ preset: Preset, captureLayout: Bool = false, rebuild: Bool = false,
        completion: @escaping Completion
    ) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isTerminating else { return completion(.failure(VirtualDisplayError.terminating)) }
        guard !isBusy else { return completion(.failure(VirtualDisplayError.busy)) }
        if captureLayout, active == nil, !needsPhysicalRestore {
            initialLayout = physical.layout()
        }
        isBusy = true

        guard let previous = activeTarget, !rebuild else {
            return replaceDisplay(preset, completion: completion)
        }
        let target = DisplayTarget(id: previous.id, serial: previous.serial, preset: preset)
        switchInPlace(from: previous, to: target, completion: completion)
    }

    /// UU Remote may attach a separate audio stream to the original display.
    /// Never retire that display on mode changes, including retries and failures.
    private func switchInPlace(from previous: DisplayTarget, to target: DisplayTarget,
                               completion: @escaping Completion) {
        backend.probe(target) { [weak self] probe in
            guard let self else { return }
            guard !self.isTerminating else {
                return self.finish(.failure(VirtualDisplayError.terminating), completion)
            }
            guard let probe, let screen = self.active, screen.device.displayID == target.id,
                  self.backend.isOnline(target.id), !self.backend.isAsleep(target.id) else {
                self.observedMode = nil
                return self.finish(.failure(VirtualDisplayError.notOnline), completion)
            }
            guard probe.supportsRequested || probe.current == DisplayModeSize(target.preset) else {
                self.observedMode = probe.current
                return self.finish(.failure(VirtualDisplayError.modeUnavailable), completion)
            }
            self.observedMode = nil
            self.verify(target, singleWrite: true, timeout: self.modeRecoveryTimeout) { [weak self] result in
                guard let self else { return }
                guard !self.isTerminating else {
                    return self.finish(.failure(VirtualDisplayError.terminating), completion)
                }
                guard case .success = result, self.active?.device.displayID == target.id else {
                    return self.rollBack(previous, mode: probe.current, completion: completion)
                }
                self.active?.target = target
                self.observedMode = DisplayModeSize(target.preset)
                self.finish(.success(()), completion)
            }
        }
    }

    /// Restore the user's actual mode, including any manual scale, with
    /// at most one mode write and no change to the display's advertised list.
    private func rollBack(_ previous: DisplayTarget, mode: DisplayModeSize,
                          completion: @escaping Completion) {
        backend.probe(previous) { [weak self] probe in
            guard let self else { return }
            guard !self.isTerminating else {
                return self.finish(.failure(VirtualDisplayError.terminating), completion)
            }
            guard probe != nil, let screen = self.active, screen.device.displayID == previous.id,
                  self.backend.isOnline(previous.id), !self.backend.isAsleep(previous.id) else {
                return self.finish(.failure(VirtualDisplayError.rollbackFailed), completion)
            }
            self.verify(previous, restoring: mode, singleWrite: true, timeout: self.modeRecoveryTimeout) { [weak self] result in
                guard let self else { return }
                guard !self.isTerminating else {
                    return self.finish(.failure(VirtualDisplayError.terminating), completion)
                }
                guard case .success = result else {
                    return self.finish(.failure(VirtualDisplayError.rollbackFailed), completion)
                }
                self.observedMode = mode
                self.finish(.failure(VirtualDisplayError.switchReverted), completion)
            }
        }
    }

    private func restoreMode(_ target: DisplayTarget, completion: @escaping Completion) {
        if !isBusy { isBusy = true }
        verify(target, timeout: modeRecoveryTimeout) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success: self.observedMode = DisplayModeSize(target.preset)
            case .failure: self.observedMode = nil
            }
            self.finish(result, completion)
        }
    }

    private func replaceDisplay(_ preset: Preset, completion: @escaping Completion) {
        let screen: Screen
        do {
            screen = try makeDisplay(preset)
        } catch {
            finish(.failure(error), completion)
            return
        }
        provisioning = screen
        // Check the first available mode immediately. The 2.5 s minimum
        // lifetime constrains release, never when we can correct a bad mode.
        verify(screen.target, readyAt: screen.bornAt + minimumLifetime, timeout: 12) {
            [weak self] result in
            guard let self, let candidate = self.provisioning else { return }
            self.provisioning = nil
            switch result {
            case .failure(let error):
                self.discardFailedScreen(candidate)
                self.finish(.failure(error), completion)

            case .success:
                self.commit(candidate, completion: completion)
            }
        }
    }

    /// A headless Mac may lose its fallback screen the moment the first
    /// virtual display registers. Keep the last usable screen on failure,
    /// but never mark an unverified mode as applied.
    private func discardFailedScreen(_ candidate: Screen) {
        let anotherScreen = backend.onlineIDs().contains { id in
            id != candidate.id && !pending.contains { $0.id == id }
        }
        guard !isTerminating, !anotherScreen, backend.isOnline(candidate.id),
              active.map({ !backend.isOnline($0.id) }) ?? true else {
            retire(candidate)
            return
        }
        if let old = active { retire(old) }
        active = candidate
        observedMode = nil
    }

    private func commit(_ candidate: Screen, completion: @escaping Completion) {
        let oldID = active?.id
        if let old = active { retire(old) }
        active = candidate
        observedMode = nil
        let target = candidate.target
        // Wait for the old ID to leave the online list. Releasing it can
        // cause a second mode change when the new display becomes primary.
        verify(target, retiring: oldID, timeout: modeRecoveryTimeout) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                self.finish(.failure(error), completion)
            case .success:
                self.observedMode = DisplayModeSize(target.preset)
                self.finish(.success(()), completion)
            }
        }
    }

    private func finish(_ result: Result<Void, Error>, _ completion: Completion) {
        isBusy = false
        if case .failure(let error) = result, physicalState == .virtualOnly,
           (error as? VirtualDisplayError) != .switchReverted,
           (error as? VirtualDisplayError) != .modeUnavailable {
            restorePhysicalDisplays()
        }
        restoreIfIdle()
        completion(result)
    }

    // MARK: - Physical displays

    func useVirtualDisplayOnly(completion: @escaping Completion) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isTerminating else { return completion(.failure(VirtualDisplayError.terminating)) }
        guard !isBusy else { return completion(.failure(VirtualDisplayError.busy)) }
        if let blocker = physicalDisplayBlocker { return completion(.failure(blocker)) }
        guard let target = activeTarget else { return completion(.failure(PhysicalDisplayError.unsafeTarget)) }
        physicalState = .disabling
        isBusy = true
        backend.readMode(target, fresh: true) { [self] mode in
            guard !isTerminating, restoreRequests.isEmpty, mode == DisplayModeSize(target.preset) else {
                physicalState = .normal
                observedMode = mode
                return finish(.failure(PhysicalDisplayError.unsafeTarget), completion)
            }
            configurationQueue.async { [self] in
                let result = Result { try physical.disable(keeping: target) }
                DispatchQueue.main.async { [self] in
                    if case .failure = result {
                        physicalState = physical.pending ? .recoveryNeeded : .normal
                        return finish(result, completion)
                    }
                    physicalState = .virtualOnly
                    // Removing the primary display can change the frame size.
                    // Recheck it before the user confirms the new desktop.
                    if isTerminating || !restoreRequests.isEmpty {
                        return finish(.success(()), completion)
                    }
                    restoreMode(target, completion: completion)
                }
            }
        }
    }

    /// Coalesce hotkey, close, and quit requests. A request during a switch
    /// runs immediately after the current transaction, before any teardown.
    func restorePhysicalDisplays(completion: @escaping Completion = { _ in }) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard needsPhysicalRestore || physical.pending else { return completion(.success(())) }
        restoreRequests.append(completion)
        restoreIfIdle()
    }

    private func restoreIfIdle() {
        guard !isBusy, !restoreRequests.isEmpty else { return }
        physicalState = .restoring
        isBusy = true
        // During quit, set origins once after the virtual screen is gone.
        let deferLayout = terminationFailure != nil && initialLayout.contains { $0.x == 0 && $0.y == 0 }
        configurationQueue.async { [self] in
            let result = Result { try physical.restore(deferLayout: deferLayout) }
            DispatchQueue.main.async { [self] in
                let requests = restoreRequests
                restoreRequests.removeAll()
                switch result {
                case .success:
                    physicalState = deferLayout && !isTerminating && physical.pending ? .recoveryNeeded : .normal
                case .failure(let error):
                    physicalState = .recoveryNeeded
                    NSLog("ResSwitch: \(error.localizedDescription)")
                }
                isBusy = false
                requests.forEach { $0(result) }
                refreshState()
            }
        }
    }

    func disable(allowingSoleDisplay: Bool = false, completion: @escaping Completion) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !isTerminating else { return completion(.failure(VirtualDisplayError.terminating)) }
        guard !isBusy else { return completion(.failure(VirtualDisplayError.busy)) }
        if needsPhysicalRestore {
            return restorePhysicalDisplays { [self] result in
                if case .failure = result { return completion(result) }
                disable(allowingSoleDisplay: allowingSoleDisplay, completion: completion)
            }
        }
        guard let screen = active else { return completion(.success(())) }
        guard allowingSoleDisplay || !isSoleOnlineDisplay || !hasOnlineDisplay else {
            return completion(.failure(VirtualDisplayError.lastDisplay))
        }
        isBusy = true
        let wait = remainingLifetime(for: screen.bornAt)
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            guard allowingSoleDisplay || !self.isSoleOnlineDisplay || !self.hasOnlineDisplay else {
                return self.finish(.failure(VirtualDisplayError.lastDisplay), completion)
            }
            self.active = nil
            self.observedMode = nil
            self.retire(screen)
            DispatchQueue.main.async {
                self.checkLayoutAfterRelease { result in self.finish(result, completion) }
            }
        }
    }

    /// Releasing the last virtual display may itself move the primary screen.
    /// Wait for WindowServer to settle before comparing against the original
    /// layout. The snapshot lives in memory for one virtual-display session.
    private func checkLayoutAfterRelease(_ completion: @escaping Completion) {
        let layout = initialLayout
        guard !layout.isEmpty else { return completion(.success(())) }
        configurationQueue.asyncAfter(deadline: .now() + physical.releaseDelay) { [self] in
            let result = Result { try physical.finishAfterRelease(layout) }
            DispatchQueue.main.async { [self] in
                if case .success = result { initialLayout = [] }
                completion(result)
            }
        }
    }

    /// Called from applicationShouldTerminate. Gives the active display and any
    /// retired-but-not-yet-released display enough time to settle, so the
    /// process does not release a fresh display too early. The wait is bounded:
    /// a wedged WindowServer must never prevent the app from quitting.
    func prepareForTermination(
        timeout: TimeInterval = 8.0,
        onRestoreFailure: ((Error) -> Void)? = nil,
        completion: @escaping () -> Void
    ) {
        dispatchPrecondition(condition: .onQueue(.main))

        guard terminationCompletion == nil else { return }
        terminationCompletion = completion
        terminationFailure = onRestoreFailure
        isTerminating = true
        staleConfirmationWorkItem?.cancel()
        reconfigurationWorkItem?.cancel()
        backend.cancelModeHelpers(queriesOnly: true)

        let deadline = DispatchTime.now() + max(0.5, timeout)
        terminationDeadline = deadline
        if needsPhysicalRestore {
            restorePhysicalDisplays { [weak self] result in
                guard let self, self.terminationDeadline == deadline else { return }
                if case .failure(let error) = result {
                    self.cancelUnsafeTermination(error)
                } else if self.isSoleOnlineDisplay && self.hasOnlineDisplay {
                    self.cancelUnsafeTermination(VirtualDisplayError.lastDisplay)
                }
            }
        }
        waitForIdleBeforeTermination(deadline: deadline)
    }

    /// Explicit quit can be cancelled. During logout the caller provides no
    /// failure handler, so the deadline and crash-recovery guard still apply.
    private func cancelUnsafeTermination(_ error: Error) {
        guard let failed = terminationFailure else { return }
        terminationCompletion = nil
        terminationFailure = nil
        terminationDeadline = nil
        if physical.pending { physicalState = .recoveryNeeded }
        isTerminating = false
        failed(error)
    }

    private func waitForIdleBeforeTermination(deadline: DispatchTime) {
        // A cancelled quit may have already been retried with a new deadline.
        guard terminationCompletion != nil, terminationDeadline == deadline else { return }

        if isBusy {
            guard DispatchTime.now() < deadline else {
                if terminationFailure != nil {
                    let error: PhysicalDisplayError = needsPhysicalRestore ? .restoreFailed : .layoutFailed
                    return cancelUnsafeTermination(error)
                }
                NSLog("ResSwitch: termination deadline reached while busy; forcing cleanup")
                finishTermination()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.waitForIdleBeforeTermination(deadline: deadline)
            }
            return
        }

        // Also wait for displays that were retired but are still inside their
        // minimum lifetime. Dropping those immediately on quit is exactly the
        // early-release hazard the minimum lifetime exists to prevent.
        let births = [active?.bornAt, provisioning?.bornAt].compactMap { $0 } + pending.map(\.bornAt)
        let wait = births.map { remainingLifetime(for: $0) }.max() ?? 0
        if wait > 0 {
            DispatchQueue.main.asyncAfter(deadline: min(deadline, .now() + wait)) { [weak self] in
                self?.finishTermination()
            }
        } else {
            finishTermination()
        }
    }

    private func finishTermination() {
        guard terminationCompletion != nil, let deadline = terminationDeadline else { return }

        let pendingCount = pending.count
        let canVerify = !isBusy && !needsPhysicalRestore && !initialLayout.isEmpty
        if canVerify, DispatchTime.now() >= deadline, terminationFailure != nil {
            return cancelUnsafeTermination(PhysicalDisplayError.layoutFailed)
        }
        active = nil
        provisioning = nil
        observedMode = nil
        pending.removeAll()
        isBusy = false

        NSLog("ResSwitch: termination cleanup released \(pendingCount) pending display(s)")
        guard canVerify, DispatchTime.now() < deadline else { return completeTermination() }
        checkLayoutAfterRelease { [weak self] result in
            guard let self, self.terminationDeadline == deadline else { return }
            if case .failure(let error) = result, self.terminationFailure != nil {
                return self.cancelUnsafeTermination(error)
            }
            self.completeTermination()
        }
        DispatchQueue.main.asyncAfter(deadline: deadline) { [weak self] in
            guard let self, self.terminationDeadline == deadline else { return }
            if self.terminationFailure != nil { self.cancelUnsafeTermination(PhysicalDisplayError.layoutFailed) }
            else { self.completeTermination() }
        }
    }

    private func completeTermination() {
        backend.cancelModeHelpers()
        if observesReconfiguration {
            CGDisplayRemoveReconfigurationCallback(displayReconfigurationCallback, nil)
            observesReconfiguration = false
        }
        stateDidChange = nil
        let completion = terminationCompletion
        terminationCompletion = nil
        terminationFailure = nil
        terminationDeadline = nil
        completion?()
    }

    // MARK: - Creation

    private func makeDisplay(_ preset: Preset) throws -> Screen {
        let saved = CustomResolutionStore.load(defaults: defaults).compactMap(Preset.custom(definition:))
        let catalog = DisplayModeCatalog(selected: preset, saved: additionalPresets + saved)
        var device: VirtualDisplayDevice?
        var serialUsed: UInt32?
        let reserved = Set(pending.map { $0.target.serial } + [active?.target.serial].compactMap { $0 })
        for serial in DisplayIdentity.serials(for: preset, defaults: defaults) where !reserved.contains(serial) {
            let descriptor = CGVirtualDisplayDescriptor()
            descriptor.name = preset.displayName
            // These bounds are immutable. The actual framebuffer is selected by
            // the modes below, so a 1080p session can grow without a new ID.
            descriptor.maxPixelsWide = UInt32(CustomResolution.maximumWidth)
            descriptor.maxPixelsHigh = UInt32(CustomResolution.maximumHeight)
            descriptor.sizeInMillimeters = catalog.panelSize
            descriptor.vendorID = DisplayIdentity.vendorID
            descriptor.productID = DisplayIdentity.productID
            descriptor.serialNum = serial
            descriptor.whitePoint = CGPoint(x: 0.3125, y: 0.3291)
            descriptor.redPrimary = CGPoint(x: 0.6797, y: 0.3203)
            descriptor.greenPrimary = CGPoint(x: 0.2559, y: 0.6983)
            descriptor.bluePrimary = CGPoint(x: 0.1494, y: 0.0557)

            if let display = backend.create(descriptor) {
                device = display
                serialUsed = serial
                break
            }
            NSLog(
                "ResSwitch: identity 0x%08x still in use for %@; trying next slot",
                serial,
                preset.displayName
            )
        }

        guard let display = device, let serialUsed else {
            throw VirtualDisplayError.createFailed
        }

        let birth = now
        let configured = display.apply(settings(for: catalog))
        let target = DisplayTarget(id: display.displayID, serial: serialUsed, preset: preset)
        let screen = Screen(device: display, target: target, bornAt: birth)
        guard configured else {
            // The object may already be registered even though apply failed.
            // Keep it around for the minimum lifetime so teardown is safe.
            discardFailedScreen(screen)
            throw VirtualDisplayError.applyFailed
        }

        NSLog("ResSwitch: created #\(target.id) \(DisplayModeSize(preset)) serial=\(serialUsed)")
        return screen
    }

    private func settings(for catalog: DisplayModeCatalog) -> CGVirtualDisplaySettings {
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = catalog.hiDPI ? 1 : 0
        settings.modes = catalog.sizes.map {
            CGVirtualDisplayMode(width: UInt32($0.width), height: UInt32($0.height), refreshRate: 60)
        }
        return settings
    }

    // MARK: - Mode verification

    /// Only a confirmed mismatch may trigger a write. A failed read does
    /// not justify changing the display or counting the sample as stable.
    private func verify(
        _ target: DisplayTarget,
        restoring priorMode: DisplayModeSize? = nil,
        singleWrite: Bool = false,
        readyAt: TimeInterval = 0,
        retiring oldID: CGDirectDisplayID? = nil,
        timeout: TimeInterval,
        completion: @escaping Completion
    ) {
        let deadline = now + timeout
        let expected = priorMode ?? DisplayModeSize(target.preset)
        var stableSince: TimeInterval?
        var attempts = 0
        var lastMode: DisplayModeSize?
        var firstSample = true

        func available() -> Bool {
            backend.isOnline(target.id) && !backend.isAsleep(target.id) &&
                !(oldID.map(backend.isOnline) ?? false)
        }

        func next(_ delay: TimeInterval = 0.2) {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { poll() }
        }

        func poll() {
            guard !isTerminating else { return completion(.failure(VirtualDisplayError.terminating)) }
            if now >= deadline {
                NSLog("ResSwitch: #\(target.id) expected \(expected), last read \(lastMode?.description ?? "unavailable")")
                let error: VirtualDisplayError = backend.isOnline(target.id) ? .modeNotApplied : .notOnline
                return completion(.failure(error))
            }
            guard available() else {
                stableSince = nil
                return next()
            }

            let finalSample = now >= readyAt && stableSince.map { now - $0 >= modeStabilityWindow } == true
            backend.readMode(target, fresh: firstSample || finalSample || (singleWrite && attempts > 0)) { [self] mode in
                firstSample = false
                guard !isTerminating else { return completion(.failure(VirtualDisplayError.terminating)) }
                guard now < deadline else { return poll() }
                guard available(), let mode else {
                    stableSince = nil
                    return next()
                }
                lastMode = mode
                if mode == expected {
                    if finalSample { return completion(.success(())) }
                    if stableSince == nil { stableSince = now }
                    return next(readyAt - now > 1 ? 0.5 : 0.2)
                }

                stableSince = nil
                // Wait for a late commit without reissuing the same transaction.
                if singleWrite && attempts > 0 { return next(0.4) }
                guard attempts < maxModeApplyAttempts else {
                    return completion(.failure(VirtualDisplayError.modeNotApplied))
                }
                attempts += 1
                NSLog("ResSwitch: #\(target.id) observed \(mode), restoring \(expected) (\(attempts))")
                backend.setMode(target, to: expected) { applied in
                    firstSample = true
                    next(applied ? 0.15 : 0.5)
                }
            }
        }
        // Let ARC release the previous device and the WindowServer callback
        // that initiated this operation return before reading the first mode.
        DispatchQueue.main.async { poll() }
    }

    // MARK: - Lifetime helpers

    private func remainingLifetime(for birth: TimeInterval) -> TimeInterval {
        max(0, birth + minimumLifetime - now)
    }

    private func retire(_ screen: Screen) {
        pending.append(screen)
        flushPending()
    }

    private func flushPending() {
        let cutoff = now - minimumLifetime
        pending.removeAll { $0.bornAt <= cutoff }
        guard let next = pending.map(\.bornAt).min() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + remainingLifetime(for: next) + 0.1) { [weak self] in
            self?.flushPending()
        }
    }

    // MARK: - Reconfiguration

    fileprivate func scheduleReconfigurationCheck() {
        guard !isTerminating else { return }
        reconfigurationWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.refreshState()
        }
        reconfigurationWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
    }
}

private func displayReconfigurationCallback(
    _ display: CGDirectDisplayID,
    _ flags: CGDisplayChangeSummaryFlags,
    _ userInfo: UnsafeMutableRawPointer?
) {
    DispatchQueue.main.async {
        VirtualDisplayController.shared.scheduleReconfigurationCheck()
    }
}
