import AppKit
import ServiceManagement

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// System Settings can change the registration while the app is running.
/// Always read the current status, including immediately before a click.
struct LaunchAtLogin {
    private let service: LoginItemService?
    private let openSettings: () -> Void

    init(
        service: LoginItemService? = Bundle.main.bundleURL.pathExtension == "app" ? SMAppService.mainApp : nil,
        openSettings: @escaping () -> Void = SMAppService.openSystemSettingsLoginItems
    ) {
        self.service = service
        self.openSettings = openSettings
    }

    func refresh(_ item: NSMenuItem) {
        let status = service?.status ?? .notFound
        item.title = status == .requiresApproval ? "Launch at Login · Open System Settings…" : "Launch at Login"
        item.state = status == .enabled ? .on : .off
        item.isEnabled = service != nil
        item.toolTip = service == nil
            ? "Run ResSwitch.app to manage login items."
            : "Start ResSwitch when you log in to this Mac."
    }

    func toggle() throws {
        guard let service else { return }
        switch service.status {
        case .enabled:
            try service.unregister()
        case .requiresApproval:
            openSettings()
        case .notRegistered, .notFound:
            do {
                try service.register()
            } catch {
                guard service.status == .requiresApproval else { throw error }
            }
            if service.status == .requiresApproval { openSettings() }
        @unknown default:
            openSettings()
        }
    }
}
