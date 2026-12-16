import SwiftUI

/// One coordinate space for the two scroll views and the lifted card.
@Observable
final class DeckEditor {
    static let space = "customization"
    static let spring = Animation.snappy(duration: 0.28)

    var screenSize = CGSize(width: 900, height: 900)
    var compact: Bool { screenSize.width < DeckPanelView.width * 2 + 32 }
    var height: CGFloat { max(1, screenSize.height - 36) }
    var showingLibrary = false
    var query = "" {
        didSet {
            if query != oldValue { collapsedSearchSections.removeAll() }
        }
    }
    private var collapsedSections: Set<CardGroup.ID> = []
    private var collapsedSearchSections: Set<CardGroup.ID> = []
    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func isExpanded(_ section: CardGroup.ID) -> Bool {
        !(searching ? collapsedSearchSections : collapsedSections).contains(section)
    }

    func toggleSection(_ section: CardGroup.ID) {
        if searching {
            collapsedSearchSections.formSymmetricDifference([section])
        } else {
            collapsedSections.formSymmetricDifference([section])
        }
    }
    var visiblePreviews: Set<CardID> = []
    var reveal: CardID?
    private(set) var drag: Lift?
    private(set) var previewOrder: [CardID]?
    private(set) var overLibrary = false

    struct Lift {
        let card: CardID
        let image: NSImage
        let origin: CGRect
        var frame: CGRect
        var settling = false
    }

    @ObservationIgnored var frames: [CardID: CGRect] = [:]
    @ObservationIgnored var deckFrame = CGRect.zero
    @ObservationIgnored var viewport = CGRect.zero
    @ObservationIgnored weak var scrollView: NSScrollView?
    @ObservationIgnored weak var host: NSView?
    @ObservationIgnored private var dragFrames: [CardID: CGRect] = [:]
    @ObservationIgnored private var scrollTask: Task<Void, Never>?
    @ObservationIgnored private var pointer = CGPoint.zero
    @ObservationIgnored private var inDeck = false

    func finish() {
        clearDrag()
        query = ""
        collapsedSections.removeAll()
        showingLibrary = false
        reveal = nil
        visiblePreviews.removeAll()
    }

    func add(_ card: CardID, to store: DeckStore) {
        store.show(card)
        showingLibrary = false
        reveal = card
    }

    func begin(_ card: CardID, image: NSImage, origin: CGRect) {
        clearDrag()
        dragFrames = frames
        drag = Lift(card: card, image: image, origin: origin, frame: origin)
        tick()
    }

    func update(pointer: CGPoint, translation: CGSize, store: DeckStore, animation: Animation?) {
        guard let lift = drag, !lift.settling else { return }
        self.pointer = pointer
        drag?.frame = lift.origin.offsetBy(dx: translation.width, dy: translation.height)
        updateTarget(store: store, animation: animation)
        if inDeck && scrollTask == nil {
            scrollTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(16))
                    guard !Task.isCancelled, let self else { return }
                    if self.scrollAtEdge() { self.updateTarget(store: store, animation: animation) }
                }
            }
        }
    }

    private func scrollAtEdge() -> Bool {
        guard inDeck, let scrollView, let document = scrollView.documentView else { return false }
        let distance = pointer.y - viewport.midY
        let speed = max(0, abs(distance) - viewport.height / 2 + 36) / 4
        guard speed > 0 else { return false }
        let clip = scrollView.contentView
        let y = clip.bounds.minY + (distance < 0 ? -speed : speed)
        let next = min(max(0, y), max(0, document.frame.height - clip.bounds.height))
        guard next != clip.bounds.minY else { return false }
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: next))
        scrollView.reflectScrolledClipView(clip)
        return true
    }

    private func updateTarget(store: DeckStore, animation: Animation?) {
        guard let lift = drag else { return }
        let source = store.order.firstIndex(of: lift.card)
        inDeck = viewport.contains(pointer)
        overLibrary = !compact && source != nil && pointer.x >= 0 && pointer.x < viewport.minX
            && pointer.y >= 0 && pointer.y < height
        guard inDeck else {
            if previewOrder != nil { withAnimation(animation) { previewOrder = nil } }
            return
        }

        // Freeze height measurements while neighboring cards are springing into place.
        var rest = store.order
        if let source { rest.remove(at: source) }
        let heights = rest.map { dragFrames[$0]?.height ?? lift.origin.height }
        let current = previewOrder?.firstIndex(of: lift.card) ?? source
        let center = CGPoint(
            x: (source == nil || lift.card.size == .half ? pointer.x : lift.frame.midX) - deckFrame.minX,
            y: (source == nil ? pointer.y : lift.frame.midY) - deckFrame.minY
        )
        let index = DeckGeometry.dropIndex(
            dragged: lift.card.size, rest: rest.map(\.size), center: center,
            current: current ?? rest.count, width: deckFrame.width, spacing: DeckView.spacing,
            draggedHeight: lift.origin.height, heights: heights, hysteresis: current == nil ? 0 : 12
        )
        rest.insert(lift.card, at: index)
        guard rest != previewOrder else { return }
        withAnimation(animation) { previewOrder = rest }
        if index != current { tick() }
    }

    func drop(in store: DeckStore, animation: Animation?) {
        guard let lift = drag, !lift.settling else { return }
        if overLibrary {
            withAnimation(animation) {
                store.hide(lift.card)
                clearDrag()
            }
        } else if inDeck, let index = previewOrder?.firstIndex(of: lift.card) {
            let slot = frames[lift.card]?.offsetBy(dx: deckFrame.minX, dy: deckFrame.minY)
            withAnimation(animation) {
                if store.order.contains(lift.card) {
                    store.move(lift.card, to: index)
                } else {
                    store.show(lift.card, at: index)
                }
                previewOrder = nil
            }
            settle(to: slot ?? lift.frame, animation: animation)
        } else {
            cancel(animation: animation)
        }
    }

    func cancel(animation: Animation?) {
        guard let lift = drag else { return }
        withAnimation(animation) { previewOrder = nil }
        settle(to: lift.origin, animation: animation)
    }

    private func settle(to frame: CGRect, animation: Animation?) {
        scrollTask?.cancel()
        overLibrary = false
        let image = drag?.image
        withAnimation(animation) {
            drag?.frame = frame
            drag?.settling = true
        } completion: {
            if self.drag?.image === image { self.clearDrag() }
        }
    }

    private func clearDrag() {
        scrollTask?.cancel()
        scrollTask = nil
        drag = nil
        inDeck = false
        previewOrder = nil
        overLibrary = false
        dragFrames.removeAll()
    }

    private func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Use the actual mounted pixels so lifting a card never starts another sampler.
struct CardDragHandle: NSViewRepresentable {
    let card: CardID
    let editor: DeckEditor
    @Environment(DeckStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> Handle { Handle(frame: .zero) }

    func updateNSView(_ view: Handle, context: Context) {
        view.card = card
        view.editor = editor
        view.store = store
        view.animation = reduceMotion ? nil : DeckEditor.spring
    }

    final class Handle: NSView {
        var card: CardID?
        weak var editor: DeckEditor?
        weak var store: DeckStore?
        var animation: Animation?
        private var start: NSPoint?
        private var lifted = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {
            start = event.locationInWindow
            lifted = false
        }

        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let start, let card, let editor, let store, store.isEditing,
                  let host = editor.host else { return }
            let translation = CGSize(width: point.x - start.x, height: start.y - point.y)
            if !lifted {
                guard hypot(translation.width, translation.height) >= 3 else { return }
                let rect = convert(bounds, to: host)
                guard let bitmap = host.bitmapImageRepForCachingDisplay(in: rect) else { return }
                host.cacheDisplay(in: rect, to: bitmap)
                let image = NSImage(size: bounds.size)
                image.addRepresentation(bitmap)
                let y = host.isFlipped ? rect.minY : host.bounds.height - rect.maxY
                editor.begin(card, image: image, origin: CGRect(x: rect.minX, y: y, width: bounds.width, height: bounds.height))
                lifted = true
            }
            var cursor = host.convert(point, from: nil)
            if !host.isFlipped { cursor.y = host.bounds.height - cursor.y }
            editor.update(pointer: cursor, translation: translation, store: store, animation: animation)
        }

        override func mouseUp(with event: NSEvent) {
            defer { start = nil; lifted = false }
            guard lifted, let store, store.isEditing else { return }
            editor?.drop(in: store, animation: animation)
        }
    }
}
