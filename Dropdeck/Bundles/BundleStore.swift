import AppKit
import SwiftUI

/// What the App Bundles card is showing.
enum BundleRoute: Equatable {
    case grid
    case folder(UUID)
    /// Nil edits a new bundle.
    case editor(editing: UUID?)
}

/// The user's bundles, saved to UserDefaults, plus where the card is.
@Observable
final class BundleStore {
    static let shared = BundleStore()
    static let defaultsKey = "bundles"

    private(set) var bundles: [AppBundle] {
        didSet { save() }
    }

    private(set) var route: BundleRoute = .grid

    /// The last bundle deleted from the panel and where it was, so it can be
    /// put back. Cleared by the next change and when the panel closes.
    private(set) var recentlyDeleted: (bundle: AppBundle, index: Int)?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode([AppBundle].self, from: data) {
            // Drop repeated IDs so ForEach identity stays unique.
            var seen = Set<UUID>()
            bundles = saved.filter { seen.insert($0.id).inserted }
        } else {
            bundles = []
        }
    }

    func bundle(_ id: UUID) -> AppBundle? {
        bundles.first { $0.id == id }
    }

    /// Resolve just the seven starter apps, avoiding a full catalog scan at launch.
    func installStarterBundles(resolve: (AppRef) -> AppRef? = { app in
        if let installed = AppCatalog.entry(at: URL(fileURLWithPath: app.path)),
           installed.ref.bundleID == app.bundleID { return installed.ref }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return nil }
        return AppRef(bundleID: app.bundleID, path: url.path)
    }) {
        guard defaults.object(forKey: Self.defaultsKey) == nil else { return }
        let essentials = [
            AppRef(bundleID: "com.apple.Safari", path: "/Applications/Safari.app"),
            AppRef(bundleID: "com.apple.mail", path: "/System/Applications/Mail.app"),
            AppRef(bundleID: "com.apple.Notes", path: "/System/Applications/Notes.app"),
            AppRef(bundleID: "com.apple.iCal", path: "/System/Applications/Calendar.app"),
        ]
        let creative = [
            AppRef(bundleID: "com.apple.Photos", path: "/System/Applications/Photos.app"),
            AppRef(bundleID: "com.apple.Preview", path: "/System/Applications/Preview.app"),
            AppRef(bundleID: "com.apple.QuickTimePlayerX", path: "/System/Applications/QuickTime Player.app"),
        ]
        for (name, candidates) in [("Essentials", essentials), ("Creative", creative)] {
            let apps = candidates.compactMap(resolve)
            if !apps.isEmpty { create(name: name, apps: apps) }
        }
    }

    // MARK: Changes

    @discardableResult
    func create(name: String, apps: [AppRef]) -> UUID {
        let bundle = AppBundle(name: name.trimmingCharacters(in: .whitespacesAndNewlines), apps: apps)
        bundles.append(bundle)
        recentlyDeleted = nil
        return bundle.id
    }

    func update(_ id: UUID, name: String, apps: [AppRef]) {
        modify(id) {
            $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            $0.apps = apps
        }
    }

    /// Renames without trimming, for a text field that's still being typed in.
    func rename(_ id: UUID, to name: String) {
        modify(id) { $0.name = name }
    }

    func delete(_ id: UUID) {
        guard let index = bundles.firstIndex(where: { $0.id == id }) else { return }
        let bundle = bundles.remove(at: index)
        recentlyDeleted = (bundle, index)
        switch route {
        case .folder(id), .editor(editing: id): route = .grid
        default: break
        }
    }

    func undoDelete() {
        guard let (bundle, index) = recentlyDeleted else { return }
        recentlyDeleted = nil
        guard self.bundle(bundle.id) == nil else { return }
        bundles.insert(bundle, at: min(index, bundles.count))
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        bundles.move(fromOffsets: source, toOffset: destination)
        recentlyDeleted = nil
    }

    func moveApps(in id: UUID, fromOffsets source: IndexSet, toOffset destination: Int) {
        modify(id) { $0.apps.move(fromOffsets: source, toOffset: destination) }
    }

    func addApps(_ apps: [AppRef], to id: UUID) {
        modify(id) { $0.apps += apps }
    }

    func removeApps(_ bundleIDs: Set<String>, from id: UUID) {
        modify(id) { $0.apps.removeAll { bundleIDs.contains($0.bundleID) } }
    }

    private func modify(_ id: UUID, _ change: (inout AppBundle) -> Void) {
        guard let index = bundles.firstIndex(where: { $0.id == id }) else { return }
        change(&bundles[index])
        recentlyDeleted = nil
    }

    // MARK: Navigation

    func navigate(to route: BundleRoute) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            self.route = route
        }
    }

    /// Steps back one level: editor to its folder (or the grid), folder to
    /// the grid. Returns false when already at the grid.
    @discardableResult
    func goBack() -> Bool {
        switch route {
        case .grid:
            return false
        case .editor(editing: let id?) where bundle(id) != nil:
            navigate(to: .folder(id))
        case .folder, .editor:
            navigate(to: .grid)
        }
        return true
    }

    /// Back to the grid, like iPhone returning to the Home Screen.
    func panelDidClose() {
        route = .grid
        recentlyDeleted = nil
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(bundles) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
