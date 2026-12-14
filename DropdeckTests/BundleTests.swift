import Foundation
import Testing
@testable import Dropdeck

private func ref(_ id: String) -> AppRef {
    AppRef(bundleID: "com.example.\(id)", path: "/Applications/\(id.capitalized).app")
}

@MainActor
struct BundleStoreTests {
    let defaults: UserDefaults

    init() {
        let suite = "BundleStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    @Test func createUpdateAndPersist() {
        let store = BundleStore(defaults: defaults)
        let id = store.create(name: "  Dev  ", apps: [ref("xcode"), ref("terminal")])
        store.update(id, name: "Code", apps: [ref("terminal"), ref("xcode"), ref("safari")])

        let reloaded = BundleStore(defaults: defaults)
        #expect(reloaded.bundles.count == 1)
        #expect(reloaded.bundle(id)?.name == "Code")
        #expect(reloaded.bundle(id)?.apps.map(\.bundleID) == ["com.example.terminal", "com.example.xcode", "com.example.safari"])
    }

    @Test func createTrimsName() {
        let store = BundleStore(defaults: defaults)
        let id = store.create(name: "  Dev  ", apps: [])
        #expect(store.bundle(id)?.name == "Dev")
    }

    @Test func addingAnAppTwiceKeepsOneCopy() {
        let store = BundleStore(defaults: defaults)
        let id = store.create(name: "Dev", apps: [ref("xcode"), ref("xcode")])
        store.addApps([ref("terminal"), ref("xcode")], to: id)
        #expect(store.bundle(id)?.apps == [ref("xcode"), ref("terminal")])
    }

    @Test func reorderAndRemoveApps() {
        let store = BundleStore(defaults: defaults)
        let id = store.create(name: "Dev", apps: [ref("a"), ref("b"), ref("c")])
        store.moveApps(in: id, fromOffsets: [2], toOffset: 0)
        #expect(store.bundle(id)?.apps.map(\.id) == ["com.example.c", "com.example.a", "com.example.b"])
        store.removeApps(["com.example.a"], from: id)
        #expect(store.bundle(id)?.apps.map(\.id) == ["com.example.c", "com.example.b"])
    }

    @Test func reorderBundles() {
        let store = BundleStore(defaults: defaults)
        let first = store.create(name: "One", apps: [])
        let second = store.create(name: "Two", apps: [])
        store.move(fromOffsets: [1], toOffset: 0)
        #expect(store.bundles.map(\.id) == [second, first])
    }

    @Test func deleteThenUndoRestoresPlace() {
        let store = BundleStore(defaults: defaults)
        let a = store.create(name: "A", apps: [])
        let b = store.create(name: "B", apps: [])
        let c = store.create(name: "C", apps: [])
        store.delete(b)
        #expect(store.bundles.map(\.id) == [a, c])
        #expect(store.recentlyDeleted?.bundle.id == b)
        store.undoDelete()
        #expect(store.bundles.map(\.id) == [a, b, c])
        #expect(store.recentlyDeleted == nil)
    }

    @Test func anotherChangeClearsUndo() {
        let store = BundleStore(defaults: defaults)
        let a = store.create(name: "A", apps: [])
        let b = store.create(name: "B", apps: [])
        store.delete(a)
        store.rename(b, to: "Bee")
        #expect(store.recentlyDeleted == nil)
    }

    @Test func deletingTheOpenBundleReturnsToGrid() {
        let store = BundleStore(defaults: defaults)
        let id = store.create(name: "Dev", apps: [])
        store.navigate(to: .folder(id))
        store.delete(id)
        #expect(store.route == .grid)
    }

    @Test func goBackStepsOneLevel() {
        let store = BundleStore(defaults: defaults)
        let id = store.create(name: "Dev", apps: [])
        #expect(store.goBack() == false)

        store.navigate(to: .editor(editing: id))
        #expect(store.goBack())
        #expect(store.route == .folder(id))
        #expect(store.goBack())
        #expect(store.route == .grid)

        store.navigate(to: .editor(editing: nil))
        #expect(store.goBack())
        #expect(store.route == .grid)
    }

    @Test func corruptSavedDataStartsEmpty() {
        defaults.set(Data("not json".utf8), forKey: BundleStore.defaultsKey)
        #expect(BundleStore(defaults: defaults).bundles.isEmpty)
    }

    @Test func savedBundlesWithMissingFieldsStillLoad() {
        let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","apps":[{"bundleID":"com.example.a","path":"/A.app"},{"bundleID":"com.example.a","path":"/A.app"}],"color":"blue"}]"#
        defaults.set(Data(json.utf8), forKey: BundleStore.defaultsKey)
        let bundles = BundleStore(defaults: defaults).bundles
        #expect(bundles.count == 1)
        #expect(bundles.first?.name == "")
        #expect(bundles.first?.displayName == "Untitled")
        #expect(bundles.first?.apps.count == 1)
    }
}

struct AppCategoryTests {
    @Test func readableNames() {
        #expect(AppCategory.displayName("public.app-category.developer-tools") == "Developer Tools")
        #expect(AppCategory.displayName("public.app-category.graphics-design") == "Graphics & Design")
        #expect(AppCategory.displayName("public.app-category.puzzle-games") == "Games")
        #expect(AppCategory.displayName("public.app-category.productivity") == "Productivity")
        #expect(AppCategory.displayName("com.example.other") == nil)
        #expect(AppCategory.displayName("public.app-category.") == nil)
    }

    @Test func defaultBundleName() {
        #expect(AppCategory.defaultBundleName(firstAppCategory: "public.app-category.music") == "Music")
        #expect(AppCategory.defaultBundleName(firstAppCategory: nil) == "New Bundle")
    }
}

@MainActor
struct AppLibraryTests {
    @Test func movedAppIsFoundByBundleID() {
        let moved = AppRef(bundleID: "com.apple.calculator", path: "/Nowhere/Calculator.app")
        let app = AppLibrary().resolve(moved)
        #expect(app.isInstalled)
        #expect(app.url?.lastPathComponent == "Calculator.app")
    }

    @Test func missingAppKeepsItsNameFromThePath() {
        let missing = AppRef(bundleID: "com.example.not-installed", path: "/Applications/Gone Away.app")
        let app = AppLibrary().resolve(missing)
        #expect(!app.isInstalled)
        #expect(app.name == "Gone Away")
    }

    @Test func catalogFindsSystemApps() {
        let apps = AppCatalog.scan()
        #expect(apps.contains { $0.ref.bundleID == "com.apple.calculator" })
        #expect(Set(apps.map(\.id)).count == apps.count)
        #expect(!apps.contains { $0.name.hasSuffix(".app") })
    }
}
