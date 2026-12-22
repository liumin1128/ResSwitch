import CoreGraphics
import Foundation

enum PhysicalDisplayError: LocalizedError, Equatable {
    case unsupported
    case unsafeTarget
    case noPhysicalDisplays
    case recoveryUnavailable
    case configurationFailed
    case restoreFailed
    case layoutFailed

    var errorDescription: String? {
        switch self {
        case .unsupported: return "This version of macOS doesn’t support turning off displays."
        case .unsafeTarget: return "The ResSwitch display isn’t ready."
        case .noPhysicalDisplays: return "No physical displays found."
        case .recoveryUnavailable: return "Couldn’t prepare display recovery."
        case .configurationFailed: return "Couldn’t turn off all physical displays."
        case .restoreFailed: return "Some physical displays haven’t come back online."
        case .layoutFailed: return "Couldn’t restore the original display arrangement."
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .unsafeTarget: return "Use an extended, awake ResSwitch display and wait for its preset to be checked."
        case .noPhysicalDisplays: return "Virtual and wireless displays are left on."
        case .restoreFailed: return "Reconnect any unplugged displays and choose Restore Physical Displays again."
        case .layoutFailed: return "Check the arrangement in System Settings > Displays, then try again."
        default: return "Physical displays can also be restored by reopening ResSwitch or restarting your Mac."
        }
    }
}

/// Coordinates are in desktop points. Never apply an old arrangement to
/// replacement hardware, a new resolution, or a mirror group.
struct DisplayPlacement: Codable, Equatable {
    let id: CGDirectDisplayID
    let vendor: UInt32
    let model: UInt32
    let width: Int32
    let height: Int32
    let x: Int32
    let y: Int32

    func matchesScreen(_ other: Self) -> Bool {
        id == other.id && vendor == other.vendor && model == other.model &&
            width == other.width && height == other.height
    }
}

/// Only the GUI may request a disable. Helpers can only recover a saved set.
/// All synchronous WindowServer transactions run away from the GUI thread.
class PhysicalDisplayBackend {
    private typealias Enable = @convention(c) (CGDisplayConfigRef, CGDirectDisplayID, Bool) -> CGError
    private typealias Info = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private static let process = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
    private static let enable = dlsym(process, "CGSConfigureDisplayEnabled").map {
        unsafeBitCast($0, to: Enable.self)
    }
    private static let info = dlsym(process, "CoreDisplay_DisplayCreateInfoDictionary").map {
        unsafeBitCast($0, to: Info.self)
    }

    var supported: Bool { Self.enable != nil }
    func onlineIDs() -> [CGDirectDisplayID] { DisplayInfo.onlineIDs() }

    // Other remote desktop apps can own virtual displays with arbitrary
    // vendor IDs. Never infer "physical" from "not owned by ResSwitch".
    static func isPhysical(builtIn: Bool, info: [String: Any]?) -> Bool {
        if builtIn { return true }
        guard let info, info["kCGDisplayIsAirPlay"] as? Bool != true,
              info["kCGDisplayIsSidecar"] as? Bool != true else { return false }
        if let virtual = info["kCGDisplayIsVirtualDevice"] as? Bool { return !virtual }
        return info["IODisplayEDID"] is Data
    }

    func isPhysical(_ id: CGDirectDisplayID) -> Bool {
        guard id != 0, CGDisplayIsOnline(id) > 0,
              CGDisplayVendorNumber(id) != DisplayIdentity.vendorID else { return false }
        let info = Self.info?(id)?.takeRetainedValue() as? [String: Any]
        return Self.isPhysical(builtIn: CGDisplayIsBuiltin(id) > 0, info: info)
    }

    func usable(_ target: DisplayTarget) -> Bool {
        let id = target.id
        return id != 0 && CGDisplayIsOnline(id) > 0 && CGDisplayIsActive(id) > 0 &&
            CGDisplayIsAsleep(id) == 0 && CGDisplayIsInMirrorSet(id) == 0 &&
            CGDisplayVendorNumber(id) == DisplayIdentity.vendorID &&
            CGDisplayModelNumber(id) == DisplayIdentity.productID &&
            CGDisplaySerialNumber(id) == target.serial
    }

    func placement(_ id: CGDirectDisplayID) -> DisplayPlacement? {
        guard CGDisplayIsActive(id) > 0, CGDisplayIsInMirrorSet(id) == 0 else { return nil }
        let bounds = CGDisplayBounds(id)
        guard !bounds.isEmpty, let x = Int32(exactly: bounds.minX), let y = Int32(exactly: bounds.minY),
              let width = Int32(exactly: bounds.width), let height = Int32(exactly: bounds.height) else { return nil }
        return DisplayPlacement(id: id, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                                width: width, height: height, x: x, y: y)
    }

    func arrange(_ layout: [DisplayPlacement]) throws {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            throw PhysicalDisplayError.layoutFailed
        }
        for screen in layout {
            guard isPhysical(screen.id), let current = placement(screen.id), current.matchesScreen(screen),
                  CGConfigureDisplayOrigin(config, screen.id, screen.x, screen.y) == .success else {
                CGCancelDisplayConfiguration(config)
                throw PhysicalDisplayError.layoutFailed
            }
        }
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
            throw PhysicalDisplayError.layoutFailed
        }
    }

    /// A non-nil target means disable, with that virtual display as a guard.
    /// On restore a disconnected monitor mustn't prevent the others returning.
    func configure(_ ids: [CGDirectDisplayID], keeping target: DisplayTarget?) throws {
        guard let enable = Self.enable else { throw PhysicalDisplayError.unsupported }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            throw PhysicalDisplayError.configurationFailed
        }
        var staged = false
        for id in ids {
            if let target, id == target.id || !isPhysical(id) {
                CGCancelDisplayConfiguration(config)
                throw PhysicalDisplayError.unsafeTarget
            }
            let error = enable(config, id, target == nil)
            if error == .success {
                staged = true
            } else if target != nil {
                CGCancelDisplayConfiguration(config)
                throw PhysicalDisplayError.configurationFailed
            }
        }
        guard staged, target.map(usable) ?? true else {
            CGCancelDisplayConfiguration(config)
            throw PhysicalDisplayError.unsafeTarget
        }
        // Complete consumes the configuration, even on failure.
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
            throw PhysicalDisplayError.configurationFailed
        }
    }
}

/// Disabled screens disappear from the online list. Save the complete batch
/// before committing, and keep it until the screens are actually back.
final class PhysicalDisplays {
    private struct Record: Codable {
        let token: UUID
        let ids: [CGDirectDisplayID]
        let boot: UUID?
        let layout: [DisplayPlacement]? // absent in 1.0.23
    }

    // IDs can be reused across restarts. A .forSession transaction is no
    // longer in effect after a reboot, even if its file survived a crash.
    private static let boot: UUID? = {
        var value = [CChar](repeating: 0, count: 64)
        var length = value.count
        guard sysctlbyname("kern.bootsessionuuid", &value, &length, nil, 0) == 0 else { return nil }
        return UUID(uuidString: String(cString: value))
    }()

    private let backend: PhysicalDisplayBackend
    private let url: URL
    private let settleTime: TimeInterval
    private let watch: (UUID) throws -> Pipe
    private var guardPipe: Pipe?
    private var currentRecord: Record?

    init(
        backend: PhysicalDisplayBackend = PhysicalDisplayBackend(),
        url: URL = URL.applicationSupportDirectory.appending(path: "ResSwitch/disabled-displays.json"),
        settleTime: TimeInterval = 1.5,
        watch: @escaping (UUID) throws -> Pipe = PhysicalDisplays.startGuard
    ) {
        self.backend = backend
        self.url = url
        self.settleTime = settleTime
        self.watch = watch
    }

    var supported: Bool { backend.supported }
    var releaseDelay: TimeInterval { min(0.8, settleTime) }
    var pending: Bool { FileManager.default.fileExists(atPath: url.path) }
    var hasPhysicalDisplay: Bool { backend.onlineIDs().contains(where: backend.isPhysical) }

    func layout() -> [DisplayPlacement] {
        let ids = backend.onlineIDs().filter(backend.isPhysical).sorted()
        let placements = ids.compactMap(backend.placement)
        return placements.count == ids.count ? placements : []
    }

    /// Most of the time macOS has already restored the correct arrangement.
    /// An empty/changed set is not evidence that a configuration write is safe.
    func restoreLayout(_ saved: [DisplayPlacement]) throws {
        guard saved.contains(where: { $0.x == 0 && $0.y == 0 }) else { return }
        let current = layout()
        guard saved != current, saved.count == current.count,
              zip(saved, current).allSatisfy({ $0.matchesScreen($1) }) else { return }
        try backend.arrange(saved)
        Thread.sleep(forTimeInterval: min(0.5, settleTime))
        guard layout() == saved else { throw PhysicalDisplayError.layoutFailed }
    }

    func stillIsolated(_ target: DisplayTarget) -> Bool {
        pending && backend.usable(target) && !hasPhysicalDisplay
    }

    func disable(keeping target: DisplayTarget) throws {
        guard supported else { throw PhysicalDisplayError.unsupported }
        guard currentRecord == nil, !pending else { throw PhysicalDisplayError.restoreFailed }
        let online = backend.onlineIDs()
        guard online.contains(target.id), backend.usable(target) else { throw PhysicalDisplayError.unsafeTarget }
        let ids = online.filter { $0 != target.id && backend.isPhysical($0) }
        guard !ids.isEmpty else { throw PhysicalDisplayError.noPhysicalDisplays }
        let positions = layout()
        let record = Record(token: UUID(), ids: ids, boot: Self.boot,
                            layout: positions.map(\.id) == ids.sorted() ? positions : nil)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: url, options: .atomic)
            currentRecord = record
            guardPipe = try watch(record.token)
        } catch {
            NSLog("ResSwitch: recovery setup failed: \(error)")
            if currentRecord != nil {
                try? removeRecord(record)
                currentRecord = nil
            } else {
                removeEmptyDirectory()
            }
            throw PhysicalDisplayError.recoveryUnavailable
        }
        do {
            try backend.configure(ids, keeping: target)
            Thread.sleep(forTimeInterval: settleTime)
            let after = backend.onlineIDs()
            guard after.contains(target.id), stillIsolated(target),
                  Set(ids).isDisjoint(with: after) else { throw PhysicalDisplayError.configurationFailed }
        } catch {
            try restore()
            throw error
        }
    }

    func restore(ifMatching token: UUID? = nil, deferLayout: Bool = false) throws {
        // Keep an in-process copy too. The CLI may have removed the file or
        // the file may have become unreadable while the screens were off.
        let record: Record
        if let currentRecord {
            record = currentRecord
        } else {
            guard pending else { return }
            guard let saved = readRecord(),
                  !saved.ids.isEmpty, !saved.ids.contains(0) else { throw PhysicalDisplayError.restoreFailed }
            record = saved
        }
        guard token == nil || record.token == token else { return }
        if currentRecord != nil, let saved = readRecord(), saved.token != record.token {
            // This instance was restored from another process. A subsequent
            // session now owns the marker and the screens.
            return stopGuard()
        }
        if let previousBoot = record.boot, let currentBoot = Self.boot, previousBoot != currentBoot {
            try removeRecord(record)
            return stopGuard()
        }
        let online = Set(backend.onlineIDs())
        let missing = record.ids.filter { !online.contains($0) }
        if !missing.isEmpty {
            do {
                try backend.configure(missing, keeping: nil)
            } catch {
                NSLog("ResSwitch: display recovery failed: \(error)")
                throw PhysicalDisplayError.restoreFailed
            }
            Thread.sleep(forTimeInterval: settleTime)
        }
        try checkRestoredScreens(record)
        // Keep the guard armed until the last post-release layout check.
        if deferLayout, currentRecord != nil { return }
        if let layout = record.layout { try restoreLayout(layout) }
        try removeRecord(record)
        stopGuard()
    }

    func finishAfterRelease(_ original: [DisplayPlacement]) throws {
        try restoreLayout(original)
        if let record = currentRecord {
            try checkRestoredScreens(record)
            try removeRecord(record)
            stopGuard()
        }
    }

    private func checkRestoredScreens(_ record: Record) throws {
        let online = Set(backend.onlineIDs())
        guard record.ids.allSatisfy({ online.contains($0) && backend.isPhysical($0) }) else {
            throw PhysicalDisplayError.restoreFailed
        }
    }

    private func readRecord() -> Record? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    private func removeRecord(_ record: Record) throws {
        guard pending else { return }
        if let owner = readRecord(), owner.token != record.token { return }
        try FileManager.default.removeItem(at: url)
        removeEmptyDirectory()
    }

    private func removeEmptyDirectory() {
        // rmdir is atomic and fails if the directory contains anything else.
        let directory = url.deletingLastPathComponent()
        if directory.lastPathComponent == "ResSwitch" {
            _ = rmdir(directory.path)
        }
    }

    private func stopGuard() {
        try? guardPipe?.fileHandleForWriting.close()
        guardPipe = nil
        currentRecord = nil
    }

    /// No login item or persistent agent. The child gets EOF on a crash, or
    /// when normal restoration has already cleared its session's record.
    private static func startGuard(token: UUID) throws -> Pipe {
        guard let executable = Bundle.main.executableURL else { throw PhysicalDisplayError.recoveryUnavailable }
        let child = Process()
        let pipe = Pipe()
        child.executableURL = executable
        child.arguments = ["--watch-displays", token.uuidString]
        child.standardInput = pipe
        try child.run()
        return pipe
    }
}
