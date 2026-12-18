import AppKit
import Foundation

private let arguments = CommandLine.arguments
private let appVersion =
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.19"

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
    for preset in Preset.all {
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
    print("")
    print(DisplayInfo.dump())
    exit(0)
}

if let index = arguments.firstIndex(of: "--set-mode") {
    runSetMode(arguments, at: index)
}

if let index = arguments.firstIndex(of: "--query-mode") {
    runQueryMode(arguments, at: index)
}

if let index = arguments.firstIndex(of: "--set-alternate-mode") {
    runSetAlternateMode(arguments, at: index)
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
          let value = TimeInterval(arguments[holdIndex + 1]) else {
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
            print("== Created")
            print(DisplayInfo.dump())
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
    let deadline = Date().addingTimeInterval(25 + hold)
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

        let finishedInTime = wait(until: { finished }, timeout: 20)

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

        guard let id = controller.displayID else {
            print("❌ Switched without an active display ID")
            allOK = false
            break
        }

        // The controller now waits for mode stability itself. Wait a little
        // longer here and assert that nothing changes after success is
        // reported—this is the part the old test did not check.
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        guard freshModeMatches(displayID: id, preset: preset) else {
            print(
                "❌ Mode changed after switch: wanted \(preset.logicalWidth)×\(preset.logicalHeight)pt " +
                "\(preset.width)×\(preset.height)px, got \(DisplayInfo.describe(id))"
            )
            allOK = false
            break
        }

        print("✅ Switched to \(preset.pixelLabel) — mode verified after 1.0s")
        print(DisplayInfo.dump())
        print("")
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))

        // Change to another mode the way System Settings' "Looks like" picker
        // would. ResSwitch must respect that choice instead of reverting it in
        // the background; clicking the active preset again is the explicit
        // request to restore the preset's mode.
        if index == 3 {
            print("== Inject an alternate mode on display #\(id)")
            guard injectAlternateMode(displayID: id, preset: preset) else {
                print("❌ Could not switch display #\(id) to an alternate mode")
                allOK = false
                break
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            guard !freshModeMatches(displayID: id, preset: preset) else {
                print("❌ Alternate-mode helper did not produce drift")
                allOK = false
                break
            }
            print("… injected: \(DisplayInfo.describe(id))")

            // Give the reconfiguration callback and a menu-open check time to
            // run. Neither may take the mode away from the user.
            RunLoop.main.run(until: Date().addingTimeInterval(1.2))
            guard !freshModeMatches(displayID: id, preset: preset) else {
                print("❌ ResSwitch automatically reverted a manually selected mode")
                allOK = false
                break
            }
            print("✅ Alternate mode left intact (manual selection respected)")

            // Clicking the currently checked preset is an explicit request to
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
                  controller.activePreset == preset,
                  freshModeMatches(displayID: id, preset: preset) else {
                print(
                    "❌ Re-selecting the active preset did not repair the mode " +
                    "(current \(DisplayInfo.describe(id)))"
                )
                allOK = false
                break
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            guard freshModeMatches(displayID: id, preset: preset) else {
                print("❌ Repaired mode did not stay stable")
                allOK = false
                break
            }
            print("✅ Re-selecting the active preset restored the target mode")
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

private func freshModeMatches(displayID: CGDirectDisplayID, preset: Preset) -> Bool {
    guard let executable = Bundle.main.executableURL else { return false }
    let helper = Process()
    helper.executableURL = executable
    helper.arguments = [
        "--query-mode",
        "\(displayID)",
        "\(preset.logicalWidth)",
        "\(preset.logicalHeight)",
        "\(preset.width)",
        "\(preset.height)"
    ]
    helper.standardOutput = FileHandle.nullDevice
    helper.standardError = FileHandle.nullDevice

    do {
        try helper.run()
        helper.waitUntilExit()
        return helper.terminationStatus == 0
    } catch {
        NSLog("ResSwitch: could not launch query-mode helper: \(error.localizedDescription)")
        return false
    }
}

private func injectAlternateMode(displayID: CGDirectDisplayID, preset: Preset) -> Bool {
    guard let executable = Bundle.main.executableURL else { return false }
    let helper = Process()
    helper.executableURL = executable
    helper.arguments = [
        "--set-alternate-mode",
        "\(displayID)",
        "\(preset.logicalWidth)",
        "\(preset.logicalHeight)",
        "\(preset.width)",
        "\(preset.height)"
    ]
    helper.standardOutput = FileHandle.nullDevice
    helper.standardError = FileHandle.nullDevice

    do {
        try helper.run()
        helper.waitUntilExit()
        return helper.terminationStatus == 0
    } catch {
        NSLog("ResSwitch: could not launch alternate-mode helper: \(error.localizedDescription)")
        return false
    }
}

// MARK: - Display mode helper

/// `ResSwitch --set-mode <displayID> <logicalW> <logicalH> <pixelW> <pixelH>`
///
/// Started by `VirtualDisplayController` after a virtual display comes online.
/// A fresh process is used because a process that has already queried displays
/// before creating a virtual display cannot read that display's mode list
/// (macOS 26/27 quirk), while a new process can.
///
/// Exit codes: 0 applied, 2 mode not found, 3 mode did not stick,
/// 4 display offline, 5 configuration rejected.
private func runSetMode(_ arguments: [String], at index: Int) -> Never {
    guard arguments.count > index + 5,
          let displayID = CGDirectDisplayID(arguments[index + 1]),
          let logicalWidth = Int(arguments[index + 2]),
          let logicalHeight = Int(arguments[index + 3]),
          let pixelWidth = Int(arguments[index + 4]),
          let pixelHeight = Int(arguments[index + 5]) else {
        exit(2)
    }

    func matches(_ mode: CGDisplayMode) -> Bool {
        mode.width == logicalWidth &&
            mode.height == logicalHeight &&
            mode.pixelWidth == pixelWidth &&
            mode.pixelHeight == pixelHeight
    }

    // Read the mode list before any other display query: that is the call the
    // creating process cannot make reliably. The duplicate-mode option is
    // required to see the 2x variants of the "looks like" sizes.
    let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
    guard let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
        exit(2)
    }
    guard CGDisplayIsOnline(displayID) != 0 else {
        exit(4)
    }
    if let current = CGDisplayCopyDisplayMode(displayID), matches(current) {
        exit(0)
    }
    guard let target = modes.first(where: matches) else {
        exit(2)
    }

    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success,
          let config else {
        exit(5)
    }
    guard CGConfigureDisplayWithDisplayMode(config, displayID, target, nil) == .success else {
        CGCancelDisplayConfiguration(config)
        exit(5)
    }
    guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
        exit(5)
    }

    Thread.sleep(forTimeInterval: 0.3)
    if let current = CGDisplayCopyDisplayMode(displayID), matches(current) {
        exit(0)
    }
    exit(3)
}

/// `ResSwitch --query-mode <displayID> <logicalW> <logicalH> <pixelW> <pixelH>`
///
/// Exit codes: 0 target mode is active, 1 another mode is active, 2 unable to
/// read the display's mode list/current mode.
private func runQueryMode(_ arguments: [String], at index: Int) -> Never {
    guard arguments.count > index + 5,
          let displayID = CGDirectDisplayID(arguments[index + 1]),
          let logicalWidth = Int(arguments[index + 2]),
          let logicalHeight = Int(arguments[index + 3]),
          let pixelWidth = Int(arguments[index + 4]),
          let pixelHeight = Int(arguments[index + 5]) else {
        exit(2)
    }

    let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
    guard CGDisplayCopyAllDisplayModes(displayID, options) != nil,
          CGDisplayIsOnline(displayID) != 0,
          let current = CGDisplayCopyDisplayMode(displayID) else {
        exit(2)
    }

    let matches = current.width == logicalWidth &&
        current.height == logicalHeight &&
        current.pixelWidth == pixelWidth &&
        current.pixelHeight == pixelHeight
    exit(matches ? 0 : 1)
}

/// Test-only helper: select a valid mode other than the requested preset mode.
///
/// Used by `--selftest-switch` to simulate the scaled fallback WindowServer
/// picks after display sleep. Prefer an exact half-size fallback when one
/// exists so the test resembles the real failure as closely as possible.
private func runSetAlternateMode(_ arguments: [String], at index: Int) -> Never {
    guard arguments.count > index + 5,
          let displayID = CGDirectDisplayID(arguments[index + 1]),
          let logicalWidth = Int(arguments[index + 2]),
          let logicalHeight = Int(arguments[index + 3]),
          let pixelWidth = Int(arguments[index + 4]),
          let pixelHeight = Int(arguments[index + 5]) else {
        exit(2)
    }

    func matches(_ mode: CGDisplayMode) -> Bool {
        mode.width == logicalWidth &&
            mode.height == logicalHeight &&
            mode.pixelWidth == pixelWidth &&
            mode.pixelHeight == pixelHeight
    }

    let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
    guard let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
        exit(2)
    }
    guard CGDisplayIsOnline(displayID) != 0 else {
        exit(4)
    }
    if let current = CGDisplayCopyDisplayMode(displayID), !matches(current) {
        exit(0)
    }

    let candidates = modes.filter { !matches($0) }
    let halfSize = candidates.first {
        $0.pixelWidth == pixelWidth / 2 && $0.pixelHeight == pixelHeight / 2
    }
    guard let target = halfSize ?? candidates.max(by: {
        ($0.pixelWidth, $0.pixelHeight) < ($1.pixelWidth, $1.pixelHeight)
    }) else {
        exit(2)
    }

    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success,
          let config else {
        exit(5)
    }
    guard CGConfigureDisplayWithDisplayMode(config, displayID, target, nil) == .success else {
        CGCancelDisplayConfiguration(config)
        exit(5)
    }
    guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
        exit(5)
    }

    Thread.sleep(forTimeInterval: 0.3)
    if let current = CGDisplayCopyDisplayMode(displayID), !matches(current) {
        exit(0)
    }
    exit(3)
}
