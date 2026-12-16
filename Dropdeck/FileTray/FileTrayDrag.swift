import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct FileTrayDrop: DropDelegate {
    let store: FileTrayStore
    @Binding var count: Int

    func validateDrop(info: DropInfo) -> Bool {
        !DeckStore.shared.isEditing && !store.isDragging && info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        guard count == 0, validateDrop(info: info) else { return }
        count = max(1, info.itemProviders(for: [.fileURL]).count)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    func dropExited(info: DropInfo) { count = 0 }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: store.isDragging ? .forbidden : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        count = 0
        guard validateDrop(info: info) else { return false }
        return store.receive(info.itemProviders(for: [.fileURL]))
    }
}

extension FileTrayStore {
    /// Start reading every URL before performDrop returns. Providers can
    /// complete out of order, so assemble one batch in Finder's order.
    func receive(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty, !isDragging else { return false }
        var urls = [URL?](repeating: nil, count: providers.count)
        var remaining = providers.count
        for (index, provider) in providers.enumerated() {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                Task { @MainActor in
                    urls[index] = url
                    remaining -= 1
                    guard remaining == 0 else { return }
                    let decoded = urls.compactMap { $0 }
                    await self.add(decoded)
                    if decoded.count < urls.count { self.showMessage("Some files couldn't be read") }
                }
            }
        }
        return true
    }
}

/// AppKit reports whether a destination accepted the file. Keep the source
/// alive independently of the tile, even if the popover closes mid-drag.
extension FileTrayStore: NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? .copy : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        endDrag(operation)
    }
}

struct FileDragHandle: NSViewRepresentable {
    let id: UUID
    let store: FileTrayStore
    @Environment(\.isEnabled) private var isEnabled

    func makeNSView(context: Context) -> Handle {
        Handle(frame: .zero)
    }

    func updateNSView(_ view: Handle, context: Context) {
        view.fileID = isEnabled ? id : nil
        view.store = store
    }

    final class Handle: NSView {
        var fileID: UUID?
        weak var store: FileTrayStore?
        private var start: (point: NSPoint, modifiers: NSEvent.ModifierFlags)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            fileID == nil ? nil : super.hitTest(point)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            start = (event.locationInWindow, event.modifierFlags)
        }

        // Wait for release so dragging a selected tile keeps the group intact.
        override func mouseUp(with event: NSEvent) {
            defer { start = nil }
            guard let start, let fileID, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            if window?.firstResponder is NSText { window?.makeFirstResponder(nil) }
            store?.select(fileID, extending: start.modifiers.contains(.shift),
                          toggling: start.modifiers.contains(.command))
        }

        override func mouseDragged(with event: NSEvent) {
            let point = event.locationInWindow
            guard let start, hypot(point.x - start.point.x, point.y - start.point.y) >= 3 else { return }
            self.start = nil
            guard let fileID, let store, let urls = store.beginDrag(fileID) else { return }
            let cursor = convert(point, from: nil)
            let frame = NSRect(x: cursor.x - 20, y: cursor.y - 20, width: 40, height: 40)
            let items = urls.map { url in
                let item = NSDraggingItem(pasteboardWriter: url as NSURL)
                item.setDraggingFrame(frame, contents: NSWorkspace.shared.icon(forFile: url.path))
                return item
            }
            let session = beginDraggingSession(with: items, event: event, source: store)
            if items.count > 1 { session.draggingFormation = .stack }
        }
    }
}
