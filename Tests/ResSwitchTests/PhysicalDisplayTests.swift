import CoreGraphics
import Foundation
import Testing
@testable import ResSwitch

private let target = DisplayTarget(id: 1, serial: 42, preset: .default)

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

    override var supported: Bool { available }
    override func onlineIDs() -> [UInt32] { online.sorted() }
    override func isPhysical(_ id: UInt32) -> Bool { id >= 10 }
    override func usable(_ target: DisplayTarget) -> Bool { usableTarget && online.contains(target.id) }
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

@MainActor @Test func modeFollowsPresetSwitchAndCloseRestoresBeforeVirtualRelease() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    #expect(f.controller.physicalState == .virtualOnly)
    #expect(f.controller.isSoleOnlineDisplay)
    rig.outputs.online.insert(2)
    try await f.selectFromMenu(try #require(Preset.preset(id: "2k")))
    #expect(f.controller.physicalState == .virtualOnly)
    #expect(rig.outputs.restored.isEmpty)
    f.backend.onRetirement = { _ in #expect(rig.outputs.restored == [[10, 11]]) }
    try await f.close()
    #expect(f.controller.physicalState == .normal)
    #expect(f.backend.retired == [1, 2])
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

@MainActor @Test func emergencyRestoreDuringASwitchRunsOnceAndKeepsTheNewDisplay() async throws {
    let rig = Rig()
    let f = rig.menu()
    try await f.selectFromMenu(.default)
    try await f.isolate()
    rig.outputs.online.insert(2)
    let next = try #require(Preset.preset(id: "2k"))
    f.controller.apply(next) { result in #expect(throws: Never.self) { try result.get() } }
    f.controller.restorePhysicalDisplays()
    try await f.restore()
    #expect(f.controller.physicalState == .normal)
    #expect(f.controller.verifiedPreset == next)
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
