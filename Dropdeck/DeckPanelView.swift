import SwiftUI

/// The popover's root: a fixed-width scrolling column of cards with a pinned footer.
struct DeckPanelView: View {
    let hotKey: KeyCombo
    let onClose: () -> Void

    static let width: CGFloat = 340
    static let maxHeight: CGFloat = 680

    @Environment(DeckStore.self) private var store
    @State private var contentHeight: CGFloat = 400
    @State private var footerHeight: CGFloat = 44

    /// Grow with the content, up to the cap or the screen, whichever is smaller.
    private var panelHeight: CGFloat {
        let screenLimit = (NSScreen.main?.visibleFrame.height ?? 900) - 60
        return min(contentHeight + footerHeight, Self.maxHeight, screenLimit)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                DeckView()
                    .padding(12)
                    .id("deckTop")
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: store.scripts.count) { oldCount, newCount in
                if newCount > oldCount { proxy.scrollTo("deckTop", anchor: .top) }
            }
        }
        .pinnedFooter {
            PanelFooter(hotKey: hotKey, onClose: onClose)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .frame(width: Self.width, height: panelHeight)
    }
}

private struct PanelFooter: View {
    let hotKey: KeyCombo
    let onClose: () -> Void

    @Environment(DeckStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            if store.showsCustomizeHint {
                Text("Choose Customize to add cards or edit scripts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 8) {
                if store.isEditing {
                    editingControls
                } else {
                    normalControls
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func setEditing(_ editing: Bool) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { store.isEditing = editing }
    }

    @ViewBuilder
    private var editingControls: some View {
        Button("Add Custom Script", systemImage: "plus") {
            store.addScript()
        }
        .controlSize(.small)

        Spacer()

        settingsButton

        Button("Done") { setEditing(false) }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .keyboardShortcut(.defaultAction)
    }

    private var settingsButton: some View {
        Button("Settings", systemImage: "gearshape") {
            onClose()
            AppActions.openSettings()
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Open Settings")
    }

    @ViewBuilder
    private var normalControls: some View {
        HStack(spacing: 5) {
            Text(hotKey.displayString)
                .font(.caption.monospaced())
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(.quaternary, in: .rect(cornerRadius: 4))
            Text("to open")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)

        Spacer()

        settingsButton

        Button {
            setEditing(true)
        } label: {
            Label("Customize", systemImage: "slider.horizontal.3")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

extension View {
    /// Pins `footer` to the bottom edge. Content scrolls underneath it; on
    /// macOS 26+ the scroll edge effect softens what passes beneath.
    @ViewBuilder
    func pinnedFooter<Footer: View>(@ViewBuilder _ footer: () -> Footer) -> some View {
        if #available(macOS 26, *) {
            safeAreaBar(edge: .bottom, spacing: 0, content: footer)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) {
                footer().background(.bar)
            }
        }
    }
}
