import Foundation

/// Stable identity for ResSwitch virtual displays.
///
/// macOS derives a ColorSync device UUID — and therefore the per-display ICC
/// file in `/Library/ColorSync/Profiles/Displays` plus the entry in the
/// ColorSync device registry — from the display's EDID identity: vendor,
/// product and serial number. A random serial makes every switch look like a
/// brand-new monitor, so macOS writes a new `ResSwitch · ….icc` for every
/// single switch. Those files are owned by root and are never cleaned up; a
/// few hundred switches later, ColorSync's profile-cache rebuild becomes so
/// slow that System Settings › Displays hangs for tens of seconds (and
/// `colorsync.useragent`/`colorsyncd` burn a full CPU core in the background).
///
/// This type derives a deterministic serial per preset, so one preset always
/// maps to one display identity and reuses one ICC file.
///
/// A single serial is not enough on its own: switching from preset A to B and
/// back within a few seconds means A's previous instance is still registered
/// when the new one is created, and `CGVirtualDisplayDescriptor` rejects a
/// duplicate identity. A tiny ring of slots solves that without giving up
/// stability: slot 0 is preferred (the common case reuses it forever), and
/// higher slots are only used while a previous instance of the same preset is
/// still alive. At most `slotCount` ICCs can exist per preset.
enum DisplayIdentity {
    static let vendorID: UInt32 = 0x5253 // "RS"
    static let productID: UInt32 = 0x0001

    /// Upper bound on identities per preset; bounded growth is the whole point.
    static let slotCount = 4

    /// Everything that makes two presets different displays. Built-in presets
    /// use their stable id; saved custom resolutions use `custom:<uuid>`; the
    /// unnamed CLI custom preset is distinguished by size and scale.
    static func identityKey(for preset: Preset) -> String {
        "\(preset.id)|\(preset.width)x\(preset.height)|\(preset.usesHiDPI ? "2x" : "1x")"
    }

    /// Candidate serials for a preset, most-preferred first. Deterministic
    /// across launches, so the first candidate keeps mapping to the same ICC.
    static func serials(for preset: Preset) -> [UInt32] {
        let base = fnv1a(identityKey(for: preset))
        return (0..<slotCount).map { slot in
            let mixed = base &+ UInt32(slot) &* 0x9E37_79B1
            // Avoid 0 and keep the value inside the serial range macOS accepts.
            return (mixed % 0xFFFF_FF00) &+ 1
        }
    }

    /// The serial that should normally be used for `preset`.
    static func preferredSerial(for preset: Preset) -> UInt32 {
        serials(for: preset)[0]
    }

    private static func fnv1a(_ string: String) -> UInt32 {
        var hash: UInt32 = 2_166_136_261
        for byte in string.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return hash
    }
}
