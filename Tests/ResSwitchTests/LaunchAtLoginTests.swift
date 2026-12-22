import AppKit
import ServiceManagement
import Testing
@testable import ResSwitch

private final class TestLoginItem: LoginItemService {
    enum Failure: Error { case denied }
    var status: SMAppService.Status = .notRegistered
    var registrationStatus: SMAppService.Status = .enabled
    var failRegistration = false
    var registrations = 0
    var removals = 0

    func register() throws {
        registrations += 1
        status = registrationStatus
        if failRegistration { throw Failure.denied }
    }

    func unregister() throws {
        removals += 1
        status = .notRegistered
    }
}

@MainActor @Test func loginItemTracksSystemSettingsAndOnlyChangesOnClick() throws {
    let service = TestLoginItem()
    var settingsOpened = 0
    let login = LaunchAtLogin(service: service) { settingsOpened += 1 }
    let item = NSMenuItem()
    login.refresh(item)
    #expect(item.state == .off)
    #expect(service.registrations == 0)
    try login.toggle()
    login.refresh(item)
    #expect(item.state == .on)
    #expect(service.registrations == 1)

    service.status = .requiresApproval
    login.refresh(item)
    #expect(item.state == .off)
    #expect(item.title.contains("System Settings"))
    try login.toggle()
    #expect(settingsOpened == 1)
    #expect(service.registrations == 1)
    #expect(service.removals == 0)

    service.status = .enabled
    try login.toggle()
    login.refresh(item)
    #expect(service.removals == 1)
    #expect(item.state == .off)
    #expect(item.title == "Launch at Login")
}

@MainActor @Test func registrationRequiringApprovalOpensSettingsAndErrorsAreReported() throws {
    let service = TestLoginItem()
    var settingsOpened = 0
    let login = LaunchAtLogin(service: service) { settingsOpened += 1 }
    service.registrationStatus = .requiresApproval
    try login.toggle()
    #expect(settingsOpened == 1)
    service.status = .notRegistered
    service.failRegistration = true
    try login.toggle()
    #expect(settingsOpened == 2)
    service.status = .notRegistered
    service.registrationStatus = .notRegistered
    #expect(throws: TestLoginItem.Failure.denied) { try login.toggle() }
    #expect(settingsOpened == 2)
}
