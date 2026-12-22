import CGVirtualDisplayBridge
import CoreGraphics
import Foundation
import Testing
@testable import ResSwitch

@Test func matchBothPixelsAndPoints() throws {
    let fourK = try #require(Preset.preset(id: "4k"))
    #expect(DisplayModeSize("1920 1080 3840 2160\n") == DisplayModeSize(fourK))
    #expect(DisplayModeSize("1920 1080 1920 1080") != DisplayModeSize(fourK))
    #expect(DisplayModeSize("3840 2160 3840 2160") != DisplayModeSize(fourK))
    #expect(DisplayModeSize("1920 1080") == nil)
    #expect(DisplayModeSize("1920 -1 3840 2160") == nil)
}

private let wide = Preset.custom(definition: CustomResolutionDefinition(
    id: "test-wide", name: "Wide", width: 3440, height: 1348, hiDPI: false
))!
private let fourByThree = DisplayModeSize("1600 1200 1600 1200")!
private let half = DisplayModeSize("1720 674 1720 674")!

private final class TestDisplay: VirtualDisplayDevice {
    let displayID: CGDirectDisplayID
    let onRelease: (CGDirectDisplayID) -> Void

    init(id: CGDirectDisplayID, onRelease: @escaping (CGDirectDisplayID) -> Void) {
        self.displayID = id
        self.onRelease = onRelease
    }

    func apply(_ settings: CGVirtualDisplaySettings) -> Bool { true }

    deinit { onRelease(displayID) }
}

/// Models WindowServer without registering a display or changing the host.
final class TestBackend: DisplayBackend {
    var modes: [CGDirectDisplayID: DisplayModeSize] = [:]
    var initialModes: [CGDirectDisplayID: DisplayModeSize] = [:]
    var serials: [UInt32] = []
    var writes: [CGDirectDisplayID] = []
    var retired: [CGDirectDisplayID] = []
    var onRetirement: ((CGDirectDisplayID) -> Void)?
    var unavailableReads = 0
    var ignoreWrites = false
    var asleep = false
    var otherDisplays: () -> [CGDirectDisplayID] = { [] }
    var delayedRead: ((@escaping (DisplayModeSize?) -> Void) -> Void)?
    var cancellations: [Bool] = []

    override func cancelModeHelpers(queriesOnly: Bool = false) { cancellations.append(queriesOnly) }

    override func create(_ descriptor: CGVirtualDisplayDescriptor) -> VirtualDisplayDevice? {
        let id = CGDirectDisplayID(serials.count + 1)
        serials.append(descriptor.serialNum)
        let width = Int(descriptor.maxPixelsWide)
        let height = Int(descriptor.maxPixelsHigh)
        modes[id] = initialModes[id] ?? DisplayModeSize(
            width: width, height: height, pixelWidth: width, pixelHeight: height
        )
        return TestDisplay(id: id) { [weak self] id in
            self?.retired.append(id)
            self?.modes[id] = nil
            self?.onRetirement?(id)
        }
    }

    override func onlineIDs() -> [CGDirectDisplayID] { Array(modes.keys) + otherDisplays() }
    override func isOnline(_ id: CGDirectDisplayID) -> Bool { modes[id] != nil }
    override func isAsleep(_ id: CGDirectDisplayID) -> Bool { asleep }

    override func readMode(_ target: DisplayTarget, fresh: Bool, completion: @escaping (DisplayModeSize?) -> Void) {
        if let delayedRead { return delayedRead(completion) }
        if unavailableReads > 0 {
            unavailableReads -= 1
            completion(nil)
        } else {
            completion(modes[target.id])
        }
    }

    override func setMode(_ target: DisplayTarget, completion: @escaping (Bool) -> Void) {
        writes.append(target.id)
        if !ignoreWrites { modes[target.id] = DisplayModeSize(target.preset) }
        completion(!ignoreWrites)
    }
}

/// Removing a temporary defaults domain can still leave an empty plist in
/// ~/Library/Preferences. The test store never forwards writes to cfprefsd.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Int, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func dictionaryRepresentation() -> [String: Any] { values }
}

private final class NoPhysicalOutputs: PhysicalDisplayBackend {
    override func onlineIDs() -> [UInt32] { [] }
}

@MainActor
final class Fixture {
    let backend = TestBackend()
    let defaults: UserDefaults
    let controller: VirtualDisplayController
    var session: DisplaySession { DisplaySession(controller: controller, defaults: defaults) }

    init(physical: PhysicalDisplays = PhysicalDisplays(backend: NoPhysicalOutputs())) {
        defaults = MemoryDefaults()
        controller = VirtualDisplayController(
            backend: backend, defaults: defaults, physical: physical, minimumLifetime: 0.02, modeStabilityWindow: 0.01
        )
    }

    func apply(_ preset: Preset) async throws {
        try await withCheckedThrowingContinuation { done in
            controller.apply(preset) { done.resume(with: $0) }
        }
    }

    func selectFromMenu(_ preset: Preset) async throws {
        try await withCheckedThrowingContinuation { done in
            session.apply(preset) { done.resume(with: $0) }
        }
    }
}

@MainActor @Test func badFirstFrameReplacesCaptureAndRemembersCleanSlot() async throws {
    let f = Fixture()
    let pool = DisplayIdentity.serials(for: wide, defaults: f.defaults)
    f.backend.initialModes[1] = fourByThree
    try await f.selectFromMenu(wide)
    #expect(f.backend.writes == [1])
    #expect(f.backend.retired == [1])
    #expect(f.controller.displayID == 2)
    #expect(f.controller.verifiedPreset == wide)
    #expect(f.backend.serials == Array(pool.prefix(2)))
    let reordered = DisplayIdentity.serials(for: wide, defaults: f.defaults)
    #expect(reordered.first == pool[1])
    #expect(Set(reordered) == Set(pool))
    #expect(Set(pool).count == 2)
}

@Test func identitiesRemainBoundedAcrossCustomEditsAndSelfTests() throws {
    let defaults = MemoryDefaults()
    var serials = Set(Preset.all.flatMap { DisplayIdentity.serials(for: $0, defaults: defaults) })
    #expect(serials.count == 10)
    for index in 0..<1000 {
        let item = CustomResolutionDefinition(id: "id-\(index)", name: "Size \(index)",
                                              width: 2400 + 2 * index, height: 1800, hiDPI: index.isMultiple(of: 2))
        let saved = try #require(Preset.custom(definition: item))
        let cli = try #require(Preset.custom(width: item.width, height: item.height, hiDPI: item.hiDPI))
        let pool = DisplayIdentity.serials(for: saved, defaults: defaults)
        #expect(pool == DisplayIdentity.serials(for: cli, defaults: defaults))
        #expect(saved.displayName == "ResSwitch · Custom")
        #expect(saved.menuTitle.contains(item.name))
        serials.formUnion(pool)
        DisplayIdentity.remember(pool[1], for: saved, defaults: defaults)
    }
    #expect(serials.count == 14)
    #expect(!serials.contains(0))
    #expect(defaults.dictionaryRepresentation().count <= 2)
}

@Test func cleanupOnlyRemovesObsoleteSlotHints() throws {
    let defaults = MemoryDefaults()
    let slots = DisplayIdentity.serials(for: .default, defaults: defaults)
    DisplayIdentity.remember(slots[1], for: .default, defaults: defaults)
    defaults.set(3, forKey: "displaySlot.12345")
    defaults.set(1, forKey: "displaySlot.custom")
    defaults.set(42, forKey: "customWidth")
    DisplayIdentity.pruneObsoleteSlots(in: defaults)
    #expect(defaults.object(forKey: "displaySlot.12345") == nil)
    #expect(defaults.object(forKey: "displaySlot.custom") as? Int == 1)
    #expect(defaults.object(forKey: "customWidth") as? Int == 42)
    #expect(DisplayIdentity.serials(for: .default, defaults: defaults).first == slots[1])
}

@MainActor @Test func repeatedCustomEditsAndRefreshUseTwoDistinctLiveDevices() async throws {
    let f = Fixture()
    for width in [2550, 2560, 2560, 2560, 3100] {
        let preset = try #require(Preset.custom(width: width, height: 1440, hiDPI: false))
        try await f.apply(preset)
        #expect(f.controller.verifiedPreset == preset)
    }
    #expect(Set(f.backend.serials).count == 2)
    #expect(f.backend.retired == [1, 2, 3, 4])
    #expect(f.defaults.dictionaryRepresentation().isEmpty)
}

@MainActor @Test func repeatedMenuOpensCoalesceAndQuitCancelsOutstandingQueries() async throws {
    let f = Fixture()
    try await f.apply(.default)
    var reads: [(DisplayModeSize?) -> Void] = []
    f.backend.delayedRead = { reads.append($0) }
    for _ in 0..<100 { f.controller.refreshState() }
    #expect(reads.count == 1)
    reads[0](nil)
    #expect(reads.count == 2)
    await withCheckedContinuation { done in
        f.controller.prepareForTermination { done.resume() }
    }
    reads[1](DisplayModeSize(Preset.default))
    #expect(f.backend.cancellations == [true, false])
    #expect(f.controller.displayID == nil)
    #expect(f.controller.verifiedPreset == nil)
}

@MainActor @Test func wrongAspectAfterRetirementAndRepeatedFallbackAreBounded() async throws {
    let f = Fixture()
    try await f.apply(.default)
    f.backend.onRetirement = { [weak backend = f.backend] id in
        backend?.modes[id + 1] = id == 1 ? fourByThree : half
    }
    try await f.apply(wide)
    #expect(f.backend.writes == [2, 3])
    #expect(f.backend.retired == [1, 2])
    #expect(f.backend.modes == [3: DisplayModeSize(wide)])
    #expect(f.controller.verifiedPreset == wide)
}

@MainActor @Test func manualModeSurvivesRefreshAndWakeThenClickRestoresInPlace() async throws {
    let f = Fixture()
    try await f.apply(wide)
    f.backend.modes[1] = half
    f.controller.refreshState()
    #expect(f.controller.verifiedPreset == nil)
    #expect(f.controller.statusTitle.contains("1720×674"))
    f.controller.screensWillSleep()
    f.controller.screensDidWake()
    #expect(!f.controller.isBusy)
    #expect(f.backend.writes.isEmpty)
    try await f.apply(wide)
    #expect(f.controller.displayID == 1)
    #expect(f.backend.writes == [1])
    #expect(f.controller.verifiedPreset == wide)
    // Another click with the exact system mode must refresh a stuck stream.
    try await f.apply(wide)
    #expect(f.controller.displayID == 2)
    #expect(f.backend.serials[0] != f.backend.serials[1])
    #expect(f.backend.retired == [1])
}

@MainActor @Test func wakeRepairsOnlyPreviouslyVerifiedMode() async throws {
    let f = Fixture()
    try await f.apply(wide)
    f.controller.screensWillSleep()
    f.backend.asleep = true
    f.backend.modes[1] = half
    f.controller.refreshState()
    #expect(f.backend.writes.isEmpty)
    f.backend.asleep = false
    f.controller.screensDidWake()
    f.controller.screensDidWake()
    try await Task.sleep(for: .milliseconds(800))
    #expect(f.backend.writes == [1])
    #expect(f.controller.verifiedPreset == wide)
}

@MainActor @Test func unknownSamplesNeverTriggerWrites() async throws {
    let f = Fixture()
    f.backend.unavailableReads = 2
    try await f.apply(wide)
    #expect(f.backend.writes.isEmpty)
    #expect(f.controller.displayID == 1)
    #expect(f.controller.verifiedPreset == wide)
}

@MainActor @Test func failedSwitchKeepsPreviousDisplay() async throws {
    let f = Fixture()
    try await f.apply(.default)
    f.backend.initialModes[2] = half
    f.backend.ignoreWrites = true
    await #expect(throws: VirtualDisplayError.modeNotApplied) { try await f.apply(wide) }
    #expect(f.backend.writes == [2, 2, 2])
    #expect(f.backend.retired == [2])
    #expect(f.controller.displayID == 1)
    #expect(f.controller.verifiedPreset == Preset.default)
    #expect(!f.controller.isBusy)
}

@MainActor @Test func failedFirstSwitchNeverReleasesOnlyScreen() async throws {
    let f = Fixture()
    f.backend.initialModes[1] = fourByThree
    f.backend.ignoreWrites = true
    await #expect(throws: VirtualDisplayError.modeNotApplied) { try await f.apply(wide) }
    #expect(f.controller.displayID == 1)
    #expect(f.controller.verifiedPreset == nil)
    #expect(f.controller.isSoleOnlineDisplay)
    #expect(f.backend.retired.isEmpty)
    f.controller.disable { result in
        #expect(throws: VirtualDisplayError.lastDisplay) { try result.get() }
    }
    #expect(f.backend.retired.isEmpty)
}

@Test func invalidDisplayIDIsOffline() {
    // CoreGraphics can return -1, rather than zero, for an unknown ID.
    let backend = DisplayBackend()
    #expect(!backend.isOnline(CGDirectDisplayID.max - 1))
}

@MainActor @Test func postRetirementFailureCannotShowASuccessfulSwitch() async throws {
    let f = Fixture()
    try await f.apply(.default)
    f.backend.ignoreWrites = true
    f.backend.onRetirement = { [weak backend = f.backend] _ in backend?.modes[2] = fourByThree }
    await #expect(throws: VirtualDisplayError.modeNotApplied) { try await f.apply(wide) }
    #expect(f.backend.retired == [1])
    #expect(f.controller.activePreset == wide)
    #expect(f.controller.verifiedPreset == nil)
    #expect(f.controller.canClose)
    f.controller.refreshState()
    #expect(f.controller.statusTitle.contains("1600×1200"))
}

@Test func advertisedSizesAreExactAndKeepTheRequestedScale() throws {
    let large = try #require(Preset.custom(width: 3840, height: 1600, hiDPI: false))
    #expect(large.advertisesHiDPI)
    #expect(!large.usesHiDPI)
    #expect(large.modeSizes == [CGSize(width: 1920, height: 800)])
    #expect(DisplayModeSize(large) == DisplayModeSize("3840 1600 3840 1600"))
    #expect(wide.modeSizes == [CGSize(width: 3440, height: 1348)])
    for (width, height) in [(3841, 2160), (5120, 1441), (3840, 1080)] {
        let preset = try #require(Preset.custom(width: width, height: height, hiDPI: false))
        #expect(!preset.advertisesHiDPI)
        #expect(preset.modeSizes == [CGSize(width: width, height: height)])
    }
}

@MainActor @Test func correctPixelBufferWithDifferentPointsDoesNotRebuild() async throws {
    let f = Fixture()
    let large = try #require(Preset.custom(width: 3840, height: 2160, hiDPI: false))
    f.backend.initialModes[1] = DisplayModeSize("1920 1080 3840 2160")
    try await f.apply(large)
    #expect(f.backend.writes == [1])
    #expect(f.backend.retired.isEmpty)
    #expect(f.controller.verifiedPreset == large)
}

@MainActor @Test func quitDuringProvisioningCancelsWritesAndProtectsYoungScreen() async throws {
    let f = Fixture()
    let controller = VirtualDisplayController(
        backend: f.backend, defaults: f.defaults, minimumLifetime: 0.3, modeStabilityWindow: 0.01
    )
    f.backend.initialModes[1] = fourByThree
    let started = ProcessInfo.processInfo.systemUptime
    var callbacks = 0
    controller.apply(wide) { result in
        callbacks += 1
        #expect(throws: VirtualDisplayError.terminating) { try result.get() }
    }
    #expect(controller.isSoleOnlineDisplay)
    controller.apply(.default) { result in
        #expect(throws: VirtualDisplayError.busy) { try result.get() }
    }
    await withCheckedContinuation { done in
        controller.prepareForTermination { done.resume() }
    }
    #expect(ProcessInfo.processInfo.systemUptime - started >= 0.29)
    #expect(callbacks == 1)
    #expect(f.backend.writes.isEmpty)
    #expect(f.backend.retired == [1])
    #expect(controller.activePreset == nil)
    #expect(controller.isTerminating)
}

@MainActor @Test func onlyVerifiedMenuSelectionsSurviveQuit() async throws {
    let f = Fixture()
    f.defaults.set(3440, forKey: "customWidth")
    f.defaults.set(1348, forKey: "customHeight")
    #expect(f.session.lastPreset == nil)
    try await f.selectFromMenu(.default)
    let fourK = try #require(Preset.preset(id: "4k"))
    f.backend.initialModes[2] = DisplayModeSize(fourK)
    try await f.selectFromMenu(fourK)
    // A CLI self-test also uses the controller but must leave the session alone.
    try await f.apply(wide)
    await withCheckedContinuation { done in
        f.controller.prepareForTermination { done.resume() }
    }
    #expect(f.controller.activePreset == nil)

    let next = Fixture()
    let relaunched = DisplaySession(controller: next.controller, defaults: f.defaults)
    let restored = try #require(relaunched.lastPreset)
    #expect(restored == fourK)
    next.backend.initialModes[1] = fourByThree
    try await withCheckedThrowingContinuation { done in
        relaunched.apply(restored) { done.resume(with: $0) }
    }
    #expect(next.controller.verifiedPreset == fourK)
    #expect(next.backend.writes == [1, 2])
}

@MainActor @Test func onlySuccessfulExplicitCloseForgetsThePreset() async throws {
    let f = Fixture()
    try await f.selectFromMenu(.default)
    f.session.close(allowingSoleDisplay: false) { result in
        #expect(throws: VirtualDisplayError.lastDisplay) { try result.get() }
    }
    #expect(f.session.lastPreset == Preset.default)
    try await withCheckedThrowingContinuation { done in
        f.session.close(allowingSoleDisplay: true) { done.resume(with: $0) }
    }
    #expect(f.session.lastPreset == nil)
    #expect(f.controller.activePreset == nil)
}

@MainActor @Test func customPresetKeepsVerifiedScaleAndIdentityThroughFailedEdit() async throws {
    let f = Fixture()
    var definition = CustomResolutionDefinition(
        id: UUID().uuidString, name: "Laptop", width: 2880, height: 1800, hiDPI: true
    )
    CustomResolutionStore.add(definition, defaults: f.defaults)
    let original = try #require(Preset.custom(definition: definition))
    f.backend.initialModes[1] = DisplayModeSize(original)
    try await f.selectFromMenu(original)
    #expect(f.session.lastPreset == original)

    definition.width = 3440
    definition.height = 1348
    definition.hiDPI = false
    CustomResolutionStore.update(definition, defaults: f.defaults)
    let edited = try #require(Preset.custom(definition: definition))
    f.backend.ignoreWrites = true
    f.backend.initialModes[2] = fourByThree
    await #expect(throws: VirtualDisplayError.modeNotApplied) { try await f.selectFromMenu(edited) }
    #expect(f.session.lastPreset == original)
    f.backend.ignoreWrites = false
    try await f.selectFromMenu(edited)
    #expect(f.session.lastPreset == edited)
    f.session.removeCustomResolution(id: "unrelated")
    #expect(f.session.lastPreset == edited)
    f.session.removeCustomResolution(id: definition.id)
    #expect(f.controller.verifiedPreset == edited)
    #expect(f.session.lastPreset == nil)
    CustomResolutionStore.add(definition, defaults: f.defaults)
    #expect(f.session.lastPreset == nil)
}

@MainActor @Test func invalidOrMissingSelectionDoesNotCreateAFallbackDisplay() async throws {
    let f = Fixture()
    try await f.selectFromMenu(wide)
    #expect(f.session.lastPreset == nil) // No matching custom resolution in this suite.
    for data in ["not JSON", #"{"builtIn":{"_0":"missing"}}"#] {
        f.defaults.set(Data(data.utf8), forKey: "lastDisplayPreset")
        #expect(f.session.lastPreset == nil)
    }
}
