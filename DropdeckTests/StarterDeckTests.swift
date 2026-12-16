import Foundation
import Testing
@testable import Dropdeck

@MainActor
struct StarterDeckTests {
    private let suite = "StarterDeckTests.\(UUID().uuidString)"

    @Test func firstLaunchCreatesABlankScriptAndFourRows() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let deck = DeckStore(defaults: defaults)
        let bundles = BundleStore(defaults: defaults)
        #expect(AppDelegate.recordFirstLaunch(defaults: defaults))
        deck.installStarterDeck(bundles: bundles)

        let starter = try #require(deck.scripts.first)
        #expect(deck.scripts.count == 1)
        #expect(starter == CustomScript(id: starter.id))
        #expect(starter.title == "Custom Script")
        #expect(!starter.isConfigured)
        #expect(deck.spotlightScripts.isEmpty)
        #expect(deck.runner.status.isEmpty)
        #expect(deck.order == [.activity, .network, .script(starter.id), .fileTray, .appBundles])
        #expect(deck.order.map(\.size) == [.full, .half, .half, .full, .full])
        #expect(deck.availableCards == [.topProcesses, .memoryStatus, .thermalStatus, .batteryStatus,
                                        .storageStatus, .nextEvent, .keepAwake, .drives])
        #expect(deck.showsCustomizeHint)
        #expect(!AppDelegate.recordFirstLaunch(defaults: defaults))
        let reopened = DeckStore(defaults: defaults)
        #expect(reopened.order == deck.order)
        #expect(reopened.scripts == [starter])
        #expect(reopened.showsCustomizeHint)
        reopened.isEditing = true
        reopened.isEditing = false
        #expect(!reopened.showsCustomizeHint)
        #expect(!DeckStore(defaults: defaults).showsCustomizeHint)
    }

    @Test func restoringOldMuteLayoutKeepsTheScriptAndAddsOneBlankCard() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let deck = DeckStore(defaults: defaults)
        let bundles = BundleStore(defaults: defaults)
        let legacySource = """
        set wasMuted to output muted of (get volume settings)
        set volume output muted (not wasMuted)
        """
        let mute = CustomScript(id: deck.addScript(), name: "Toggle Mute", source: legacySource, alias: "mute")
        #expect(deck.updateScript(mute))
        defaults.set(mute.id.uuidString, forKey: "deck.starterScriptID")
        let reopened = DeckStore(defaults: defaults)
        #expect(reopened.order.contains(.script(mute.id)))
        reopened.reset(bundles: bundles)
        reopened.reset(bundles: bundles)
        #expect(reopened.scripts.count == 2)
        #expect(reopened.script(mute.id) == mute)
        #expect(reopened.availableCards.contains(.script(mute.id)))
        let blank = try #require(reopened.scripts.first { !$0.isConfigured })
        #expect(reopened.order == CardID.starterOrder(scriptID: blank.id))
    }

    @Test func restorePreservesEditsAndDoesNotReseedDeletedBundles() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let deck = DeckStore(defaults: defaults)
        let bundles = BundleStore(defaults: defaults)
        deck.installStarterDeck(bundles: bundles)
        let originalOrder = deck.order
        var script = try #require(deck.scripts.first)
        script.name = "My own action"
        script.source = "return 42"
        #expect(deck.updateScript(script))
        deck.hide(.script(script.id))
        deck.hide(.fileTray)
        deck.show(.keepAwake)
        deck.show(.nextEvent)
        for bundle in bundles.bundles { bundles.delete(bundle.id) }
        let reopened = DeckStore(defaults: defaults)
        let savedBundles = BundleStore(defaults: defaults)
        reopened.installStarterDeck(bundles: savedBundles)
        #expect(reopened.order == deck.order)
        reopened.reset(bundles: savedBundles)
        reopened.reset(bundles: savedBundles)
        #expect(reopened.order == originalOrder)
        #expect(reopened.scripts == [script])
        #expect(savedBundles.bundles.isEmpty)
    }

    @Test func olderInstallWithoutLaunchFlagKeepsUserContentAndAlias() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let deck = DeckStore(defaults: defaults)
        let bundles = BundleStore(defaults: defaults)
        let userBundle = bundles.create(name: "Work", apps: [])
        let script = CustomScript(id: deck.addScript(), name: "My Mute", source: "return 7",
                                  alias: "mute", isSpotlightEnabled: true)
        #expect(deck.updateScript(script))
        deck.hide(.activity)
        let saved = deck.order
        deck.installStarterDeck(bundles: bundles)
        #expect(deck.order == saved)
        #expect(deck.scripts == [script])
        #expect(!deck.showsCustomizeHint)
        deck.reset(bundles: bundles)
        #expect(bundles.bundles.map(\.id) == [userBundle])
        #expect(deck.script(script.id) == script)
        #expect(deck.spotlightScripts.map(\.id) == [script.id])
        #expect(deck.scripts.filter { $0.alias == "mute" }.count == 1)
        #expect(deck.scripts.count == 2)
    }

    @Test func starterBundlesKeepAppOrderAndSkipMissingAppsAndEmptyGroups() {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let bundles = BundleStore(defaults: defaults)
        bundles.installStarterBundles { $0 }
        #expect(bundles.bundles.map(\.name) == ["Essentials", "Creative"])
        #expect(bundles.bundles.map { $0.apps.map(\.bundleID) } == [
            ["com.apple.Safari", "com.apple.mail", "com.apple.Notes", "com.apple.iCal"],
            ["com.apple.Photos", "com.apple.Preview", "com.apple.QuickTimePlayerX"],
        ])
        let reloaded = BundleStore(defaults: defaults)
        reloaded.installStarterBundles { $0 }
        #expect(reloaded.bundles == bundles.bundles)

        defaults.removeObject(forKey: BundleStore.defaultsKey)
        let limited = BundleStore(defaults: defaults)
        limited.installStarterBundles { $0.bundleID == "com.apple.Notes" ? $0 : nil }
        #expect(limited.bundles.map(\.name) == ["Essentials"])
        #expect(limited.bundles.first?.apps.map(\.bundleID) == ["com.apple.Notes"])
    }
}
