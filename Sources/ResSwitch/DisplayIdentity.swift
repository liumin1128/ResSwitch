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
/// WindowServer also restores the last saved mode for an identity, even
/// when its new native mode is the default. Keep a fixed pool and remember
/// which entry started cleanly. Never generate a random serial on retry.
enum DisplayIdentity {
    static let vendorID: UInt32 = 0x5253 // "RS"
    static let productID: UInt32 = 0x0001

    // Keep the original first two built-in serials. During replacement
    // there is one live display and one candidate. Never grow on retry.
    static let slotCount = 2

    static func identityKey(for preset: Preset) -> String {
        let scale = preset.usesHiDPI ? "2x" : "1x"
        return preset.isCustom ? "custom|\(scale)" : "\(preset.id)|\(preset.width)x\(preset.height)|\(scale)"
    }

    private static func pool(key: String) -> [UInt32] {
        let base = fnv1a(key)
        return (0..<slotCount).map { slot in
            let mixed = base &+ UInt32(slot) &* 0x9E37_79B1
            // Avoid 0 and keep the value inside the serial range macOS accepts.
            return (mixed % 0xFFFF_FF00) &+ 1
        }
    }

    static func serials(for preset: Preset, defaults: UserDefaults = .standard) -> [UInt32] {
        let pool = pool(key: identityKey(for: preset))
        let saved = defaults.object(forKey: "displaySlot.\(pool[0])") as? Int
        return saved == 1 ? Array(pool.reversed()) : pool
    }

    static func remember(_ serial: UInt32, for preset: Preset, defaults: UserDefaults = .standard) {
        let pool = pool(key: identityKey(for: preset))
        guard let slot = pool.firstIndex(of: serial) else { return }
        let key = "displaySlot.\(pool[0])"
        guard (defaults.object(forKey: key) as? Int ?? 0) != slot else { return }
        if slot == 0 { defaults.removeObject(forKey: key) }
        else { defaults.set(slot, forKey: key) }
    }

    /// Only discard obsolete numeric hints from older ResSwitch builds.
    static func pruneObsoleteSlots(in defaults: UserDefaults) {
        let keys = Preset.all.map(identityKey) + ["custom|1x", "custom|2x"]
        let allowed = Set(keys.map { "displaySlot.\(pool(key: $0)[0])" })
        let prefix = "displaySlot."
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
            guard UInt32(key.dropFirst(prefix.count)) != nil, let slot = value as? Int else { continue }
            if !allowed.contains(key) || slot != 1 { defaults.removeObject(forKey: key) }
        }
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
