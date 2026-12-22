import AppKit
import Foundation

private let arguments = CommandLine.arguments
private let appVersion =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.24"

if arguments.contains("--version") {
    print("ResSwitch \(appVersion)")
    exit(0)
}

if arguments.contains("--help") || arguments.contains("-h") {
    print(
        """
        ResSwitch — virtual display switcher for macOS

        Usage:
          ResSwitch                    Run the menu bar app
          ResSwitch --list             Print online displays and modes
          ResSwitch --restore-displays Restore physical displays turned off by ResSwitch
          ResSwitch --selftest [id]    Create a test display, then release it
          ResSwitch --selftest [id] --hold <seconds>
                                       Keep the test display for a while
          ResSwitch --selftest-custom <width> <height> [--1x] [--hold <seconds>]
                                       Create a custom-size test display
          ResSwitch --selftest-switch  Switch presets, verify modes, test drift recovery, then release
          ResSwitch --identity-report  Print the stable display identity of each preset
          ResSwitch --version          Print version

        Presets: 1080p, 2k, 4k, 5k, 3440
        """
    )
    exit(0)
}

if arguments.contains("--identity-report") {
    print("ResSwitch display identities")
    let custom = CustomResolutionStore.load().compactMap(Preset.custom(definition:))
    for preset in Preset.all + custom {
        print("")
        print("\(preset.id)  \(preset.displayName)")
        print("  key:     \(DisplayIdentity.identityKey(for: preset))")
        let serials = DisplayIdentity.serials(for: preset)
            .map { String(format: "0x%08x", $0) }
        print("  serials: \(serials.joined(separator: ", "))")
    }
    exit(0)
}

if arguments.contains("--list") {
    print("ResSwitch display list")
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    let backend = PhysicalDisplayBackend()
    let ids = backend.onlineIDs().filter(backend.isPhysical)
    let targets = ids.isEmpty ? "none" : ids.map { "#\($0)" }.joined(separator: ", ")
    print("Physical displays eligible for Virtual Display Only: \(backend.supported ? targets : "unsupported")")
    print("")
    print(DisplayInfo.dump())
    exit(0)
}

if arguments.contains("--watch-displays") || arguments.contains("--restore-displays") {
    var token: UUID?
    if arguments.contains("--watch-displays") {
        guard arguments.count == 3, let session = UUID(uuidString: arguments[2]) else { exit(2) }
        token = session
        _ = FileHandle.standardInput.readData(ofLength: 1)
    }
    do {
        try PhysicalDisplays().restore(ifMatching: token)
        exit(0)
    } catch {
        NSLog("ResSwitch: \(error.localizedDescription)")
        exit(1)
    }
}

for command in ["--query-mode", "--set-mode", "--set-alternate-mode"] {
    if let index = arguments.firstIndex(of: command) {
        runModeHelper(arguments, at: index)
    }
}

if arguments.contains("--selftest-switch") {
    runSwitchTest()
}

if let customTestIndex = arguments.firstIndex(of: "--selftest-custom") {
    runCustomSelfTest(arguments, at: customTestIndex)
}

if let selfTestIndex = arguments.firstIndex(of: "--selftest") {
    let presetID: String
    if selfTestIndex + 1 < arguments.count, !arguments[selfTestIndex + 1].hasPrefix("-") {
        presetID = arguments[selfTestIndex + 1]
    } else {
        presetID = Preset.default.id
    }

    runSelfTest(presetID: presetID, hold: holdArgument(arguments))
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()

// MARK: - Self test

private func holdArgument(_ arguments: [String]) -> TimeInterval {
    guard let holdIndex = arguments.firstIndex(of: "--hold"),
          holdIndex + 1 < arguments.count,
          let value = TimeInterval(arguments[holdIndex + 1]),
          value.isFinite, value < Double(Int.max) else {
        return 0
    }
    return max(0, value)
}

private func runSelfTest(presetID: String, hold: TimeInterval) -> Never {
    guard let preset = Preset.preset(id: presetID) else {
        print(
            "❌ Unknown preset: \(presetID) " +
            "(use 1080p, 2k, 4k, 5k, or 3440)"
        )
        exit(2)
    }
    runSelfTest(preset: preset, hold: hold)
}

/// `--selftest-custom <width> <height> [--1x] [--hold <seconds>]`
///
/// Exercises the same custom-preset path as the Custom Resolution dialog.
/// 2× is the default when the size supports it; pass `--1x` to test the
/// point-perfect variant.
private func runCustomSelfTest(_ arguments: [String], at index: Int) -> Never {
    guard arguments.count > index + 2,
          let width = Int(arguments[index + 1]),
          let height = Int(arguments[index + 2]) else {
        print("❌ Usage: ResSwitch --selftest-custom <width> <height> [--1x] [--hold <seconds>]")
        exit(2)
    }

    let hiDPI = !arguments.contains("--1x") &&
        CustomResolution.isValid(width: width, height: height, hiDPI: true)
    guard let preset = Preset.custom(width: width, height: height, hiDPI: hiDPI) else {
        print("❌ Invalid custom size \(width)×\(height)")
        if case .failure(let error) = CustomResolution.validate(
            width: width,
            height: height,
            hiDPI: hiDPI
        ) {
            print("   \(error.localizedDescription)")
        }
        exit(2)
    }
    runSelfTest(preset: preset, hold: holdArgument(arguments))
}

private func runSelfTest(preset: Preset, hold: TimeInterval) -> Never {
    let controller = VirtualDisplayController.shared
    let scale = preset.usesHiDPI ? "HiDPI" : "1×"

    print("ResSwitch self-test")
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("Preset: \(preset.name)  \(preset.pixelLabel)  \(scale)")
    print("")
    print("== Before")
    print(DisplayInfo.dump())
    print("")
    var finished = false
    var succeeded = false

    controller.apply(preset) { result in
        switch result {
        case .success:
            print("✅ Virtual display ready at \(preset.pixelLabel)")
            print("")
            if let target = controller.activeTarget {
                print("== Created #\(target.id) at \(DisplayModeSize(preset))")
            }
            print("")
            if hold > 0 {
                print("… holding for \(Int(hold))s")
            } else {
                print("… releasing")
            }
            let release = {
                controller.disable(allowingSoleDisplay: true) { disableResult in
                    switch disableResult {
                    case .success:
                        print("✅ Virtual display released")
                        succeeded = true
                    case .failure(let error):
                        print("❌ Release failed: \(error.localizedDescription)")
                    }
                    finished = true
                }
            }
            if hold > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + hold, execute: release)
            } else {
                release()
            }
        case .failure(let error):
            print("❌ Create failed: \(error.localizedDescription)")
            if let suggestion = (error as? LocalizedError)?.recoverySuggestion {
                print("   \(suggestion)")
            }
            controller.disable(allowingSoleDisplay: true) { _ in
                finished = true
            }
        }
    }

    // The create/settle path can take a few seconds, and --hold deliberately
    // delays the release; keep the timeout above both.
    let deadline = Date().addingTimeInterval(50 + hold)
    while !finished, Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    print("")
    print("== After release")
    print(DisplayInfo.dump())

    if !finished {
        print("❌ Self-test timed out")
        exit(1)
    }
    exit(succeeded ? 0 : 1)
}


private func runSwitchTest() -> Never {
    // The first two cover the original built-in switch. The custom 1x sizes
    // are the exact shapes that regressed before 1.0.18: WindowServer used to
    // replace their native mode with a scaled default right after the old
    // display was released.
    let presets: [Preset] = [
        Preset.default,
        Preset.preset(id: "4k")!,
        Preset.custom(width: 1080, height: 900, hiDPI: false)!,
        Preset.custom(width: 3440, height: 1348, hiDPI: false)!,
        Preset.default
    ]
    let controller = VirtualDisplayController.shared
    var allOK = true

    func wait(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    print("ResSwitch switch test")
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    print("")

    for (index, preset) in presets.enumerated() {
        print("== Switch to \(preset.name) \(preset.pixelLabel)")
        var finished = false
        var failure: Error?
        controller.apply(preset) { result in
            if case .failure(let error) = result { failure = error }
            finished = true
        }

        let finishedInTime = wait(until: { finished }, timeout: 50)

        if !finishedInTime {
            print("❌ Switch timed out")
            allOK = false
            break
        }
        if let failure {
            print("❌ Switch failed: \(failure.localizedDescription)")
            allOK = false
            break
        }

        guard let target = controller.activeTarget else {
            print("❌ Switched without an active display ID")
            allOK = false
            break
        }

        let id = target.id
        // The controller now waits for mode stability itself. Wait a little
        // longer here and assert that nothing changes after success is
        // reported—this is the part the old test did not check.
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        guard let actual = freshMode(target), actual == DisplayModeSize(preset) else {
            print(
                "❌ Mode changed after switch: wanted \(preset.logicalWidth)×\(preset.logicalHeight)pt " +
                "\(preset.width)×\(preset.height)px, got \(DisplayInfo.describe(id))"
            )
            allOK = false
            break
        }

        print("✅ Switched to #\(id) at \(actual) — mode verified after 1.0s")
        print("")
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))

        // Change to another mode the way System Settings' "Looks like" picker
        // would. ResSwitch must respect that choice instead of reverting it in
        // the background; clicking the active preset again is the explicit
        // request to restore the preset's mode.
        if index == 3 {
            print("== Inject an alternate mode on display #\(id)")
            guard runTestHelper("--set-alternate-mode", target)?.status == 0 else {
                print("❌ Could not switch display #\(id) to an alternate mode")
                allOK = false
                break
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            guard let alternate = freshMode(target), alternate != DisplayModeSize(preset) else {
                print("❌ Alternate-mode helper did not produce drift")
                allOK = false
                break
            }
            print("… injected: \(alternate)")

            // Give the reconfiguration callback and a menu-open check time to
            // run. Neither may take the mode away from the user.
            controller.refreshState()
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            guard controller.verifiedPreset == nil, freshMode(target) == alternate else {
                print("❌ ResSwitch automatically reverted a manually selected mode")
                allOK = false
                break
            }
            print("✅ Alternate mode left intact (manual selection respected)")

            // Clicking the original preset is an explicit request to
            // restore its target resolution without rebuilding the display.
            var repairFinished = false
            var repairFailure: Error?
            controller.apply(preset) { result in
                if case .failure(let error) = result { repairFailure = error }
                repairFinished = true
            }
            let becameIdle = wait(until: { repairFinished }, timeout: 15)
            guard becameIdle,
                  repairFailure == nil,
                  controller.verifiedPreset == preset, controller.displayID == id,
                  freshMode(target) == DisplayModeSize(preset) else {
                print(
                    "❌ Re-selecting the active preset did not repair the mode " +
                    "(current \(DisplayInfo.describe(id)))"
                )
                allOK = false
                break
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            guard freshMode(target) == DisplayModeSize(preset) else {
                print("❌ Repaired mode did not stay stable")
                allOK = false
                break
            }
            print("✅ Re-selecting the active preset restored the target mode")

            // A correct host mode can still be captured at the old size.
            var refreshed: Result<Void, Error>?
            controller.apply(preset) { refreshed = $0 }
            guard wait(until: { refreshed != nil }, timeout: 25),
                  case .success = refreshed,
                  let replacement = controller.activeTarget,
                  replacement.id != id, replacement.serial != target.serial,
                  !DisplayInfo.onlineIDs().contains(id),
                  freshMode(replacement) == DisplayModeSize(preset) else {
                print("❌ Could not refresh remote capture at the same resolution")
                allOK = false
                break
            }
            print("✅ Replaced #\(id) with #\(replacement.id) at \(preset.pixelLabel)")
            print("")
        }
    }

    print("== Close virtual display")
    var finished = false
    controller.disable(allowingSoleDisplay: true) { result in
        if case .failure(let error) = result {
            print("❌ Close failed: \(error.localizedDescription)")
            allOK = false
        } else {
            print("✅ Closed")
        }
        finished = true
    }

    let deadline = Date().addingTimeInterval(12)
    while !finished, Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    if !finished {
        print("❌ Close timed out")
        allOK = false
    }

    print("")
    print("== After release")
    print(DisplayInfo.dump())
    exit(allOK ? 0 : 1)
}

/// The creating process can have a stale mode list, so self-tests use the
/// same bounded helper and serial checks as the menu app.
private func runTestHelper(
    _ command: String, _ target: DisplayTarget
) -> (status: Int32, output: String)? {
    var result: (Int32, String)?
    DisplayBackend().runHelper(command, target: target, timeout: 4) { result = ($0, $1) }
    let deadline = DispatchTime.now() + 5
    while result == nil, DispatchTime.now() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    return result
}

private func freshMode(_ target: DisplayTarget) -> DisplayModeSize? {
    guard let result = runTestHelper("--query-mode", target),
          result.status == 0 || result.status == 1 else { return nil }
    return DisplayModeSize(result.output)
}

// MARK: - Display mode helper

/// Internal helpers take the display ID, logical width/height, pixel
/// width/height and, for controller requests, the expected device serial.
/// Query returns 0 for a match, 1 for a different mode and 2 for unknown.
/// Writes are restricted to active, unmirrored ResSwitch displays.
private func runModeHelper(_ arguments: [String], at index: Int) -> Never {
    let command = arguments[index]
    guard arguments.count > index + 5,
          let id = CGDirectDisplayID(arguments[index + 1]),
          let requested = DisplayModeSize(arguments[(index + 2)...(index + 5)].joined(separator: " "))
    else { exit(2) }

    // This must precede the other display queries in the fresh process.
    guard let modes = DisplayInfo.modes(id), CGDisplayIsOnline(id) > 0 else { exit(2) }
    if arguments.count > index + 6 {
        guard let serial = UInt32(arguments[index + 6]),
              CGDisplaySerialNumber(id) == serial else { exit(2) }
    }

    let current = DisplayInfo.currentMode(id).map(DisplayModeSize.init)
    if command == "--query-mode" {
        guard let current else { exit(2) }
        print("\(current.width) \(current.height) \(current.pixelWidth) \(current.pixelHeight)")
        exit(current == requested ? 0 : 1)
    }

    guard CGDisplayVendorNumber(id) == DisplayIdentity.vendorID,
          CGDisplayModelNumber(id) == DisplayIdentity.productID,
          CGDisplayIsActive(id) > 0, CGDisplayIsAsleep(id) == 0,
          CGDisplayIsInMirrorSet(id) == 0 else { exit(4) }

    let target: CGDisplayMode?
    if command == "--set-alternate-mode" {
        // Test-only injection, preferring the old half-resolution fallback.
        let others = modes.filter { DisplayModeSize($0) != requested }
        target = others.first {
            $0.pixelWidth == requested.pixelWidth / 2 && $0.pixelHeight == requested.pixelHeight / 2
        } ?? others.max {
            ($0.pixelWidth, $0.pixelHeight) < ($1.pixelWidth, $1.pixelHeight)
        }
    } else {
        target = modes.first { DisplayModeSize($0) == requested }
    }
    guard let target else { exit(2) }
    let expected = DisplayModeSize(target)
    if current == expected { exit(0) }

    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success, let config else { exit(5) }
    guard CGConfigureDisplayWithDisplayMode(config, id, target, nil) == .success else {
        CGCancelDisplayConfiguration(config)
        exit(5)
    }
    guard CGCompleteDisplayConfiguration(config, .forSession) == .success else { exit(5) }

    Thread.sleep(forTimeInterval: 0.3)
    exit(DisplayInfo.currentMode(id).map(DisplayModeSize.init) == expected ? 0 : 3)
}
