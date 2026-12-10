import Foundation

/// Finds and removes the ColorSync profiles that ResSwitch itself created, and
/// resets the ColorSync device registry cache so the stale device entries go
/// with them.
///
/// Why this exists: older ResSwitch versions gave every virtual display a
/// random serial number, so macOS treated each switch as a brand-new monitor.
/// It wrote one `ResSwitch · ….icc` per switch into
/// `/Library/ColorSync/Profiles/Displays`, plus one device-registry entry.
/// Those files are owned by root, are never removed, and after a few hundred
/// switches they make ColorSync's profile-cache rebuild take tens of seconds —
/// which is exactly the "System Settings › Displays hangs" symptom.
///
/// The registry cache is a cache: deleting it makes ColorSync rebuild it from
/// the displays that are actually connected. Side effect: custom colour-profile
/// assignments for every display are reset to the system default.
enum DisplayProfileHygiene {
    enum CleanupError: LocalizedError {
        case cancelled
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .cancelled:
                return "Cleanup cancelled"
            case .failed(let message):
                return "Cleanup failed: \(message)"
            }
        }
    }

    struct CleanupResult {
        let movedProfiles: Int
        let backupURL: URL
    }

    static let profileDirectory = URL(
        fileURLWithPath: "/Library/ColorSync/Profiles/Displays",
        isDirectory: true
    )
    static let registryCache = URL(
        fileURLWithPath: "/Library/Caches/ColorSync/com.apple.colorsync.devices"
    )
    static let profileNamePrefix = "ResSwitch"

    /// Sandboxed App Store builds cannot run the privileged cleanup script or
    /// write to `/Library`, so the feature is compiled out there. 1.0.17 keeps
    /// a stable identity per preset, so App Store users never accumulate the
    /// stray profiles this cleans up in the first place.
    static var isAvailable: Bool {
        #if APP_STORE
        return false
        #else
        return true
        #endif
    }

    /// ICC files in the system profile directory that carry a ResSwitch prefix.
    static func staleProfiles() -> [URL] {
        guard let names = try? FileManager.default.contentsOfDirectory(
            atPath: profileDirectory.path
        ) else {
            return []
        }
        return names
            .filter { $0.hasPrefix(profileNamePrefix) && $0.hasSuffix(".icc") }
            .sorted()
            .map { profileDirectory.appendingPathComponent($0) }
    }

    static func staleProfileCount() -> Int {
        staleProfiles().count
    }

    static var hasStaleData: Bool {
        staleProfileCount() > 0
    }

    /// Moves the ResSwitch profiles into a dated folder on the Desktop, deletes
    /// the ColorSync registry cache and restarts the ColorSync daemons.
    ///
    /// Requires administrator rights: the profiles are root-owned and the
    /// registry cache is only writable by root, so this goes through the
    /// standard macOS authorisation dialog.
    static func cleanUp(completion: @escaping (Result<CleanupResult, Error>) -> Void) {
        let backup = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop", isDirectory: true)
            .appendingPathComponent("ResSwitch-Cleanup-\(timestamp())", isDirectory: true)

        let script = cleanupScript(backup: backup)
        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ResSwitch-cleanup-\(UUID().uuidString).sh")

        do {
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        } catch {
            completion(.failure(error))
            return
        }
        defer { try? FileManager.default.removeItem(at: scriptURL) }

        let source = """
        do shell script "/bin/bash \(shellQuote(scriptURL.path))" \
        with administrator privileges
        """

        var errorInfo: NSDictionary?
        guard let appleScript = NSAppleScript(source: source) else {
            completion(.failure(CleanupError.failed("Couldn't build the cleanup script")))
            return
        }
        let output = appleScript.executeAndReturnError(&errorInfo)

        if let errorInfo {
            let number = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
            if number == -128 { // errAEEventNotPermitted: user cancelled the prompt
                completion(.failure(CleanupError.cancelled))
            } else {
                let message = errorInfo[NSAppleScript.errorMessage] as? String
                    ?? "unknown error"
                completion(.failure(CleanupError.failed(message)))
            }
            return
        }

        // The daemons are restarted by the privileged script; the per-user
        // agent is ours to restart.
        restartUserAgent()

        let lastLine = output.stringValue?
            .split(separator: "\n")
            .last
            .map(String.init) ?? ""
        let moved = Int(lastLine.replacingOccurrences(of: "moved=", with: "")) ?? 0
        completion(.success(CleanupResult(movedProfiles: moved, backupURL: backup)))
    }

    // MARK: - Helpers

    private static func cleanupScript(backup: URL) -> String {
        """
        set -u
        BACKUP=\(shellQuote(backup.path))
        mkdir -p "$BACKUP" || exit 1
        cd /Library/ColorSync/Profiles/Displays || exit 1
        moved=0
        for f in *; do
            case "$f" in
                \(profileNamePrefix)*)
                    if mv -- "$f" "$BACKUP/"; then
                        moved=$((moved + 1))
                    fi
                    ;;
            esac
        done
        if [ -f /Library/Caches/ColorSync/com.apple.colorsync.devices ]; then
            cp /Library/Caches/ColorSync/com.apple.colorsync.devices "$BACKUP/" 2>/dev/null || true
            rm -f /Library/Caches/ColorSync/com.apple.colorsync.devices
        fi
        killall colorsyncd 2>/dev/null || true
        killall colorsync.displayservices 2>/dev/null || true
        echo "moved=$moved"
        """
    }

    private static func restartUserAgent() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        process.arguments = ["colorsync.useragent"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
