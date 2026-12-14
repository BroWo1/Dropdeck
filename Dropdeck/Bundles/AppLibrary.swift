import AppKit
import UniformTypeIdentifiers

/// Finds installed apps by reading application folders directly. Spotlight
/// would miss apps when indexing is off, and its results arrive late.
nonisolated enum AppCatalog {
    static var roots: [URL] {
        ["/Applications", "/System/Applications", NSHomeDirectory() + "/Applications"]
            .map { URL(fileURLWithPath: $0) }
    }

    /// Apps in `roots` and one folder level below them (Utilities, vendor
    /// folders), sorted by name. The first copy of each bundle ID wins.
    static func scan(roots: [URL] = roots) -> [AppEntry] {
        let fileManager = FileManager.default
        var seen = Set<String>()
        var entries: [AppEntry] = []

        func add(_ url: URL) {
            guard let entry = entry(at: url), seen.insert(entry.ref.bundleID).inserted else { return }
            entries.append(entry)
        }
        func children(of url: URL) -> [URL] {
            let items = (try? fileManager.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            return items.sorted { $0.path < $1.path }
        }

        for root in roots {
            for item in children(of: root) {
                if item.pathExtension == "app" {
                    add(item)
                } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    children(of: item).filter { $0.pathExtension == "app" }.forEach(add)
                }
            }
        }
        return entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The app at `url`, or nil if it isn't an app with a bundle ID.
    static func entry(at url: URL) -> AppEntry? {
        guard url.pathExtension == "app" else { return nil }
        // iPhone and iPad apps keep their Info.plist inside a wrapper.
        let info = ["Contents/Info.plist", "WrappedBundle/Info.plist"].lazy
            .compactMap { NSDictionary(contentsOf: url.appendingPathComponent($0)) as? [String: Any] }
            .first
        guard let info, let bundleID = info["CFBundleIdentifier"] as? String else { return nil }
        return AppEntry(
            ref: AppRef(bundleID: bundleID, path: url.path),
            name: displayName(of: url),
            category: info["LSApplicationCategoryType"] as? String
        )
    }

    /// The Finder name without ".app", which wrapped iPhone apps keep.
    static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

/// Installed and running apps, with names and icons resolved for display.
@Observable
final class AppLibrary {
    static let shared = AppLibrary()

    struct ResolvedApp {
        var url: URL?
        var name: String
        var icon: NSImage
        var isInstalled: Bool { url != nil }
    }

    /// Bundle IDs of running apps, kept current for the running dots.
    private(set) var runningIDs: Set<String> = []
    /// Nil until the first scan finishes.
    private(set) var installed: [AppEntry]?

    @ObservationIgnored private var resolved: [String: ResolvedApp] = [:]
    @ObservationIgnored private var icons: [String: NSImage] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        refreshRunning()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRunning() }
            })
        }
    }

    private func refreshRunning() {
        runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    /// Running apps with a Dock icon, sorted by name, leaving out Dropdeck.
    func runningApps() -> [AppEntry] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != .current }
            .compactMap { app -> AppEntry? in
                guard let bundleID = app.bundleIdentifier, let url = app.bundleURL else { return nil }
                return AppEntry(ref: AppRef(bundleID: bundleID, path: url.path),
                                name: app.localizedName ?? AppCatalog.displayName(of: url))
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Rescans the application folders. The previous list stays up meanwhile.
    func loadInstalled() async {
        installed = await Task.detached(priority: .userInitiated) { AppCatalog.scan() }.value
    }

    /// Finds the app by bundle ID first, so a moved or updated app is still
    /// found, then by its saved path. Cached until `forgetResolved()`.
    func resolve(_ ref: AppRef) -> ResolvedApp {
        if let cached = resolved[ref.bundleID] { return cached }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ref.bundleID)
            ?? (FileManager.default.fileExists(atPath: ref.path) ? URL(fileURLWithPath: ref.path) : nil)
        let app = if let url {
            ResolvedApp(url: url, name: AppCatalog.displayName(of: url), icon: icon(atPath: url.path))
        } else {
            ResolvedApp(url: nil, name: ref.fallbackName, icon: NSWorkspace.shared.icon(for: .application))
        }
        resolved[ref.bundleID] = app
        return app
    }

    func icon(atPath path: String) -> NSImage {
        if let cached = icons[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }

    /// Lets apps that moved, or were installed or removed, resolve afresh.
    func forgetResolved() {
        resolved = [:]
    }
}

/// Launching, quitting and hiding the apps in a bundle.
enum BundleActions {
    static func open(_ ref: AppRef) {
        guard launch(ref, activates: true) else { return }
        PanelState.shared.close()
    }

    /// Opens every installed app in order; only the last comes to the front,
    /// so the screen doesn't flash through each one.
    static func openAll(_ bundle: AppBundle) {
        let installed = bundle.apps.filter { AppLibrary.shared.resolve($0).isInstalled }
        for (index, ref) in installed.enumerated() {
            launch(ref, activates: index == installed.count - 1)
        }
        if !installed.isEmpty { PanelState.shared.close() }
    }

    static func quitAll(_ bundle: AppBundle) {
        runningApps(bundle.apps).forEach { $0.terminate() }
    }

    static func hideAll(_ bundle: AppBundle) {
        runningApps(bundle.apps).forEach { $0.hide() }
    }

    static func quit(_ ref: AppRef) {
        runningApps([ref]).forEach { $0.terminate() }
    }

    static func hide(_ ref: AppRef) {
        runningApps([ref]).forEach { $0.hide() }
    }

    static func showInFinder(_ ref: AppRef) {
        guard let url = AppLibrary.shared.resolve(ref).url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        PanelState.shared.close()
    }

    static func hasRunningApps(_ apps: [AppRef]) -> Bool {
        let running = AppLibrary.shared.runningIDs
        return apps.contains { running.contains($0.bundleID) }
    }

    @discardableResult
    private static func launch(_ ref: AppRef, activates: Bool) -> Bool {
        guard let url = AppLibrary.shared.resolve(ref).url else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: nil)
        return true
    }

    private static func runningApps(_ refs: [AppRef]) -> [NSRunningApplication] {
        refs.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID) }
            .filter { $0 != .current }
    }
}
