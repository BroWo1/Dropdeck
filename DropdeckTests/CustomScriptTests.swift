import Foundation
import Testing
@testable import Dropdeck

@MainActor
struct CustomScriptTests {
    private let suite = "CustomScriptTests.\(UUID().uuidString)"

    @Test func newCardsAreIndependentAndOpenTheCorrectEditor() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        let first = store.addScript()
        let second = store.addScript()
        #expect(first != second)
        #expect(Array(store.order.prefix(2)) == [.script(second), .script(first)])
        #expect(CardID.script(first).size == .half)
        #expect(store.script(first)?.isConfigured == false)
        store.editScript(first)
        #expect(store.settingsTab == .scripts)
        #expect(store.selectedScriptID == first)
        var script = try #require(store.script(first))
        script.name = "  My action  "
        script.source = ScriptPreset.downloads.source
        store.updateScript(script)
        #expect(store.runner.status.isEmpty)
        store.move(.script(first), to: 3)
        store.hide(.script(second))

        let reloaded = DeckStore(defaults: defaults)
        #expect(reloaded.order == store.order)
        #expect(reloaded.title(for: .script(first)) == "My action")
        #expect(reloaded.script(first) == script)
        #expect(reloaded.hidden == [.script(second)])
        #expect(reloaded.script(second)?.isConfigured == false)
        reloaded.show(.script(second))
        #expect(reloaded.order.last == .script(second))
    }

    @Test func resetKeepsScriptsAndDeletionRemovesOnlyTheTarget() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        let first = store.addScript()
        let second = store.addScript()
        store.editScript(first)
        store.reset(bundles: BundleStore(defaults: defaults))
        let blank = try #require(store.scripts.first { $0.id != first && $0.id != second })
        let starter = CardID.starterOrder(scriptID: blank.id)
        #expect(store.order == starter)
        #expect(store.hidden.filter { $0.category == .scripts } == [.script(first), .script(second)])
        store.deleteScript(first)
        #expect(store.selectedScriptID == second)
        store.show(.script(first))
        let reloaded = DeckStore(defaults: defaults)
        #expect(reloaded.hidden.filter { $0.category == .scripts } == [.script(second)])
        #expect(reloaded.order == starter)
        #expect(reloaded.script(first) == nil)
        reloaded.show(.script(second))
        reloaded.deleteScript(second)
        #expect(DeckStore(defaults: defaults).order == starter)
    }

    @Test func presetsCompileWithoutExecuting() throws {
        for preset in ScriptPreset.allCases {
            // Headless test hosts may not automatically load Standard Additions.
            let source = """
            using terms from application "/System/Library/ScriptingAdditions/StandardAdditions.osax"
                \(preset.source)
            end using terms from
            """
            let script = try #require(NSAppleScript(source: source))
            var error: NSDictionary?
            let compiled = script.compileAndReturnError(&error)
            #expect(compiled, "\(preset.rawValue) failed to compile. \(String(describing: error))")
        }
    }

    @Test func runnerReturnsOutputAndReportsErrors() async {
        let success = await ScriptRunner.execute("return 6 * 7")
        #expect(success == .finished("42"))
        let failure = await ScriptRunner.execute("return (")
        #expect(failure.isError)
        #expect(!failure.message.isEmpty)
    }

    @Test func runnerStopsLongRunningScripts() async {
        let result = await ScriptRunner.execute("delay 10", timeout: 0.3)
        #expect(result == .failed("Script stopped or timed out."))
    }
}
