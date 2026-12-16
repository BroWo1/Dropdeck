import Foundation

nonisolated struct CustomScript: Identifiable, Codable, Equatable, Sendable {
    static let defaultSymbol = "applescript"

    let id: UUID
    var name = ""
    var source = ""
    var alias = ""
    var isSpotlightEnabled = false
    var symbol = Self.defaultSymbol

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
        symbol = (try? values.decode(String.self, forKey: .symbol)) ?? Self.defaultSymbol
    }
}

enum ScriptPreset: String, CaseIterable, Identifiable {
    case downloads = "Open Downloads"
    case dock = "Show or Hide Dock"
    case date = "Copy Date"
    case screenshot = "Open Screenshot Tools"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .downloads: "arrow.down.circle"
        case .dock: "dock.rectangle"
        case .date: "calendar"
        case .screenshot: "camera.viewfinder"
        }
    }

    var suggestedAlias: String {
        switch self {
        case .downloads: "downloads"
        case .dock: "dock"
        case .date: "date"
        case .screenshot: "screenshot"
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
        case .dock:
            """
            tell application "System Events"
                set wasAutoHiding to autohide of dock preferences
                set autohide of dock preferences to not wasAutoHiding
            end tell
            if wasAutoHiding then return "Dock always visible"
            return "Dock auto-hide on"
            """
        case .date:
            """
            set today to date string of (current date)
            set the clipboard to today
            return today
            """
        case .screenshot:
            """
            do shell script "/usr/bin/open -b com.apple.screenshot.launcher"
            """
        }
    }
}
