import CoreGraphics
import Foundation
import Testing
@testable import ResSwitch

private let target = DisplayTarget(id: 1, serial: 42, preset: .default)

private let originalPositions = [
    DisplayPlacement(id: 10, vendor: 7, model: 1, width: 1920, height: 1080, x: 0, y: 0),
    DisplayPlacement(id: 11, vendor: 8, model: 2, width: 3440, height: 1440, x: 1920, y: -100)
]
private let displaced = [
    DisplayPlacement(id: 10, vendor: 7, model: 1, width: 1920, height: 1080, x: -1920, y: 100),
    DisplayPlacement(id: 11, vendor: 8, model: 2, width: 3440, height: 1440, x: 0, y: 0)
]

/// 1 and 2 are ResSwitch devices, 3 belongs to another app, 10 and 11
/// are physical. No test creates or reconfigures a real display.
private final class FakeOutputs: PhysicalDisplayBackend {
    var available = true
    var online: Set<UInt32> = [1, 3, 10, 11]
    var usableTarget = true
    var disabled: [[UInt32]] = []
    var restored: [[UInt32]] = []
    var ignoreRestore: Set<UInt32> = []
    var afterDisable: (() throws -> Void)?
    var beforeDisable: (() -> Void)?
    var positions: [DisplayPlacement] = []
    var arrangements: [[DisplayPlacement]] = []
    var ignoreLayout = false

    override var supported: Bool { available }
    override func onlineIDs() -> [UInt32] { online.sorted() }
    override func isPhysical(_ id: UInt32) -> Bool { id >= 10 }
    override func usable(_ target: DisplayTarget) -> Bool { usableTarget && online.contains(target.id) }
    override func placement(_ id: UInt32) -> DisplayPlacement? { positions.first { $0.id == id } }
    override func arrange(_ layout: [DisplayPlacement]) throws {
        arrangements.append(layout)
        if !ignoreLayout { positions = layout }
    }
    override func configure(_ ids: [UInt32], keeping target: DisplayTarget?) throws {
        if let target {
            #expect(!ids.contains(target.id))
            beforeDisable?()
            disabled.append(ids)
            online.subtract(ids)
            try afterDisable?()
        } else {
            restored.append(ids)
            online.formUnion(Set(ids).subtracting(ignoreRestore))
        }
    }
}

private final class Rig {
    let outputs = FakeOutputs()
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    var marker: URL { directory.appending(path: "displays.json") }
    var token: UUID?
    var failGuard = false

    func manager() -> PhysicalDisplays {
        PhysicalDisplays(backend: outputs, url: marker, settleTime: 0) { [weak self] token in
            if self?.failGuard == true { throw PhysicalDisplayError.recoveryUnavailable }
            self?.token = token
            return Pipe()
        }
    }

    @MainActor func menu() -> Fixture {
        let f = Fixture(physical: manager())
        f.backend.otherDisplays = { [outputs] in outputs.onlineIDs().filter(outputs.isPhysical) }
        return f
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

@Test func identifyBuiltInAndExternalScreensOnly() {
    #expect(PhysicalDisplayBackend.isPhysical(builtIn: true, info: nil))
    #expect(PhysicalDisplayBackend.isPhysical(builtIn: false, info: ["kCGDisplayIsVirtualDevice": false]))
    #expect(!PhysicalDisplayBackend.isPhysical(builtIn: false, info: ["kCGDisplayIsVirtualDevice": true]))
    #expect(!PhysicalDisplayBackend.isPhysical(builtIn: false, info: [
        "kCGDisplayIsAirPlay": true, "kCGDisplayIsVirtualDevice": false
    ]))
    #expect(!PhysicalDisplayBackend.isPhysical(builtIn: false, info: nil))
}

@Test func physicalDisplaysRequireRecoveryAndAUsableVirtualTarget() throws {
    let rig = Rig()
    let manager = rig.manager()
    rig.outputs.available = false
    #expect(throws: PhysicalDisplayError.unsupported) { try manager.disable(keeping: target) }
    rig.outputs.available = true
    rig.outputs.usableTarget = false
    #expect(throws: PhysicalDisplayError.unsafeTarget) { try manager.disable(keeping: target) }
    rig.outputs.usableTarget = true
    rig.failGuard = true
    #expect(throws: PhysicalDisplayError.recoveryUnavailable) { try manager.disable(keeping: target) }
    rig.outputs.online = [1, 3]
    #expect(throws: PhysicalDisplayError.noPhysicalDisplays) { try manager.disable(keeping: target) }
    #expect(rig.outputs.disabled.isEmpty)
    #expect(!manager.pending)
}

@Test func recoveryRecordIsWrittenBeforeDisableAndScopedToThisBatch() throws {
    let rig = Rig()
    let manager = rig.manager()
    rig.outputs.beforeDisable = { [weak rig] in
        #expect(rig?.token != nil)
        #expect(rig?.manager().pending == true)
    }
    try manager.disable(keeping: target)
    #expect(rig.outputs.disabled == [[10, 11]])
    #expect(rig.outputs.online == [1, 3])
    #expect(throws: PhysicalDisplayError.restoreFailed) { try manager.disable(keeping: target) }
    let relaunch = rig.manager()
    try relaunch.restore(ifMatching: UUID())
    #expect(relaunch.pending)
    #expect(rig.outputs.restored.isEmpty)
    rig.outputs.online.insert(10)
    let matchingToken = try #require(rig.token)
    try relaunch.restore(ifMatching: matchingToken)
    try relaunch.restore()
    #expect(rig.outputs.restored == [[11]])
    #expect(!manager.pending)
}

@Test func failedDisableOrLostVirtualScreenRollsBackTheBatch() throws {
    let rig = Rig()
    let manager = rig.manager()
    rig.outputs.afterDisable = { throw PhysicalDisplayError.configurationFailed }
    #expect(throws: PhysicalDisplayError.configurationFailed) { try manager.disable(keeping: target) }
    #expect(!manager.pending)
    rig.outputs.afterDisable = { [weak rig] in rig?.outputs.online.remove(1) }
    #expect(throws: PhysicalDisplayError.configurationFailed) { try manager.disable(keeping: target) }
    #expect(rig.outputs.online == [3, 10, 11])
    #expect(!manager.pending)
}

@Test func missingRecoveryFileDuringUseCannotStrandThePhysicalScreens() throws {
    let rig = Rig()
    let manager = rig.manager()
    try manager.disable(keeping: target)
    try FileManager.default.removeItem(at: rig.marker)
    try manager.restore()
    #expect(rig.outputs.restored == [[10, 11]])
    #expect(!manager.pending)
}

@Test func unwritableRecoveryPathPreventsAnyScreenChanges() throws {
    let rig = Rig()
    try Data().write(to: rig.directory)
    #expect(throws: PhysicalDisplayError.recoveryUnavailable) { try rig.manager().disable(keeping: target) }
    #expect(rig.outputs.disabled.isEmpty)
    #expect(rig.outputs.restored.isEmpty)
}

@Test func recoveredLayoutSurvivesRelaunchButNeverRearrangesDifferentHardware() throws {
    let rig = Rig()
    rig.outputs.positions = originalPositions
    let manager = rig.manager()
    try manager.disable(keeping: target)
    rig.outputs.positions = displaced
    try rig.manager().restore()
    #expect(rig.outputs.arrangements == [originalPositions])
    #expect(!manager.pending)
    try manager.restoreLayout(originalPositions)
    rig.outputs.positions = displaced
    rig.outputs.positions[0] = DisplayPlacement(id: 10, vendor: 99, model: 3, width: 1920, height: 1080, x: -1920, y: 100)
    try manager.restoreLayout(originalPositions)
    rig.outputs.positions = [displaced[0]]
    try manager.restoreLayout(originalPositions)
    #expect(rig.outputs.arrangements.count == 1)
}

@Test func repeatedCyclesLeaveNoMarkerOrGuardPipeAndPreserveUnrelatedFiles() throws {
    let rig = Rig()
    let dir = rig.directory.appending(path: "ResSwitch")
    let marker = dir.appending(path: "disabled-displays.json")
    var pipe: Pipe?
    let manager = PhysicalDisplays(backend: rig.outputs, url: marker, settleTime: 0) { _ in
        let newPipe = Pipe()
        pipe = newPipe
        return newPipe
    }
    for _ in 0..<50 {
        try manager.disable(keeping: target)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path) == [marker.lastPathComponent])
        try manager.restore()
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        let reader = try #require(pipe?.fileHandleForReading)
        var event = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
        #expect(poll(&event, 1, 100) == 1)
        #expect(event.revents & Int16(POLLHUP) != 0)
    }
    try manager.disable(keeping: target)
    let other = dir.appending(path: "unrelated")
    try Data([1]).write(to: other)
    try manager.restore()
    #expect(try Data(contentsOf: other) == Data([1]))
    #expect(!manager.pending)
}

@Test func oldControllerCannotClearANewerRecoveryRecord() throws {
    let rig = Rig()
    let first = rig.manager()
    try first.disable(keeping: target)
    try rig.manager().restore()
    let second = rig.manager()
    try second.disable(keeping: target)
    try first.restore()
    #expect(second.pending)
    #expect(rig.outputs.online == [1, 3])
    try second.restore()
    #expect(!second.pending)
}

@MainActor private extension Fixture {
    func isolate() async throws {
        try await withCheckedThrowingContinuation { done in
            controller.useVirtualDisplayOnly { done.resume(with: $0) }
        }
    }

    func restore() async throws {
        try await withCheckedThrowingContinuation { done in
            controller.restorePhysicalDisplays { done.resume(with: $0) }
        }
    }

    func close() async throws {
        try await withCheckedThrowingContinuation { done in
            session.close(allowingSoleDisplay: false) { done.resume(with: $0) }
        }
    }
}

@MainActor @Test func onlyVerifiedPresetsCanDisableScreensAndFreshModeIsChecked() async throws {
    let rig = Rig()
    let f = rig.menu()
    #expect(f.controller.physicalDisplayBlocker == .unsafeTarget)
    await #expect(throws: PhysicalDisplayError.unsafeTarget) { try await f.isolate() }
    try await f.selectFromMenu(.default)
    #expect(f.controller.physicalDisplayBlocker == nil)
    rig.outputs.online = [1, 3]
    #expect(f.controller.physicalDisplayBlocker == .noPhysicalDisplays)
    rig.outputs.online.insert(10)
    f.backend.unavailableReads = 1
    await #expect(throws: PhysicalDisplayError.unsafeTarget) { try await f.isolate() }
    #expect(rig.outputs.disabled.isEmpty)
    #expect(!f.controller.needsPhysicalRestore)
}

@MainActor @Test func reconnectingHardwareEndsIsolationWithoutBlankingNewScreens() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    rig.outputs.online.insert(12)
    f.controller.refreshState()
    #expect(f.controller.physicalState == .restoring)
    try await f.restore()
    #expect(rig.outputs.online == [1, 3, 10, 11, 12])
    #expect(rig.outputs.disabled == [[10, 11]])
    #expect(f.controller.verifiedPreset == .default)
}

@MainActor @Test func terminationWhileDisablingRestoresBeforeRelease() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    f.backend.onRetirement = { _ in #expect(rig.outputs.restored == [[10, 11]]) }
    f.controller.useVirtualDisplayOnly { _ in }
    #expect(f.controller.isBusy)
    await withCheckedContinuation { done in
        f.controller.prepareForTermination { done.resume() }
    }
    #expect(f.backend.retired == [1])
    #expect(!rig.manager().pending)
}

@MainActor @Test func quitRestoresPowerThenChecksLayoutAfterVirtualRelease() async throws {
    let rig = Rig()
    rig.outputs.positions = originalPositions
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    f.backend.onRetirement = { _ in
        #expect(rig.outputs.online.isSuperset(of: [10, 11]))
        #expect(rig.manager().pending)
        rig.outputs.positions = displaced
    }
    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
        f.controller.prepareForTermination(onRestoreFailure: { done.resume(throwing: $0) }) {
            done.resume()
        }
    }
    #expect(f.backend.retired == [1])
    #expect(rig.outputs.positions == originalPositions)
    #expect(rig.outputs.arrangements.count == 1)
    #expect(!rig.manager().pending)
}

@MainActor @Test func ordinaryCloseDoesNotWriteAnUnchangedLayout() async throws {
    let rig = Rig()
    rig.outputs.positions = originalPositions
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.close()
    #expect(rig.outputs.arrangements.isEmpty)
    #expect(rig.outputs.disabled.isEmpty && rig.outputs.restored.isEmpty)
    #expect(!rig.manager().pending)
}

@MainActor @Test func lostPhysicalDisplayDuringFinalReleasePreservesRecoveryRecord() async throws {
    let rig = Rig()
    rig.outputs.positions = originalPositions
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    f.backend.onRetirement = { _ in rig.outputs.online.remove(11) }
    let exited: Bool = await withCheckedContinuation { done in
        f.controller.prepareForTermination(onRestoreFailure: { error in
            #expect(error as? PhysicalDisplayError == .restoreFailed)
            done.resume(returning: false)
        }) { done.resume(returning: true) }
    }
    #expect(!exited)
    #expect(rig.manager().pending)
    try await f.restore()
    #expect(rig.outputs.restored == [[10, 11], [11]])
    #expect(!rig.manager().pending)
}

@MainActor @Test func unverifiedLayoutCancelsQuitAndCanBeRetried() async throws {
    let rig = Rig()
    rig.outputs.positions = originalPositions
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    rig.outputs.ignoreLayout = true
    rig.outputs.positions = displaced
    let exited: Bool = await withCheckedContinuation { done in
        f.controller.prepareForTermination(onRestoreFailure: { error in
            #expect(error as? PhysicalDisplayError == .layoutFailed)
            done.resume(returning: false)
        }) { done.resume(returning: true) }
    }
    #expect(!exited)
    #expect(!f.controller.isTerminating)
    #expect(rig.manager().pending)
    rig.outputs.ignoreLayout = false
    try await f.restore()
    #expect(rig.outputs.positions == originalPositions)
    #expect(!rig.manager().pending)
}

@MainActor @Test func modeFollowsPresetSwitchAndCloseRestoresBeforeVirtualRelease() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    #expect(f.controller.physicalState == .virtualOnly)
    #expect(f.controller.isSoleOnlineDisplay)
    try await f.selectFromMenu(try #require(Preset.preset(id: "2k")))
    #expect(f.controller.displayID == 1)
    #expect(f.backend.retired.isEmpty)
    #expect(f.controller.physicalState == .virtualOnly)
    #expect(rig.outputs.restored.isEmpty)
    f.backend.onRetirement = { _ in #expect(rig.outputs.restored == [[10, 11]]) }
    try await f.close()
    #expect(f.controller.physicalState == .normal)
    #expect(f.backend.retired == [1])
    #expect(f.session.lastPreset == nil)
}

@MainActor @Test func partialRestoreBlocksCloseAndQuitUntilRetrySucceeds() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    rig.outputs.ignoreRestore = [11]
    await #expect(throws: PhysicalDisplayError.restoreFailed) { try await f.close() }
    #expect(f.controller.physicalState == .recoveryNeeded)
    #expect(f.session.lastPreset == .default)
    #expect(rig.manager().pending)
    let quit = { () async -> Bool in
        await withCheckedContinuation { done in
            f.controller.prepareForTermination(onRestoreFailure: { _ in done.resume(returning: false) }) {
                done.resume(returning: true)
            }
        }
    }
    #expect(await !quit())
    #expect(!f.controller.isTerminating)
    #expect(f.backend.retired.isEmpty)
    rig.outputs.ignoreRestore = []
    #expect(await quit())
    #expect(rig.outputs.restored == [[10, 11], [11], [11]])
    #expect(f.backend.retired == [1])
    #expect(!rig.manager().pending)
    #expect(f.session.lastPreset == .default)
}

@MainActor @Test func failedSwitchOnlyRestoresPhysicalOutputsIfRollbackIsUnconfirmed() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    let next = try #require(Preset.preset(id: "2k"))
    let unavailable = try #require(Preset.custom(width: 3001, height: 1441, hiDPI: false))
    await #expect(throws: VirtualDisplayError.modeUnavailable) { try await f.selectFromMenu(unavailable) }
    #expect(f.controller.physicalState == .virtualOnly)
    #expect(f.backend.writes.isEmpty)
    f.backend.ignoreWrites = true
    await #expect(throws: VirtualDisplayError.switchReverted) { try await f.selectFromMenu(next) }
    #expect(f.backend.writes == [1])
    #expect(f.controller.physicalState == .virtualOnly)
    #expect(f.controller.verifiedPreset == .default)
    #expect(rig.outputs.restored.isEmpty)
    f.backend.ignoreWrites = false
    let wrong = try #require(DisplayModeSize("1600 1200 1600 1200"))
    f.backend.forcedWrites = [2: wrong, 3: wrong]
    await #expect(throws: VirtualDisplayError.rollbackFailed) { try await f.selectFromMenu(next) }
    for _ in 0..<50 where f.controller.needsPhysicalRestore {
        try await Task.sleep(for: .milliseconds(30))
    }
    #expect(f.controller.physicalState == .normal)
    #expect(f.backend.retired.isEmpty)
    #expect(rig.outputs.restored == [[10, 11]])
}

@MainActor @Test func emergencyRestoreDuringASwitchRunsOnceAndKeepsTheDisplay() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    let next = try #require(Preset.preset(id: "2k"))
    f.controller.apply(next) { result in #expect(throws: Never.self) { try result.get() } }
    f.controller.restorePhysicalDisplays()
    try await f.restore()
    #expect(f.controller.physicalState == .normal)
    #expect(f.controller.verifiedPreset == next)
    #expect(f.controller.displayID == 1)
    #expect(f.backend.retired.isEmpty)
    #expect(rig.outputs.restored == [[10, 11]])
}

@MainActor @Test func lostVirtualScreenTriggersRecoveryWithoutMenuInteraction() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    f.backend.modes.removeAll()
    rig.outputs.online.remove(1)
    f.controller.refreshState()
    for _ in 0..<50 where f.controller.needsPhysicalRestore {
        try await Task.sleep(for: .milliseconds(30))
    }
    #expect(!f.controller.needsPhysicalRestore)
    #expect(rig.outputs.restored == [[10, 11]])
}
