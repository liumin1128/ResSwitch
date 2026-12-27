import Foundation

/// Only the menu app owns a session. Mode helpers and self-tests use the
/// controller directly so temporary displays never change the next launch.
struct DisplaySession {
    let controller: VirtualDisplayController
    let defaults: UserDefaults
    private static let key = "lastDisplayPreset"

    private enum Selection: Codable {
        case builtIn(String)
        case custom(CustomResolutionDefinition)
    }

    private var selection: Selection? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(Selection.self, from: data)
    }

    var lastPreset: Preset? {
        switch selection {
        case .builtIn(let id):
            return Preset.preset(id: id)
        case .custom(let saved):
            guard !saved.id.isEmpty,
                  CustomResolutionStore.definition(id: saved.id, defaults: defaults) != nil else { return nil }
            // The editor saves changes before applying them. A failed edit
            // must not replace the size and scale that actually worked.
            return Preset.custom(definition: saved)
        case nil:
            return nil
        }
    }

    func apply(_ preset: Preset, rebuild: Bool = false, completion: @escaping VirtualDisplayController.Completion) {
        controller.apply(preset, captureLayout: true, rebuild: rebuild) { result in
            if case .success = result, let target = controller.activeTarget {
                DisplayIdentity.remember(target.serial, for: preset, defaults: defaults)
                remember(preset)
            }
            completion(result)
        }
    }

    private func remember(_ preset: Preset) {
        guard lastPreset != preset else { return }
        let saved: Selection
        if let id = preset.customKey {
            saved = .custom(CustomResolutionDefinition(
                id: id, name: preset.name, width: preset.width, height: preset.height, hiDPI: preset.usesHiDPI
            ))
        } else {
            guard !preset.isCustom else { return }
            saved = .builtIn(preset.id)
        }
        guard let data = try? JSONEncoder().encode(saved) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// An explicit close persists across launches. App termination only
    /// releases the device and leaves the last successful selection intact.
    func close(allowingSoleDisplay: Bool, completion: @escaping VirtualDisplayController.Completion) {
        controller.disable(allowingSoleDisplay: allowingSoleDisplay) { result in
            if case .success = result { defaults.removeObject(forKey: Self.key) }
            completion(result)
        }
    }

    func removeCustomResolution(id: String) {
        CustomResolutionStore.remove(id: id, defaults: defaults)
        if case .custom(let saved) = selection, saved.id == id {
            defaults.removeObject(forKey: Self.key)
        }
    }
}
