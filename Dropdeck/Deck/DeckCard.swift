import SwiftUI

nonisolated enum CardSize: String {
    case full, half
}

/// A group of related cards. Hidden cards are listed by category, with cards
/// that have none listed last under "Other".
enum CardCategory: String, CaseIterable {
    case performance, files, productivity, scripts

    var title: String {
        switch self {
        case .performance: "Performance"
        case .files: "Files & Drives"
        case .productivity: "Productivity"
        case .scripts: "Custom Scripts"
        }
    }
}

/// Cards of one category (or of none), in the order they were given.
struct CardGroup: Identifiable, Equatable {
    var category: CardCategory?
    var cards: [CardID]

    var id: String { category?.rawValue ?? "other" }
    var title: String { category?.title ?? "Other" }

    /// Groups `cards` by category in `CardCategory` order, then the
    /// uncategorized ones. Empty groups are left out.
    static func grouping(_ cards: [CardID]) -> [CardGroup] {
        let categorized = CardCategory.allCases.map { category in
            CardGroup(category: category, cards: cards.filter { $0.category == category })
        }
        let other = CardGroup(category: nil, cards: cards.filter { $0.category == nil })
        return (categorized + [other]).filter { !$0.cards.isEmpty }
    }
}

/// A card that can appear in the deck. Each card is a view with static
/// metadata. `CardID` is the registry that maps an ID to its card type.
protocol DeckCard: View {
    static var title: String { get }
    static var symbol: String { get }
    static var size: CardSize { get }
    /// Nil for cards that don't belong to a group. Declare it with the
    /// optional type (`static let category: CardCategory? = …`), or the
    /// default below is used instead.
    static var category: CardCategory? { get }
    init()
}

extension DeckCard {
    static var category: CardCategory? { nil }
}

/// Every card the deck knows about. Raw values are persisted, so don't rename them.
enum CardID: Hashable, Identifiable {
    /// Keeps the old "performance" raw value so saved orders carry over.
    case topProcesses
    case activity
    case memoryStatus
    case thermalStatus
    case batteryStatus
    case storageStatus
    case nextEvent
    case keepAwake
    case quickReminder
    case appBundles
    case network
    case drives
    case fileTray
    case script(UUID)

    /// Built-ins not in the user's layout appear under Available Cards.
    static let allCases: [CardID] = [
        .topProcesses, .activity, .memoryStatus, .thermalStatus, .batteryStatus, .storageStatus,
        .nextEvent, .keepAwake, .quickReminder, .appBundles, .network, .drives, .fileTray,
    ]

    static func starterOrder(scriptID: UUID) -> [CardID] {
        [.activity, .network, .script(scriptID), .fileTray, .appBundles]
    }

    /// Earlier versions didn't save an order until the user's first edit.
    static let legacyOrder: [CardID] = [
        .topProcesses, .activity,
        .memoryStatus, .thermalStatus, .batteryStatus, .storageStatus,
        .network, .drives,
        .nextEvent, .keepAwake, .quickReminder, .appBundles,
    ]

    var id: String { rawValue }
    var rawValue: String { definition.key }

    private var definition: (key: String, type: (any DeckCard.Type)?) {
        switch self {
        case .topProcesses: ("performance", TopProcessesCard.self)
        case .activity: ("activity", ActivityCard.self)
        case .memoryStatus: ("memoryStatus", MemoryStatusCard.self)
        case .thermalStatus: ("thermalStatus", ThermalStatusCard.self)
        case .batteryStatus: ("batteryStatus", BatteryStatusCard.self)
        case .storageStatus: ("storageStatus", StorageStatusCard.self)
        case .nextEvent: ("nextEvent", NextEventCard.self)
        case .keepAwake: ("keepAwake", KeepAwakeCard.self)
        case .quickReminder: ("quickReminder", QuickReminderCard.self)
        case .appBundles: ("appBundles", AppBundlesCard.self)
        case .network: ("network", NetworkCard.self)
        case .drives: ("drives", DrivesCard.self)
        case .fileTray: ("fileTray", FileTrayCard.self)
        case .script(let id): ("script.\(id.uuidString)", nil)
        }
    }

    var title: String { definition.type?.title ?? "Custom Script" }
    var symbol: String { definition.type?.symbol ?? CustomScript.defaultSymbol }
    var size: CardSize { definition.type?.size ?? .half }
    var category: CardCategory? {
        switch self {
        case .script: .scripts
        case .fileTray, .drives: .files
        case .nextEvent, .keepAwake, .appBundles: .productivity
        default: definition.type?.category
        }
    }

    @ViewBuilder var content: some View {
        if case .script(let id) = self {
            CustomScriptCard(id: id)
        } else if let type = definition.type {
            AnyView(type.init())
        }
    }
}

/// The quiet fill and header shared by every card. Cards are content, not glass.
struct CardContainer<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary, in: .rect(cornerRadius: 12))
    }
}
