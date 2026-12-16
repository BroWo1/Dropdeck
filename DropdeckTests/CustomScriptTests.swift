import Foundation
import Testing
@testable import Dropdeck

@MainActor
struct CustomScriptTests {
    private let suite = "CustomScriptTests.\(UUID().uuidString)"

    @Test func symbolsStayWithTheirSavedScriptAcrossReloads() throws {
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = DeckStore(defaults: defaults)
        let id = store.addScript()
        let other = store.addScript()
        var draft = try #require(store.script(id))
        draft.symbol = "star.fill"
        draft.source = "return 1"
        draft.alias = "favorite"
        draft.isSpotlightEnabled = true
        #expect(store.symbol(for: .script(id)) == "applescript")
        #expect(store.updateScript(draft))
        store.hide(.script(id))

        let reloaded = DeckStore(defaults: defaults)
        #expect(reloaded.symbol(for: .script(id)) == "star.fill")
        #expect(reloaded.spotlightScripts.first?.symbol == "star.fill")
        #expect(reloaded.symbol(for: .script(other)) == "applescript")
        #expect(reloaded.symbol(for: .activity) == CardID.activity.symbol)
        draft.symbol = CustomScript.defaultSymbol
        #expect(reloaded.updateScript(draft))
        #expect(DeckStore(defaults: defaults).symbol(for: .script(id)) == "applescript")
    }

    @Test func symbolSearchSupportsExactNamesOutsideTheGridAndUnavailableIcons() {
        let selected = CustomScript.defaultSymbol
        #expect(ScriptSymbols.matches("speaker", selected: selected).contains("speaker.slash"))
        #expect(ScriptSymbols.matches("  Star Fill ", selected: selected).first == "star.fill")
        #expect(ScriptSymbols.matches("", selected: "star.fill").first == "star.fill")
        #expect(ScriptSymbols.matches("star.fill", selected: "star.fill") == ["star.fill"])
        for preset in ScriptPreset.allCases {
            #expect(ScriptSymbols.suggestions.contains(preset.symbol))
        }
        let missing = "dropdeck.nonexistent.symbol"
        #expect(ScriptSymbols.matches(missing, selected: selected).isEmpty)
        #expect(CustomScript(id: UUID(), symbol: missing).displaySymbol == selected)
    }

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
        #expect(reloaded.hidden == [.fileTray, .script(second)])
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

    @Test func verboseLogsDoNotBlockOutputOrHideTheFinalError() async {
        let logging = """
        repeat 100 times
            log "\(String(repeating: "語", count: 500))"
        end repeat
        """
        let success = await ScriptRunner.execute(logging + "\nreturn 42", timeout: 5)
        #expect(success == .finished("42"))
        let failure = await ScriptRunner.execute(logging + "\nerror \"Final error\"", timeout: 5)
        #expect(failure.isError)
        #expect(failure.message.contains("Final error"))
        #expect(failure.cardPreview.contains("Final error"))
        #expect(!failure.message.contains("�"))
    }

    @Test func outputLimitExcludesTheTerminatingNewlineAndRejectsPartialResults() async {
        let source = """
        set outputText to "a"
        repeat 23 times
            set outputText to outputText & outputText
        end repeat
        """
        let full = await ScriptRunner.execute(source + "\nreturn outputText")
        #expect(!full.isError)
        #expect(full.message.utf8.count == 8 * 1024 * 1024)
        #expect(full.cardPreview == String(repeating: "a", count: 512) + "…")
        let result = await ScriptRunner.execute(source + "\nreturn outputText & \"b\"")
        #expect(result.isError)
        #expect(result.message.contains("8 MiB"))
    }
}
