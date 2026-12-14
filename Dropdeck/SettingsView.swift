import SwiftUI

enum SettingsTab: Hashable {
    case general, cards, bundles, scripts
}

struct SettingsView: View {
    @Bindable private var store = DeckStore.shared

    var body: some View {
        TabView(selection: $store.settingsTab) {
            GeneralSettingsView()
                .tag(SettingsTab.general)
                .tabItem { Label("General", systemImage: "gearshape") }
            CardsSettingsView()
                .tag(SettingsTab.cards)
                .tabItem { Label("Cards", systemImage: "rectangle.stack") }
            BundlesSettingsView()
                .tag(SettingsTab.bundles)
                .tabItem { Label("Bundles", systemImage: "square.grid.2x2") }
            ScriptsSettingsView()
                .tag(SettingsTab.scripts)
                .tabItem { Label("Scripts", systemImage: "applescript") }
        }
        .environment(store)
    }
}

private struct GeneralSettingsView: View {
    @AppStorage(DockPolicy.defaultsKey) private var showInDock = DockPolicy.defaultValue

    var body: some View {
        Form {
            Toggle("Show in Dock", isOn: $showInDock)
                .onChange(of: showInDock) { DockPolicy.apply() }
            LabeledContent("Open Dropdeck") {
                Text(KeyCombo.openPanel.displayString)
                    .monospaced()
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 180)
    }
}

/// The same order as the panel's edit mode, as a native list. Useful with
/// the keyboard and VoiceOver, and while the panel is closed.
private struct CardsSettingsView: View {
    @Environment(DeckStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List {
                Section("Shown") {
                    ForEach(store.order) { id in
                        CardRow(id: id, isShown: true)
                    }
                    .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                }
                let availableGroups = CardGroup.grouping(store.availableCards)
                ForEach(availableGroups) { group in
                    Section(availableGroups.count > 1 || group.category != nil ? "Available Cards · \(group.title)" : "Available Cards") {
                        ForEach(group.cards) { id in
                            CardRow(id: id, isShown: false)
                        }
                    }
                }
            }
            HStack {
                Button("Add Custom Script", systemImage: "plus") {
                    store.editScript(store.addScript())
                }
                Spacer()
                Button("Restore Defaults") { store.reset(bundles: .shared) }
            }
            .padding(12)
        }
        .frame(width: 460, height: 380)
    }
}

private struct CardRow: View {
    @Environment(DeckStore.self) private var store
    let id: CardID
    let isShown: Bool

    var body: some View {
        HStack {
            Label(store.title(for: id), systemImage: id.symbol)
            Spacer()
            if case .script(let scriptID) = id {
                Button("Edit…") { store.editScript(scriptID) }
                    .buttonStyle(.borderless)
            }
            Text(id.size == .full ? "Full width" : "Half width")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                isShown ? store.hide(id) : store.show(id)
            } label: {
                Image(systemName: isShown ? "minus.circle" : "plus.circle")
            }
            .buttonStyle(.borderless)
            .help(isShown ? "Hide \(store.title(for: id))" : "Show \(store.title(for: id))")
            .accessibilityLabel(isShown ? "Hide \(store.title(for: id))" : "Show \(store.title(for: id))")
        }
    }
}
