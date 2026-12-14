import Foundation

nonisolated struct CustomScript: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var name = ""
    var source = ""
    var alias = ""
    var isSpotlightEnabled = false

    var normalizedAlias: String {
        alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var aliasIssue: String? {
        if isSpotlightEnabled && !isConfigured { return "Add AppleScript before enabling Spotlight." }
        if normalizedAlias.isEmpty {
            return isSpotlightEnabled ? "Enter an alias after dd." : nil
        }
        guard normalizedAlias.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            return "Use letters, numbers, hyphens or underscores. Leave out the dd prefix."
        }
        return nil
    }

    var title: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Custom Script" : trimmed
    }

    var isConfigured: Bool {
        !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

extension CustomScript {
    // Scripts saved before Spotlight support remain private until explicitly enabled.
    nonisolated init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        source = try values.decode(String.self, forKey: .source)
        alias = try values.decodeIfPresent(String.self, forKey: .alias) ?? ""
        isSpotlightEnabled = try values.decodeIfPresent(Bool.self, forKey: .isSpotlightEnabled) ?? false
    }
}

enum ScriptPreset: String, CaseIterable, Identifiable {
    case downloads = "Open Downloads"
    case mute = "Toggle Mute"
    case date = "Copy Date"
    case music = "Play or Pause Music"

    var id: String { rawValue }

    var suggestedAlias: String {
        switch self {
        case .downloads: "downloads"
        case .mute: "mute"
        case .date: "date"
        case .music: "music"
        }
    }

    var source: String {
        switch self {
        case .downloads:
            """
            set downloadsFolder to path to downloads folder
            tell application "Finder"
                open downloadsFolder
                activate
            end tell
            """
        case .mute:
            """
            set wasMuted to output muted of (get volume settings)
            set volume output muted (not wasMuted)
            """
        case .date:
            """
            set today to date string of (current date)
            set the clipboard to today
            return today
            """
        case .music:
            """
            tell application "Music" to playpause
            """
        }
    }
}
