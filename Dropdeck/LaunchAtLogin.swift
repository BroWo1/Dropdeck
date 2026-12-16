import Foundation
import Observation
import ServiceManagement

protocol LoginItem {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItem {}

@Observable
final class LaunchAtLogin {
    static let shared = LaunchAtLogin(service: SMAppService.mainApp, defaults: .standard)

    private static let defaultAppliedKey = "launchAtLogin.defaultApplied"
    private let service: any LoginItem
    private let defaults: UserDefaults
    private(set) var status: SMAppService.Status
    private(set) var errorMessage: String?

    init(service: any LoginItem, defaults: UserDefaults) {
        self.service = service
        self.defaults = defaults
        status = service.status
    }

    // Apply the new default once, including on upgrades. A later removal in
    // System Settings must survive both app launches and updates.
    func applyDefault() {
        guard !defaults.bool(forKey: Self.defaultAppliedKey) else { return }
        refresh()
        guard status != .notFound else { return }
        if status == .notRegistered {
            setEnabled(true)
        } else {
            defaults.set(true, forKey: Self.defaultAppliedKey)
        }
    }

    func refresh() {
        let current = service.status
        if status != current { errorMessage = nil }
        status = current
    }

    func setEnabled(_ enabled: Bool) {
        defaults.set(true, forKey: Self.defaultAppliedKey)
        errorMessage = nil
        refresh()
        guard enabled != (status == .enabled) else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        refresh()
    }
}
