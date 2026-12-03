import Foundation

/// A named, persisted custom resolution shown under the menu's
/// `Custom Resolutions` submenu.
///
/// `width`/`height` are always client pixels. `hiDPI` selects a 2x backing
/// store with a half-sized logical desktop, exactly like the built-in presets.
struct CustomResolutionDefinition: Codable, Equatable, Identifiable {
    /// Keeps menu titles and the remote display name manageable.
    static let maximumNameLength = 40

    let id: String
    var name: String
    var width: Int
    var height: Int
    var hiDPI: Bool

    var pixelLabel: String { "\(width)×\(height)" }
    var logicalWidth: Int { hiDPI ? width / 2 : width }
    var logicalHeight: Int { hiDPI ? height / 2 : height }
    var scaleLabel: String { hiDPI ? "2×" : "1×" }

    var size: CustomResolution.Size {
        CustomResolution.Size(width: width, height: height, hiDPI: hiDPI)
    }

    /// The menu row. 2x entries also show the resulting logical desktop so a
    /// 2880×1800 / 2× definition reads as "2880×1800 · 2× → 1440×900".
    var menuTitle: String {
        if hiDPI {
            return "\(name) · \(width)×\(height) · 2× → \(logicalWidth)×\(logicalHeight)"
        }
        return "\(name) · \(width)×\(height) · 1×"
    }
}

/// Small JSON-backed store for user-created custom resolutions.
///
/// The store deliberately has no cap: these are named shortcuts, not a recent
/// history. Invalid or blank records left over from older builds are filtered
/// out when loading. `defaults` is injectable so the store can be exercised
/// against a throwaway suite.
enum CustomResolutionStore {
    private static let key = "customResolutions"

    static func load(defaults: UserDefaults = .standard) -> [CustomResolutionDefinition] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(
                  [CustomResolutionDefinition].self,
                  from: data
              ) else {
            return []
        }

        return decoded.compactMap { definition in
            let name = definition.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty,
                  name.count <= CustomResolutionDefinition.maximumNameLength,
                  CustomResolution.isValid(
                      width: definition.width,
                      height: definition.height,
                      hiDPI: definition.hiDPI
                  ) else {
                return nil
            }
            var normalized = definition
            normalized.name = name
            return normalized
        }
    }

    static func save(
        _ definitions: [CustomResolutionDefinition],
        defaults: UserDefaults = .standard
    ) {
        guard let data = try? JSONEncoder().encode(definitions) else { return }
        defaults.set(data, forKey: key)
    }

    @discardableResult
    static func add(
        _ definition: CustomResolutionDefinition,
        defaults: UserDefaults = .standard
    ) -> CustomResolutionDefinition {
        var definitions = load(defaults: defaults)
        definitions.removeAll { $0.id == definition.id }
        definitions.insert(definition, at: 0)
        save(definitions, defaults: defaults)
        return definition
    }

    /// Edits keep their position in the menu and their `id`, so the active
    /// checkmark follows the entry across a rename or size change.
    static func update(
        _ definition: CustomResolutionDefinition,
        defaults: UserDefaults = .standard
    ) {
        var definitions = load(defaults: defaults)
        if let index = definitions.firstIndex(where: { $0.id == definition.id }) {
            definitions[index] = definition
        } else {
            definitions.insert(definition, at: 0)
        }
        save(definitions, defaults: defaults)
    }

    static func remove(id: String, defaults: UserDefaults = .standard) {
        var definitions = load(defaults: defaults)
        definitions.removeAll { $0.id == id }
        save(definitions, defaults: defaults)
    }

    static func definition(
        id: String,
        defaults: UserDefaults = .standard
    ) -> CustomResolutionDefinition? {
        load(defaults: defaults).first { $0.id == id }
    }

    /// Case-insensitive duplicate-name check. `excluding` lets the edit dialog
    /// keep the definition's current name.
    static func nameExists(
        _ name: String,
        excluding id: String? = nil,
        defaults: UserDefaults = .standard
    ) -> Bool {
        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return false }
        return load(defaults: defaults).contains { definition in
            definition.id != id &&
                definition.name
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased() == normalized
        }
    }
}
