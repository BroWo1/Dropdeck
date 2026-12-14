import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: PanelController?
    private var hotKey: GlobalHotKey?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // LSUIElement starts us hidden. Restore an explicit Dock opt-in before launch finishes.
        DockPolicy.apply(activate: false)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Hosting tests must not seed the user's deck or consume their first launch.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        let forceShow = ProcessInfo.processInfo.arguments.contains("--show-panel")
        #else
        let forceShow = false
        #endif
        let firstLaunch = Self.recordFirstLaunch()
        if firstLaunch {
            DeckStore.shared.installStarterDeck(bundles: .shared)
        }

        // Record system activity from launch so the graph has history when opened.
        SystemMonitor.shared.start()

        let panel = PanelController()
        self.panel = panel
        hotKey = GlobalHotKey(combo: .openPanel) { [weak panel] in
            panel?.toggle()
        }
        if firstLaunch || forceShow {
            DispatchQueue.main.async { panel.show() }
        }
    }

    static func recordFirstLaunch(defaults: UserDefaults = .standard) -> Bool {
        let key = "hasLaunchedDropdeck"
        guard !defaults.bool(forKey: key) else { return false }
        defaults.set(true, forKey: key)
        return true
    }

    /// Clicking the Dock icon opens the panel at the menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.show()
        return false
    }
}
