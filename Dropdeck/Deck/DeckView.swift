import SwiftUI

/// Keep live content and layout identity intact when the controls appear.
struct DeckView: View {
    @Environment(DeckStore.self) private var store
    @Environment(DeckEditor.self) private var editor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let spacing: CGFloat = 10

    var body: some View {
        let cards = editor.previewOrder ?? store.order
        DeckLayout(sizes: cards.map(\.size), spacing: Self.spacing, stretchLoneHalves: true) {
            ForEach(cards) { id in
                Group {
                    if store.order.contains(id) {
                        CardPresentation(id: id, available: false)
                    } else {
                        // The real card stays mounted in the library until release.
                        Color.clear.frame(height: editor.drag?.origin.height)
                    }
                }
                .overlay {
                    if editor.drag?.card == id {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .allowsHitTesting(false)
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("deck")) } action: {
                    editor.frames[id] = $0
                }
                .onDisappear { editor.frames[id] = nil }
                .transition(reduceMotion ? .opacity : .scale(scale: 0.93).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .coordinateSpace(name: "deck")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(DeckEditor.space)) } action: {
            editor.deckFrame = $0
        }
        .background(ScrollReader(editor: editor))
    }

    private struct ScrollReader: NSViewRepresentable {
        let editor: DeckEditor

        func makeNSView(context: Context) -> NSView { NSView() }
        func updateNSView(_ view: NSView, context: Context) {
            DispatchQueue.main.async { editor.scrollView = view.enclosingScrollView }
        }
    }
}

struct AvailableCardsView: View {
    @Environment(DeckStore.self) private var store
    @Environment(DeckEditor.self) private var editor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var editor = editor
        let groups = store.availableGroups(matching: editor.query)
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 10) {
                HStack {
                    Text("Available Cards").font(.title3.bold())
                    Spacer()
                    Text("\(store.availableCards.count) available").font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search cards", text: $editor.query)
                        .textFieldStyle(.plain)
                        .accessibilityLabel("Search cards")
                    if !editor.query.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { editor.query = "" }
                            .buttonStyle(.plain).labelStyle(.iconOnly)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(.quaternary, in: Capsule())
            }
            .padding(14)
            GeometryReader { viewport in
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(groups) { group in
                                VStack(alignment: .leading, spacing: 10) {
                                    let open = editor.isExpanded(group.id)
                                    Button {
                                        withAnimation(reduceMotion ? nil : DeckEditor.spring) {
                                            editor.toggleSection(group.id)
                                        }
                                    } label: {
                                        HStack {
                                            Image(systemName: "chevron.right")
                                                .rotationEffect(.degrees(open ? 90 : 0))
                                            Text(group.title).fontWeight(.semibold)
                                            Spacer()
                                            Text(group.cards.count.formatted()).foregroundStyle(.secondary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(group.title)
                                    .accessibilityValue(open ? "Expanded" : "Collapsed")
                                    if open {
                                        DeckLayout(sizes: group.cards.map(\.size), spacing: DeckView.spacing, stretchLoneHalves: false) {
                                            ForEach(group.cards) { id in
                                                CardPresentation(id: id, available: true)
                                                    .onGeometryChange(for: Bool.self) { geometry in
                                                        geometry.frame(in: .named("library"))
                                                            .intersects(CGRect(origin: .zero, size: viewport.size))
                                                    } action: { visible in
                                                        if visible { editor.visiblePreviews.insert(id) }
                                                        else { editor.visiblePreviews.remove(id) }
                                                    }
                                                    .onDisappear { editor.visiblePreviews.remove(id) }
                                            }
                                        }
                                        .transition(.opacity)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 12)
                        .id("libraryTop")
                    }
                    .coordinateSpace(name: "library")
                    .onChange(of: editor.query) { proxy.scrollTo("libraryTop", anchor: .top) }
                    .overlay {
                        if groups.isEmpty {
                            if store.availableCards.isEmpty {
                                ContentUnavailableView("All cards are on your deck", systemImage: "checkmark.circle")
                            } else {
                                ContentUnavailableView("No matching cards", systemImage: "magnifyingglass")
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if editor.overLibrary {
                RoundedRectangle(cornerRadius: 18).strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct CardPresentation: View {
    let id: CardID
    let available: Bool
    @Environment(DeckStore.self) private var store
    @Environment(DeckEditor.self) private var editor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var editing: Bool { available || store.isEditing }
    private var title: String { store.title(for: id) }
    private var action: String { available ? "Add \(title)" : "Hide \(title)" }
    private var animation: Animation? { reduceMotion ? nil : DeckEditor.spring }

    var body: some View {
        id.content
            .disabled(editing)
            .allowsHitTesting(!editing)
            .accessibilityHidden(editing)
            .opacity(editor.drag?.card == id ? (available ? 0.35 : 0) : 1)
            .overlay {
                if editing {
                    CardDragHandle(card: id, editor: editor)
                        .accessibilityHidden(true)
                        .contextMenu { actions }
                }
            }
            .overlay(alignment: .topTrailing) {
                if editing, case .script(let uuid) = id {
                    Button("Edit Script…", systemImage: "pencil.circle.fill") { store.openScriptSettings(uuid) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .font(.system(size: 18))
                        .background(.background, in: Circle())
                        .help("Edit Script…")
                        .offset(x: 5, y: -5)
                }
            }
            .overlay(alignment: .topLeading) {
                if editing {
                    Button(action: toggle) {
                        Image(systemName: available ? "plus" : "minus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(available ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                            .frame(width: 21, height: 21)
                            .background(available ? AnyShapeStyle(.tint) : AnyShapeStyle(.background), in: Circle())
                            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                    .help(action)
                    .accessibilityLabel(action)
                    .accessibilityActions { actions }
                    .onKeyPress(.upArrow) { move(-1) }
                    .onKeyPress(.downArrow) { move(1) }
                    .offset(x: -6, y: -6)
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                }
            }
    }

    @ViewBuilder private var actions: some View {
        if !available {
            Button("Move Earlier") { _ = move(-1) }.disabled(store.order.first == id)
            Button("Move Later") { _ = move(1) }.disabled(store.order.last == id)
        }
        Button(action, action: toggle)
    }

    private func move(_ delta: Int) -> KeyPress.Result {
        guard !available else { return .ignored }
        withAnimation(animation) { store.nudge(id, by: delta) }
        editor.reveal = id
        return .handled
    }

    private func toggle() {
        withAnimation(animation) {
            if available { editor.add(id, to: store) } else { store.hide(id) }
        }
    }
}
