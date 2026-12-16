import AppKit
import SwiftUI
import Testing
@testable import Dropdeck

@MainActor
struct JoinedDeckTests {
    @Test func libraryReflowsWithoutMovingTheDeck() throws {
        let suite = "JoinedDeckTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["network"], forKey: "deck.order")
        defaults.set(CardID.legacyOrder.filter { $0 != .network }.map(\.rawValue), forKey: "deck.hidden")
        let store = DeckStore(defaults: defaults)
        let editor = DeckEditor()
        store.isEditing = true
        let host = NSHostingView(rootView: DeckPanelView(hotKey: .openPanel, onClose: {})
            .environment(store).environment(editor))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 680, height: editor.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        editor.host = host
        defer { window.contentView = nil }

        func frames() -> [CardID: CGRect] {
            host.layoutSubtreeIfNeeded()
            var frames: [CardID: CGRect] = [:]
            func visit(_ view: NSView) {
                if let handle = view as? CardDragHandle.Handle, let card = handle.card {
                    frames[card] = handle.convert(handle.bounds, to: host)
                }
                view.subviews.forEach(visit)
            }
            visit(host)
            return frames
        }

        let initial = frames()
        let memory = try #require(initial[.memoryStatus])
        let thermal = try #require(initial[.thermalStatus])
        let network = try #require(initial[.network])
        #expect(memory.width == 153)
        #expect(thermal.minX - memory.minX == 163)
        #expect(thermal.minY == memory.minY)
        #expect(network.width == 316)
        #expect(network.minX - memory.minX == 340)
        #expect(initial[.drives] != nil)
        editor.toggleSection(CardCategory.performance.rawValue)
        let collapsed = frames()
        #expect(collapsed[.memoryStatus] == nil)
        #expect(collapsed[.drives] != nil)
        #expect(collapsed[.network] == network)
        editor.query = "Memory"
        #expect(frames()[.memoryStatus]?.width == 153)
        editor.query = ""
        #expect(frames()[.memoryStatus] == nil)

        editor.toggleSection(CardCategory.performance.rawValue)
        let source = try #require(frames()[.memoryStatus])
        let start = CGPoint(x: source.midX, y: source.midY)
        let destination = CGPoint(x: network.maxX - 70, y: network.midY)
        let hit = host.hitTest(host.convert(start, to: host.superview))
        let handle = try #require(hit as? CardDragHandle.Handle)
        try #require(handle.card == .memoryStatus)
        func event(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: host.convert(point, to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        handle.mouseDown(with: try event(.leftMouseDown, at: start))
        handle.mouseDragged(with: try event(.leftMouseDragged, at: destination))
        #expect(editor.previewOrder == [.network, .memoryStatus])
        #expect(store.order == [.network])
        #expect(!store.canUndo)
        host.layoutSubtreeIfNeeded()
        handle.mouseUp(with: try event(.leftMouseUp, at: destination))
        #expect(store.order == [.network, .memoryStatus])
        store.undoLayoutChange()
        #expect(store.order == [.network])
    }
}
