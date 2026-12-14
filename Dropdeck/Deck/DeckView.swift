import SwiftUI

/// The deck of cards. In normal mode it shows each card's content. In edit
/// mode the same views turn into compact tiles you can drag to reorder, hide,
/// or add back from Available Cards.
struct DeckView: View {
    @Environment(DeckStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let spacing: CGFloat = 10
    static let tileHeight: CGFloat = 44
    private static let space = "deck"

    @State private var drag: DragState?
    @State private var deckWidth: CGFloat = 316

    private struct DragState {
        var id: CardID
        /// Pointer position relative to the tile's top-left corner when the drag began.
        var grab: CGSize
        /// Current pointer position in the deck's coordinate space.
        var location: CGPoint
        var isSettling = false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .topLeading) {
                if store.isEditing {
                    emptySlots
                }

                DeckLayout(spacing: Self.spacing, stretchLoneHalves: !store.isEditing) {
                    ForEach(store.order) { id in
                        item(for: id)
                            .layoutValue(key: CardSizeKey.self, value: id.size)
                    }
                }

                if let drag {
                    floatingTile(for: drag)
                }
            }
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { deckWidth = $0 }

            if store.isEditing {
                AvailableCardsTray()
            }
        }
    }

    // MARK: Items

    @ViewBuilder
    private func item(for id: CardID) -> some View {
        if store.isEditing {
            EditTile(id: id, isPlaceholder: drag?.id == id) {
                withAnimation(animation) { store.hide(id) }
            }
            .frame(height: Self.tileHeight)
            .gesture(dragGesture(for: id))
            .accessibilityAction(named: "Move Earlier") { withAnimation(animation) { store.nudge(id, by: -1) } }
            .accessibilityAction(named: "Move Later") { withAnimation(animation) { store.nudge(id, by: 1) } }
            .accessibilityAction(named: "Hide") { withAnimation(animation) { store.hide(id) } }
        } else {
            id.content
        }
    }

    private var emptySlots: some View {
        ForEach(Array(editFrames().emptySlots.enumerated()), id: \.offset) { _, slot in
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(width: slot.width, height: slot.height)
                .offset(x: slot.minX, y: slot.minY)
                .accessibilityHidden(true)
        }
    }

    /// The tile under the pointer while dragging. Its slot in the layout shows
    /// a dashed outline where it will land.
    private func floatingTile(for drag: DragState) -> some View {
        EditTile(id: drag.id, isLifted: !drag.isSettling)
            .frame(width: tileWidth(for: drag.id), height: Self.tileHeight)
            .offset(x: drag.location.x - drag.grab.width, y: drag.location.y - drag.grab.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: Dragging

    private func dragGesture(for id: CardID) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { value in
                if drag?.id == id, drag?.isSettling == false {
                    drag?.location = value.location
                } else if let index = store.order.firstIndex(of: id) {
                    let frame = editFrames().frames[index]
                    drag = DragState(
                        id: id,
                        grab: CGSize(width: value.startLocation.x - frame.minX,
                                     height: value.startLocation.y - frame.minY),
                        location: value.location
                    )
                    performHaptic()
                }
                updateDropTarget()
            }
            .onEnded { _ in settle() }
    }

    private func updateDropTarget() {
        guard let drag, let current = store.order.firstIndex(of: drag.id) else { return }
        var rest = store.order
        rest.remove(at: current)
        let center = CGPoint(
            x: drag.location.x - drag.grab.width + tileWidth(for: drag.id) / 2,
            y: drag.location.y - drag.grab.height + Self.tileHeight / 2
        )
        let target = DeckGeometry.dropIndex(
            dragged: drag.id.size,
            rest: rest.map(\.size),
            center: center,
            current: current,
            width: deckWidth,
            spacing: Self.spacing,
            tileHeight: Self.tileHeight
        )
        guard target != current else { return }
        withAnimation(animation) { store.move(drag.id, to: target) }
        performHaptic()
    }

    /// Glides the floating tile into its slot, then drops the drag state.
    private func settle() {
        guard let current = drag, let index = store.order.firstIndex(of: current.id) else {
            drag = nil
            return
        }
        let slot = editFrames().frames[index]
        drag?.isSettling = true
        withAnimation(animation ?? .linear(duration: 0)) {
            drag?.location = CGPoint(x: slot.minX + current.grab.width, y: slot.minY + current.grab.height)
        } completion: {
            if drag?.id == current.id, drag?.isSettling == true { drag = nil }
        }
    }

    // MARK: Helpers

    private var animation: Animation? {
        reduceMotion ? nil : .snappy(duration: 0.28)
    }

    private func editFrames() -> DeckGeometry.Result {
        DeckGeometry.layout(
            sizes: store.order.map(\.size),
            width: deckWidth,
            spacing: Self.spacing,
            stretchLoneHalves: false
        ) { _, _ in Self.tileHeight }
    }

    private func tileWidth(for id: CardID) -> CGFloat {
        id.size == .full ? deckWidth : (deckWidth - Self.spacing) / 2
    }

    private func performHaptic() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// A compact stand-in for a card while editing.
private struct EditTile: View {
    @Environment(DeckStore.self) private var store
    let id: CardID
    var isPlaceholder = false
    var isLifted = false
    var onHide: (() -> Void)? = nil

    var body: some View {
        ZStack {
            if isPlaceholder {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            } else {
                HStack(spacing: 8) {
                    if let onHide {
                        Button(action: onHide) {
                            Image(systemName: "minus.circle.fill")
                                .symbolRenderingMode(.hierarchical)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .help("Hide \(store.title(for: id))")
                        .accessibilityLabel("Hide \(store.title(for: id))")
                    }
                    Image(systemName: id.symbol)
                        .foregroundStyle(.tint)
                        .frame(width: 18)
                    if case .script(let scriptID) = id {
                        Button(store.title(for: id)) { store.openScriptSettings(scriptID) }
                            .buttonStyle(.plain)
                            .help("Edit Script")
                            .lineLimit(1)
                    } else {
                        Text(id.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.quaternary, in: .rect(cornerRadius: 12))
                .background(isLifted ? AnyShapeStyle(.background) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
            }
        }
        .scaleEffect(isLifted ? 1.04 : 1)
        .shadow(color: .black.opacity(isLifted ? 0.22 : 0), radius: 10, y: 4)
        .contentShape(.rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(store.title(for: id))
    }
}

/// Hidden cards, each with a button to add it back to the end of the deck.
private struct AvailableCardsTray: View {
    @Environment(DeckStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let groups = CardGroup.grouping(store.availableCards)
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Available Cards")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        // A lone "Other" group needs no label of its own.
                        if groups.count > 1 || group.category != nil {
                            Text(group.title)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                            ForEach(group.cards) { id in
                                addButton(for: id)
                            }
                        }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private func addButton(for id: CardID) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) { store.show(id) }
        } label: {
            Label(store.title(for: id), systemImage: "plus.circle.fill")
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .help("Add \(store.title(for: id))")
    }
}
