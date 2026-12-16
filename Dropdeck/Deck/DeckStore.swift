import SwiftUI
import Observation

/// The user's deck: which cards are shown, in what order, and whether the
/// panel is in edit mode. Shared by the panel and the Settings window.
@Observable
final class DeckStore {
    static let shared: DeckStore = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--test-customization") {
            return DeckStore(defaults: UserDefaults(suiteName: "Dropdeck.UITests.\(UUID())")!)
        }
        #endif
        return DeckStore()
    }()

    /// Shown cards, in display order.
    private(set) var order: [CardID]
    var isEditing = false {
        didSet {
            if !isEditing { undoOrders.removeAll() }
            if isEditing && showsCustomizeHint {
                showsCustomizeHint = false
                defaults.removeObject(forKey: Self.hintKey)
            }
        }
    }
    private(set) var showsCustomizeHint: Bool

    let runner = ScriptRunner()
    private(set) var scripts: [CustomScript]
    var settingsTab: SettingsTab = .general
    var selectedScriptID: UUID?

    private var cards: [CardID] {
        CardID.allCases + scripts.map { .script($0.id) }
    }

    /// Hidden cards, in registry order.
    var hidden: [CardID] {
        cards.filter { !order.contains($0) }
    }

    /// Quick Reminder is still a placeholder. Keep it out of the picker.
    var availableCards: [CardID] {
        hidden.filter { $0 != .quickReminder }
    }

    func availableGroups(matching query: String = "") -> [CardGroup] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return CardGroup.grouping(availableCards).compactMap { group in
            var group = group
            if !term.isEmpty && !group.title.localizedCaseInsensitiveContains(term) {
                group.cards = group.cards.filter { title(for: $0).localizedCaseInsensitiveContains(term) }
            }
            // Keep the five compact status cards together above Top Processes.
            if let index = group.cards.firstIndex(of: .topProcesses) {
                group.cards.remove(at: index)
                group.cards.append(.topProcesses)
            }
            return group.cards.isEmpty ? nil : group
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    private static let orderKey = "deck.order"
    private static let hiddenKey = "deck.hidden"
    private static let scriptsKey = "deck.scripts"
    // Keep the old Toggle Mute example separate when restoring the new layout.
    private static let starterScriptKey = "deck.starterCustomScriptID"
    private static let hintKey = "deck.showCustomizeHint"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showsCustomizeHint = defaults.bool(forKey: Self.hintKey)
        let data = defaults.data(forKey: Self.scriptsKey) ?? Data()
        let saved = (try? JSONDecoder().decode([CustomScript].self, from: data)) ?? []
        var seen = Set<UUID>()
        scripts = saved.filter { seen.insert($0.id).inserted }
        order = []
        order = loadOrder()
    }

    /// Only called on first launch. Older installs can predate the launch flag.
    func installStarterDeck(bundles: BundleStore) {
        guard defaults.object(forKey: Self.orderKey) == nil,
              defaults.object(forKey: Self.hiddenKey) == nil,
              defaults.object(forKey: Self.scriptsKey) == nil,
              defaults.object(forKey: BundleStore.defaultsKey) == nil else { return }
        reset(bundles: bundles)
        showsCustomizeHint = true
        defaults.set(true, forKey: Self.hintKey)
    }

    // MARK: Custom scripts

    @discardableResult
    func addScript() -> UUID {
        rememberOrder()
        let id = UUID()
        scripts.append(CustomScript(id: id))
        order.insert(.script(id), at: 0)
        saveScripts()
        save()
        return id
    }

    func script(_ id: UUID) -> CustomScript? {
        scripts.first { $0.id == id }
    }

    func title(for card: CardID) -> String {
        if case .script(let id) = card, let script = script(id) { return script.title }
        return card.title
    }

    func symbol(for card: CardID) -> String {
        if case .script(let id) = card, let script = script(id) { return script.displaySymbol }
        return card.symbol
    }

    func editScript(_ id: UUID) {
        guard script(id) != nil else { return }
        selectedScriptID = id
        settingsTab = .scripts
    }

    func aliasIssue(for script: CustomScript) -> String? {
        if let issue = script.aliasIssue { return issue }
        let alias = script.normalizedAlias
        if !alias.isEmpty, let other = scripts.first(where: { $0.id != script.id && $0.normalizedAlias == alias }) {
            return "“\(alias)” is already used by \(other.title)."
        }
        return nil
    }

    @discardableResult
    func updateScript(_ script: CustomScript) -> Bool {
        guard aliasIssue(for: script) == nil,
              let index = scripts.firstIndex(where: { $0.id == script.id }) else { return false }
        runner.clear(script.id)
        var updated = script
        updated.alias = script.normalizedAlias
        scripts[index] = updated
        saveScripts()
        return true
    }

    func deleteScript(_ id: UUID) {
        undoOrders.removeAll()
        runner.clear(id)
        scripts.removeAll { $0.id == id }
        order.removeAll { $0 == .script(id) }
        if selectedScriptID == id { selectedScriptID = scripts.first?.id }
        saveScripts()
        save()
    }

    private func saveScripts() {
        if let data = try? JSONEncoder().encode(scripts) {
            defaults.set(data, forKey: Self.scriptsKey)
        }
    }

    // MARK: Editing

    private var undoOrders: [[CardID]] = []
    var canUndo: Bool { !undoOrders.isEmpty }

    private func rememberOrder() {
        if isEditing { undoOrders.append(order) }
    }

    func undoLayoutChange() {
        guard let previous = undoOrders.popLast() else { return }
        order = previous
        save()
    }

    /// Moves `id` so it ends up at `index` among the other shown cards.
    func move(_ id: CardID, to index: Int) {
        guard let current = order.firstIndex(of: id) else { return }
        var newOrder = order
        newOrder.remove(at: current)
        newOrder.insert(id, at: min(max(index, 0), newOrder.count))
        guard newOrder != order else { return }
        rememberOrder()
        order = newOrder
        save()
    }

    /// Moves `id` one position earlier (negative) or later (positive).
    func nudge(_ id: CardID, by delta: Int) {
        guard let current = order.firstIndex(of: id) else { return }
        move(id, to: current + delta)
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        rememberOrder()
        order.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func hide(_ id: CardID) {
        guard order.contains(id) else { return }
        rememberOrder()
        order.removeAll { $0 == id }
        save()
    }

    func show(_ id: CardID, at index: Int? = nil) {
        guard cards.contains(id), !order.contains(id) else { return }
        rememberOrder()
        order.insert(id, at: min(max(index ?? order.count, 0), order.count))
        save()
    }

    func reset(bundles: BundleStore) {
        undoOrders.removeAll()
        order = CardID.starterOrder(scriptID: starterScriptID())
        save()
        bundles.installStarterBundles()
    }

    /// Restore the card's position without overwriting edits to its script.
    private func starterScriptID() -> UUID {
        if let raw = defaults.string(forKey: Self.starterScriptKey),
           let id = UUID(uuidString: raw), script(id) != nil { return id }

        let id = UUID()
        scripts.append(CustomScript(id: id))
        saveScripts()
        defaults.set(id.uuidString, forKey: Self.starterScriptKey)
        return id
    }

    // MARK: Persistence

    private func save() {
        defaults.set(order.map(\.rawValue), forKey: Self.orderKey)
        defaults.set(hidden.map(\.rawValue), forKey: Self.hiddenKey)
    }

    private func loadOrder() -> [CardID] {
        let cards = self.cards
        let registry = Dictionary(uniqueKeysWithValues: cards.map { ($0.rawValue, $0) })
        let hidden = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])
        let stored = defaults.stringArray(forKey: Self.orderKey)
            ?? CardID.legacyOrder.map(\.rawValue).filter { !hidden.contains($0) }
        var order: [CardID] = []
        for raw in stored {
            if let id = registry[raw], !order.contains(id) { order.append(id) }
        }
        // Keep the layout earlier versions displayed for partially migrated orders.
        // Future cards stay in Available Cards until the user adds them.
        order += cards.filter {
            CardID.legacyOrder.contains($0) && !order.contains($0) && !hidden.contains($0.rawValue)
        }
        return order
    }
}
