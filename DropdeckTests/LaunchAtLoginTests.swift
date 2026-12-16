import Foundation
import ServiceManagement
import Testing
@testable import Dropdeck

@MainActor
struct LaunchAtLoginTests {
    private final class TestItem: LoginItem {
        var status = SMAppService.Status.notRegistered
        var registrations = 0
        var failRegistration = false

        func register() throws {
            registrations += 1
            if failRegistration { throw CocoaError(.fileWriteNoPermission) }
            status = .enabled
        }

        func unregister() throws { status = .notRegistered }
    }

    private let suite = "LaunchAtLoginTests.\(UUID())"

    @Test func registersOnceAndRespectsRemovalInSystemSettings() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "hasLaunchedDropdeck")
        let item = TestItem()
        let login = LaunchAtLogin(service: item, defaults: defaults)
        login.applyDefault()
        #expect(login.status == .enabled)
        item.status = .notRegistered
        login.refresh()
        #expect(login.status == .notRegistered)
        LaunchAtLogin(service: item, defaults: defaults).applyDefault()
        #expect(item.registrations == 1)
    }

    @Test func respectsPriorRegistrationAndPendingApproval() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for status in [SMAppService.Status.enabled, .requiresApproval] {
            defaults.removePersistentDomain(forName: suite)
            let item = TestItem()
            item.status = status
            let login = LaunchAtLogin(service: item, defaults: defaults)
            login.applyDefault()
            #expect(item.registrations == 0)
            #expect(login.status == status)
        }
    }

    @Test func failedRegistrationCanBeRetriedAndDisabledManually() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let item = TestItem()
        item.failRegistration = true
        let login = LaunchAtLogin(service: item, defaults: defaults)
        login.applyDefault()
        #expect(login.errorMessage != nil)
        #expect(login.status == .notRegistered)
        item.failRegistration = false
        login.setEnabled(true)
        #expect(login.errorMessage == nil)
        #expect(login.status == .enabled)
        login.setEnabled(false)
        LaunchAtLogin(service: item, defaults: defaults).applyDefault()
        #expect(item.status == .notRegistered)
    }
}
