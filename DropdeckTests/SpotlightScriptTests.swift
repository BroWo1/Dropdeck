import Foundation
import Testing
@testable import Dropdeck

@MainActor
struct SpotlightScriptTests {
    private let suite = "SpotlightScriptTests.\(UUID().uuidString)"

    @Test func legacyScriptsStayPrivate() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        let legacy = [["id": id.uuidString, "name": "Existing", "source": "return 42"]]
        defaults.set(try JSONEncoder().encode(legacy), forKey: "deck.scripts")
        let store = DeckStore(defaults: defaults)
        let script = try #require(store.script(id))
        #expect(script.source == "return 42")
        #expect(script.displaySymbol == "applescript")
        #expect(script.alias.isEmpty)
        #expect(!script.isSpotlightEnabled)
        #expect(store.spotlightScripts.isEmpty)
    }

    @Test func aliasesAreNormalizedAndUnique() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        let first = CustomScript(id: store.addScript(), name: "Music", source: "return 1",
                                 alias: " MuSiC ", isSpotlightEnabled: true)
        #expect(store.updateScript(first))
        #expect(store.script(first.id)?.alias == "music")
        var second = CustomScript(id: store.addScript(), source: "return 2", isSpotlightEnabled: true)
        for alias in ["", "  ", "MUSIC", "dd music", "two words", "a/b"] {
            second.alias = alias
            #expect(!store.updateScript(second))
        }
        #expect(store.script(second.id)?.source == "")
        second.alias = "mix-2"
        second.source = " "
        #expect(!store.updateScript(second))
        second.source = "return 2"
        #expect(store.updateScript(second))
        store.hide(.script(first.id))
        let reloaded = DeckStore(defaults: defaults)
        #expect(reloaded.spotlightScripts.map(\.alias) == ["music", "mix-2"])
        #expect(reloaded.hidden.contains(.script(first.id)))
    }

    @Test func exactAliasWinsOverPrefixesAndTitles() {
        let scripts = [
            ScriptEntity(id: UUID(), alias: "mute-all", name: "Mute everything"),
            ScriptEntity(id: UUID(), alias: "mute", name: "Toggle sound")
        ]
        #expect(ScriptEntityQuery.matches(" MUTE ", in: scripts).map(\.alias) == ["mute"])
        #expect(ScriptEntityQuery.matches("mu", in: scripts).count == 2)
        #expect(ScriptEntityQuery.matches("sound", in: scripts).map(\.alias) == ["mute"])
        #expect(ScriptEntityQuery.matches("unknown", in: scripts).isEmpty)
    }

    @Test func executionRechecksSavedPermissionAndIdentity() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        var script = CustomScript(id: store.addScript(), source: "return 6 * 7", alias: "answer",
                                  isSpotlightEnabled: true)
        #expect(store.updateScript(script))
        let selection = try #require(store.spotlightScripts.first)
        store.hide(.script(script.id))
        let result = try await store.runFromSpotlight(id: selection.id)
        #expect(result == "42")
        #expect(store.runner.status[script.id] == .finished("42"))

        script.isSpotlightEnabled = false
        #expect(store.updateScript(script))
        #expect(store.spotlightScripts.isEmpty)
        await #expect(throws: SpotlightScriptError.unavailable) {
            try await store.runFromSpotlight(id: selection.id)
        }
        store.deleteScript(script.id)
        let replacement = CustomScript(id: store.addScript(), source: "return 1", alias: "answer",
                                       isSpotlightEnabled: true)
        #expect(store.updateScript(replacement))
        await #expect(throws: SpotlightScriptError.unavailable) {
            try await store.runFromSpotlight(id: selection.id)
        }
        #expect(store.runner.status[replacement.id] == nil)
    }

    @Test func shortcutsReceiveOnlyTheCompleteReturnValue() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        var script = CustomScript(id: store.addScript(), alias: "text", isSpotlightEnabled: true)
        let text = String(repeating: "語", count: 5000)
        script.source = "log \"diagnostic\"\nreturn \"  \(text)  \" & linefeed"
        #expect(store.updateScript(script))
        let output = try await store.runFromSpotlight(id: script.id)
        #expect(output == "  \(text)  \n")

        script.source = "return \"\""
        #expect(store.updateScript(script))
        let empty = try await store.runFromSpotlight(id: script.id)
        #expect(empty.isEmpty)
        #expect(store.runner.status[script.id]?.message == "Done")
    }

    @Test func draftRunsShareExclusionButKeepSavedResultsIntact() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        let saved = CustomScript(id: store.addScript(), source: "return 1", alias: "one", isSpotlightEnabled: true)
        #expect(store.updateScript(saved))
        _ = try await store.runFromSpotlight(id: saved.id)
        var draft = saved
        draft.source = "return 2"
        let task = try #require(store.runner.run(draft, asDraft: true))
        #expect(store.runner.draftStatus(for: draft) == .running)
        #expect(store.runner.status[saved.id] == .finished("1"))
        await #expect(throws: SpotlightScriptError.alreadyRunning) {
            try await store.runFromSpotlight(id: saved.id)
        }
        var edited = draft
        edited.source = "return 3"
        _ = await task.value
        #expect(!store.runner.isRunning(saved.id))
        #expect(store.runner.draftStatus(for: draft) == .finished("2"))
        #expect(store.runner.draftStatus(for: edited) == nil)
        #expect(store.runner.status[saved.id] == .finished("1"))
        #expect(store.updateScript(edited))
        #expect(store.runner.draftStatus(for: draft) == nil)
        #expect(store.runner.status[saved.id] == nil)
    }

    @Test func sharesRunningStateAndReportsFailures() async throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        let script = CustomScript(id: store.addScript(), source: "return (", alias: "bad",
                                  isSpotlightEnabled: true)
        #expect(store.updateScript(script))
        let task = try #require(store.runner.run(script))
        await #expect(throws: SpotlightScriptError.alreadyRunning) {
            try await store.runFromSpotlight(id: script.id)
        }
        _ = await task.value
        await #expect(throws: SpotlightScriptError.failed) {
            try await store.runFromSpotlight(id: script.id)
        }
        #expect(store.runner.status[script.id]?.isError == true)
    }
}
