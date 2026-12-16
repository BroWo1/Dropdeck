import AppIntents
import Foundation

/// Spotlight owns the quick key ("dd"). Dropdeck resolves the following word.
/// Only display metadata crosses the App Intents boundary.
nonisolated struct ScriptEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dropdeck Script"
    static let defaultQuery = ScriptEntityQuery()

    let id: UUID
    let alias: String
    let name: String
    var symbol = CustomScript.defaultSymbol

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(alias)", subtitle: "\(name)", image: .init(systemName: symbol))
    }
}

nonisolated struct ScriptEntityQuery: EntityStringQuery {
    func suggestedEntities() async throws -> [ScriptEntity] {
        await DeckStore.shared.spotlightScripts
    }

    func entities(for identifiers: [UUID]) async throws -> [ScriptEntity] {
        let scripts = try await suggestedEntities()
        return identifiers.compactMap { id in scripts.first { $0.id == id } }
    }

    func entities(matching string: String) async throws -> [ScriptEntity] {
        Self.matches(string, in: try await suggestedEntities())
    }

    static func matches(_ string: String, in scripts: [ScriptEntity]) -> [ScriptEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if query.isEmpty { return scripts }
        // A complete alias takes priority over longer aliases or similar titles.
        if let exact = scripts.first(where: { $0.alias == query }) { return [exact] }
        return scripts.filter { $0.alias.hasPrefix(query) || $0.name.localizedCaseInsensitiveContains(query) }
    }
}

struct RunDropdeckScriptIntent: AppIntent {
    static let title: LocalizedStringResource = "Dropdeck Dispatch"
    static let description = IntentDescription("Run a saved script enabled in Dropdeck’s Scripts settings.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Script")
    var script: ScriptEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Dropdeck Dispatch \(\.$script)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let output = try await DeckStore.shared.runFromSpotlight(id: script.id)
        return .result(value: output)
    }
}

nonisolated enum SpotlightScriptError: LocalizedError, Equatable {
    case unavailable, alreadyRunning, failed

    var errorDescription: String? {
        switch self {
        case .unavailable: "This script is unavailable. Check its Spotlight setting in Dropdeck."
        case .alreadyRunning: "This script is already running."
        case .failed: "The script failed. Open Dropdeck’s Scripts settings for details."
        }
    }
}

extension DeckStore {
    var spotlightScripts: [ScriptEntity] {
        scripts.compactMap { script in
            guard script.isSpotlightEnabled, aliasIssue(for: script) == nil else { return nil }
            return ScriptEntity(id: script.id, alias: script.normalizedAlias, name: script.title,
                                symbol: script.displaySymbol)
        }
    }

    func runFromSpotlight(id: UUID) async throws -> String {
        // Shortcuts may retain a selection after a script was deleted or disabled.
        guard let script = script(id), script.isSpotlightEnabled, aliasIssue(for: script) == nil else {
            throw SpotlightScriptError.unavailable
        }
        guard let task = runner.run(script) else { throw SpotlightScriptError.alreadyRunning }
        guard case .finished(let output) = await task.value else { throw SpotlightScriptError.failed }
        return output
    }
}
