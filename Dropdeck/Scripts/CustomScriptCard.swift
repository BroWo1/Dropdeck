import SwiftUI

extension DeckStore {
    func openScriptSettings(_ id: UUID) {
        editScript(id)
        PanelState.shared.close()
        AppActions.openSettings()
    }
}

struct CustomScriptCard: View {
    @Environment(DeckStore.self) private var store
    let id: UUID

    var body: some View {
        if let script = store.script(id) {
            let status = store.runner.status[id]
            Button {
                if script.isConfigured {
                    store.runner.run(script)
                } else {
                    store.openScriptSettings(id)
                }
            } label: {
                CardContainer(title: script.title, symbol: script.displaySymbol) {
                    if !script.isConfigured {
                        Label("Set Up Script…", systemImage: "plus.circle")
                            .foregroundStyle(.tint)
                    } else if status == .running {
                        Label("Running…", systemImage: "hourglass")
                    } else if let status {
                        Label(status.isError ? "Run Failed" : status.cardPreview,
                              systemImage: status.isError ? "exclamationmark.triangle" : "checkmark.circle")
                            .foregroundStyle(status.isError ? Color.orange : Color.secondary)
                            .lineLimit(2)
                    } else {
                        Label("Run", systemImage: "play.fill")
                            .foregroundStyle(.tint)
                    }
                }
                .lineLimit(2)
                .contentShape(.rect(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(script.isConfigured && store.runner.isRunning(id))
            .help(status?.cardPreview ?? (script.isConfigured ? "Run \(script.title). Right-click to edit." : "Set up in Settings"))
            .contextMenu {
                Button("Edit Script…") { store.openScriptSettings(id) }
            }
        }
    }
}
