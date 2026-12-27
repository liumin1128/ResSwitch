import CGVirtualDisplayBridge
import CoreGraphics
import Foundation

protocol VirtualDisplayDevice: AnyObject {
    var displayID: CGDirectDisplayID { get }
    func apply(_ settings: CGVirtualDisplaySettings) -> Bool
}

extension CGVirtualDisplay: VirtualDisplayDevice {}

/// Keep the identity with every delayed query and write. A display ID alone
/// can be reused by WindowServer after a disconnect.
struct DisplayTarget {
    let id: CGDirectDisplayID
    let serial: UInt32
    let preset: Preset
}

/// The exact mode before a switch can be a manual choice in System Settings.
/// Read it and the list of available modes in the same fresh process.
struct ModeProbe {
    let current: DisplayModeSize
    let supportsRequested: Bool
}

/// Isolates the WindowServer operations so the switch can also be exercised
/// without changing the only screen of a remotely controlled Mac.
class DisplayBackend {
    // These short-lived mode helpers are distinct from the crash guard.
    // Keep ownership until termination so no helper writes after teardown.
    private var helpers: [ObjectIdentifier: Process] = [:]

    func cancelModeHelpers(queriesOnly: Bool = false) {
        for process in helpers.values where process.isRunning {
            if !queriesOnly || process.arguments?.first == "--query-mode" ||
                process.arguments?.first == "--probe-mode" { process.terminate() }
        }
    }

    func create(_ descriptor: CGVirtualDisplayDescriptor) -> VirtualDisplayDevice? {
        CGVirtualDisplay(descriptor: descriptor)
    }

    func onlineIDs() -> [CGDirectDisplayID] { DisplayInfo.onlineIDs() }

    func isOnline(_ id: CGDirectDisplayID) -> Bool {
        // An invalid / removed display returns -1 on macOS 27. Treating
        // nonzero as true would wait forever for the old display to leave.
        CGDisplayIsOnline(id) > 0 || onlineIDs().contains(id)
    }

    func isAsleep(_ id: CGDirectDisplayID) -> Bool { CGDisplayIsAsleep(id) > 0 }

    /// A creator that queried displays before allocating one can see nil or
    /// stale modes. Always use a new process at the two ends of verification.
    func readMode(
        _ target: DisplayTarget,
        fresh: Bool,
        completion: @escaping (DisplayModeSize?) -> Void
    ) {
        if !fresh, let mode = DisplayInfo.currentMode(target.id),
           CGDisplaySerialNumber(target.id) == target.serial {
            completion(DisplayModeSize(mode))
            return
        }
        runHelper("--query-mode", target: target, timeout: 2) { status, output in
            guard status == 0 || status == 1 else { return completion(nil) }
            completion(DisplayModeSize(output))
        }
    }

    func probe(_ target: DisplayTarget, completion: @escaping (ModeProbe?) -> Void) {
        runHelper("--probe-mode", target: target, timeout: 2) { status, output in
            guard status == 0 || status == 1, let current = DisplayModeSize(output) else {
                return completion(nil)
            }
            completion(ModeProbe(current: current, supportsRequested: status == 0))
        }
    }

    func setMode(_ target: DisplayTarget, to mode: DisplayModeSize, completion: @escaping (Bool) -> Void) {
        runHelper("--set-mode", target: target, mode: mode, timeout: 4) { status, _ in
            completion(status == 0)
        }
    }

    func runHelper(
        _ command: String,
        target: DisplayTarget,
        mode: DisplayModeSize? = nil,
        timeout: TimeInterval,
        completion: @escaping (Int32, String) -> Void
    ) {
        guard let executable = Bundle.main.executableURL else {
            return completion(-1, "")
        }
        let size = mode ?? DisplayModeSize(target.preset)
        let helper = Process()
        let identifier = ObjectIdentifier(helper)
        helper.executableURL = executable
        helper.arguments = [
            command, "\(target.id)", "\(size.width)", "\(size.height)",
            "\(size.pixelWidth)", "\(size.pixelHeight)", "\(target.serial)"
        ]
        let output = Pipe()
        helper.standardOutput = output
        helper.standardError = FileHandle.nullDevice

        // Complete once on the main queue even if termination is delayed.
        var finished = false
        func finish(_ status: Int32, _ value: String) {
            guard !finished else { return }
            finished = true
            completion(status, value)
        }
        helper.terminationHandler = { [weak self] process in
            // The helper writes at most one line of four integers.
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let status = process.terminationReason == .exit ? process.terminationStatus : -1
            DispatchQueue.main.async {
                self?.helpers[identifier] = nil
                finish(status, String(decoding: data, as: UTF8.self))
            }
        }
        do {
            try helper.run()
            helpers[identifier] = helper
        } catch {
            NSLog("ResSwitch: could not launch mode helper: \(error.localizedDescription)")
            finish(-1, "")
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
            guard !finished else { return }
            if helper.isRunning { helper.terminate() }
            finish(-1, "")
        }
    }
}
