import AppKit

/// Switches between a regular app (Dock icon, app menu) and a menu-bar-only
/// accessory app, driven by the "Show in Dock" setting.
enum DockPolicy {
    static let defaultsKey = "showInDock"
    static let defaultValue = false

    static func activationPolicy(defaults: UserDefaults = .standard) -> NSApplication.ActivationPolicy {
        let showInDock = defaults.object(forKey: defaultsKey) as? Bool ?? defaultValue
        return showInDock ? .regular : .accessory
    }

    static func apply(activate: Bool = true) {
        let policy = activationPolicy()
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        if activate {
            // Changing policy deactivates the app; bring the Settings window back.
            DispatchQueue.main.async { NSApp.activate() }
        }
    }
}
