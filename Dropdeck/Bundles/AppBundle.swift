import Foundation

/// An app in a bundle. The bundle ID finds the app again after it moves or
/// updates; the saved path is the fallback, and names the app when it's missing.
nonisolated struct AppRef: Codable, Hashable, Sendable, Identifiable {
    var bundleID: String
    var path: String

    var id: String { bundleID }

    /// The name from the saved path, for apps that can't be found.
    var fallbackName: String {
        let file = (path as NSString).lastPathComponent
        return file.hasSuffix(".app") ? String(file.dropLast(4)) : file
    }
}

/// A user-made group of apps, shown as a folder tile.
nonisolated struct AppBundle: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var apps: [AppRef] {
        didSet { apps = Self.unique(apps) }
    }

    init(id: UUID = UUID(), name: String, apps: [AppRef]) {
        self.id = id
        self.name = name
        self.apps = Self.unique(apps)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        apps = Self.unique(try container.decodeIfPresent([AppRef].self, forKey: .apps) ?? [])
    }

    /// The name to show: "Untitled" while the name is blank.
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    /// Keeps the first copy of each app, in order.
    static func unique(_ apps: [AppRef]) -> [AppRef] {
        var seen = Set<String>()
        return apps.filter { seen.insert($0.bundleID).inserted }
    }
}

/// An installed app, as the picker lists it.
nonisolated struct AppEntry: Identifiable, Hashable, Sendable {
    var ref: AppRef
    var name: String
    /// The app's declared `LSApplicationCategoryType`, such as
    /// "public.app-category.developer-tools".
    var category: String?

    var id: String { ref.bundleID }
}

nonisolated enum AppCategory {
    private static let prefix = "public.app-category."
    private static let special = [
        "graphics-design": "Graphics & Design",
        "healthcare-fitness": "Health & Fitness",
        "social-networking": "Social",
    ]

    /// A readable name for a category type: "Developer Tools" for
    /// "public.app-category.developer-tools". All game genres are "Games".
    static func displayName(_ type: String) -> String? {
        guard type.hasPrefix(prefix) else { return nil }
        let slug = type.dropFirst(prefix.count).lowercased()
        guard !slug.isEmpty else { return nil }
        if slug == "games" || slug.hasSuffix("-games") { return "Games" }
        if let name = special[slug] { return name }
        return slug.split(separator: "-")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    /// The name a new bundle gets when the user leaves it blank.
    static func defaultBundleName(firstAppCategory: String?) -> String {
        firstAppCategory.flatMap(displayName) ?? "New Bundle"
    }
}
