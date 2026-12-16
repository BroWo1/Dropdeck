import Combine
import ServiceManagement
import Sparkle
import SwiftUI

enum SettingsTab: Hashable {
    case general, cards, bundles, scripts
}

struct SettingsView: View {
    let updater: SPUUpdater
    @Bindable private var store = DeckStore.shared

    var body: some View {
        TabView(selection: $store.settingsTab) {
            GeneralSettingsView(updater: updater)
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
    let updater: SPUUpdater
    private let login = LaunchAtLogin.shared
    @AppStorage(DockPolicy.defaultsKey) private var showInDock = DockPolicy.defaultValue

    var body: some View {
        Form {
            Toggle("Launch at Login", isOn: Binding(
                get: { login.status == .enabled },
                set: { login.setEnabled($0) }
            ))
            .disabled(login.status == .requiresApproval)
            if login.status == .requiresApproval {
                Button("Allow Dropdeck in Login Items…") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            } else if let error = login.errorMessage {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Show in Dock", isOn: $showInDock)
                .onChange(of: showInDock) { DockPolicy.apply() }
            LabeledContent("Open Dropdeck") {
                Text(KeyCombo.openPanel.displayString)
                    .monospaced()
            }
            UpdateSettings(updater: updater)
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 390)
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login.refresh()
        }
    }
}

private struct UpdateSettings: View {
    let updater: SPUUpdater
    @State private var canCheck = false
    @State private var automaticChecks = false
    @State private var automaticDownloads = false

    var body: some View {
        Section("Updates") {
            LabeledContent("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")") {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!canCheck)
            }
            Toggle("Automatically check for updates", isOn: Binding(
                get: { automaticChecks },
                set: { updater.automaticallyChecksForUpdates = $0 }
            ))
            Toggle("Automatically install updates", isOn: Binding(
                get: { automaticChecks && automaticDownloads },
                set: { updater.automaticallyDownloadsUpdates = $0 }
            ))
            .disabled(!automaticChecks)
        }
        // Sparkle also changes these preferences from its own update dialog.
        .onReceive(updater.publisher(for: \.canCheckForUpdates)) { canCheck = $0 }
        .onReceive(updater.publisher(for: \.automaticallyChecksForUpdates)) { automaticChecks = $0 }
        .onReceive(updater.publisher(for: \.automaticallyDownloadsUpdates)) { automaticDownloads = $0 }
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
                let availableGroups = store.availableGroups()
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
            Label(store.title(for: id), systemImage: store.symbol(for: id))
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
