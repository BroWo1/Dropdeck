import SwiftUI

/// The same deck stays mounted as the library unfolds on its leading edge.
struct DeckPanelView: View {
    let hotKey: KeyCombo
    let onClose: () -> Void

    static let width: CGFloat = 340
    static let maxHeight: CGFloat = 680

    @Environment(DeckStore.self) private var store
    @Environment(DeckEditor.self) private var editor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentHeight: CGFloat = 400
    @State private var footerHeight: CGFloat = 44

    private var panelHeight: CGFloat {
        if store.isEditing { return editor.height }
        return min(contentHeight + footerHeight, Self.maxHeight, editor.height)
    }

    private func sampling(_ card: CardID) -> Bool {
        PanelState.shared.isOpen && (store.order.contains(card)
            || (store.isEditing && editor.visiblePreviews.contains(card)))
    }

    var body: some View {
        let wide = store.isEditing && !editor.compact
        let browsing = store.isEditing && editor.compact && editor.showingLibrary
        let network = sampling(.network)
        let processes = sampling(.topProcesses)
        HStack(spacing: 0) {
            if wide || browsing {
                AvailableCardsView()
                    .frame(width: Self.width)
                    .padding(.bottom, browsing ? footerHeight : 0)
                    .overlay(alignment: .trailing) {
                        if wide { Rectangle().fill(.separator).frame(width: 1) }
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
            deck(browsing: browsing)
                .frame(width: Self.width)
                .offset(x: browsing ? -Self.width : 0)
        }
        .frame(width: wide ? Self.width * 2 : Self.width, height: panelHeight, alignment: .topLeading)
        .clipped()
        .coordinateSpace(name: DeckEditor.space)
        .overlay(alignment: .topLeading) {
            if let lift = editor.drag {
                Image(nsImage: lift.image)
                    .resizable()
                    .frame(width: lift.frame.width, height: lift.frame.height)
                    .clipShape(.rect(cornerRadius: 12))
                    .scaleEffect(lift.settling || reduceMotion ? 1 : 1.035)
                    .shadow(color: .black.opacity(lift.settling ? 0 : 0.24), radius: 10, y: 4)
                    .offset(x: lift.frame.minX, y: lift.frame.minY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .task(id: network) { if network { await NetworkMonitor.shared.run() } }
        .task(id: processes) { if processes { await ProcessMonitor.shared.run() } }
    }

    private func deck(browsing: Bool) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                DeckView()
                    .padding(12)
                    .id("deckTop")
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGRect.self) { geometry in
                var rect = geometry.frame(in: .named(DeckEditor.space))
                rect.size.height -= geometry.safeAreaInsets.bottom
                return rect
            } action: { editor.viewport = $0 }
            .overlay {
                if store.isEditing && store.order.isEmpty && editor.previewOrder == nil {
                    ContentUnavailableView("Your deck is empty", systemImage: "rectangle.stack",
                                           description: Text("Add a card from Available Cards."))
                }
            }
            .opacity(browsing ? 0 : 1)
            .allowsHitTesting(!browsing)
            .accessibilityHidden(browsing)
            .onChange(of: editor.reveal) { _, card in
                guard let card else { return }
                withAnimation(reduceMotion ? nil : DeckEditor.spring) { proxy.scrollTo(card) }
                editor.reveal = nil
            }
            .onChange(of: store.scripts.count) { oldCount, newCount in
                if newCount > oldCount { proxy.scrollTo("deckTop", anchor: .top) }
            }
        }
        .pinnedFooter {
            PanelFooter(hotKey: hotKey, onClose: onClose)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }

    }
}

private struct PanelFooter: View {
    let hotKey: KeyCombo
    let onClose: () -> Void

    @Environment(DeckStore.self) private var store
    @Environment(DeckEditor.self) private var editor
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
        if editing { PanelState.shared.isTrayPinned = false }
        withAnimation(reduceMotion ? nil : DeckEditor.spring) {
            store.isEditing = editing
            if !editing { editor.finish() }
        }
    }

    @ViewBuilder
    private var editingControls: some View {
        if editor.compact {
            Button(editor.showingLibrary ? "Deck" : "Available") {
                withAnimation(reduceMotion ? nil : DeckEditor.spring) { editor.showingLibrary.toggle() }
            }
            .controlSize(.small)
        }
        Button("Add Custom Script", systemImage: "plus") {
            withAnimation(reduceMotion ? nil : DeckEditor.spring) {
                editor.showingLibrary = false
                store.addScript()
            }
        }
        .controlSize(.small)
        .labelStyle(.titleAndIcon)
        .lineLimit(1)
        .minimumScaleFactor(0.75)

        Button("Undo") {
            withAnimation(reduceMotion ? nil : DeckEditor.spring) { store.undoLayoutChange() }
        }
        .buttonStyle(.borderless)
        .disabled(!store.canUndo)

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
