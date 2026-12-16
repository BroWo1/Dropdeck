import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Dropdeck

@MainActor
struct FileTrayTests {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let store = FileTrayStore()

    private func file(_ path: String) throws -> URL {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(path.utf8).write(to: url)
        return url
    }

    @Test func acceptsRegularFilesInOrderAndDeduplicatesByIdentity() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try file("A/photo.jpg")
        let second = try file("B/photo.jpg")
        let link = directory.appendingPathComponent("link.jpg")
        try FileManager.default.linkItem(at: first, to: link)
        await store.add([first, directory, first, link, URL(string: "https://example.com")!, second])
        #expect(store.files.map(\.url) == [first, second])
        #expect(store.message?.contains("2") == true)
        await store.add([second])
        #expect(store.files.count == 2)
        #expect(store.message == "Already in tray")
        store.remove(try #require(store.files.first?.id))
        #expect(store.files.map(\.url) == [second])
        #expect(try Data(contentsOf: first) == Data("A/photo.jpg".utf8))
        #expect(try Data(contentsOf: second) == Data("B/photo.jpg".utf8))
    }

    @Test func finderProvidersLoadFileURLsWithoutCopyingContents() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let urls = try [file("a file.txt"), file("Résumé.pdf")]
        let providers = urls.map { NSItemProvider(object: $0 as NSURL) }
        #expect(providers.allSatisfy { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        #expect(store.receive(providers))
        for _ in 0..<100 where store.files.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.files.map(\.url) == urls)
    }

    @Test func commandTogglesIndividualTilesAndShiftSelectsARange() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        await store.add(try [file("a"), file("b"), file("c")])
        let ids = store.files.map(\.id)
        try #require(ids.count == 3)
        let host = NSHostingView(rootView: HStack(spacing: 0) {
            ForEach(store.files) { file in TrayTile(file: file, store: store) }
        })
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }

        func click(_ index: Int, flags: NSEvent.ModifierFlags = []) throws {
            host.layoutSubtreeIfNeeded()
            let point = CGPoint(x: (CGFloat(index) + 0.5) * host.bounds.width / 3, y: host.bounds.midY)
            let hit = host.hitTest(host.convert(point, to: host.superview))
            let handle = try #require(hit as? FileDragHandle.Handle)
            func event(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(
                    with: type, location: host.convert(point, to: nil), modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                ))
            }
            handle.mouseDown(with: try event(.leftMouseDown))
            handle.mouseUp(with: try event(.leftMouseUp))
        }
        try click(2)
        try click(0)
        #expect(store.selection == [ids[0]])
        try click(2, flags: .command)
        #expect(store.selection == [ids[0], ids[2]])
        try click(2, flags: .command)
        #expect(store.selection == [ids[0]])
        try click(2, flags: .command)
        try click(0, flags: .shift)
        #expect(store.selection == Set(ids))
        try click(1, flags: .shift)
        #expect(store.selection == [ids[1], ids[2]])
        try click(1, flags: .command)
        #expect(store.selection == [ids[2]])
        try click(0, flags: .command)
        try click(2)
        #expect(store.selection == [ids[2]])

        host.layoutSubtreeIfNeeded()
        let removePoint = CGPoint(x: host.bounds.maxX - 9, y: host.isFlipped ? 9 : host.bounds.maxY - 9)
        let removeHit = host.hitTest(host.convert(removePoint, to: host.superview))
        #expect(removeHit != nil && !(removeHit is FileDragHandle.Handle))
    }

    @Test func commandBackspaceRemovesJustTheSelectedReferences() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let urls = try [file("a"), file("b"), file("c")]
        await store.add(urls)
        let ids = store.files.map(\.id)
        try #require(ids.count == 3)
        store.select(ids[0])
        store.select(ids[2], toggling: true)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 50),
                              styleMask: .borderless, backing: .buffered, defer: false)
        func backspace(_ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
                isARepeat: false, keyCode: UInt16(kVK_Delete)
            ))
        }
        let shortcut = try backspace(.command)
        #expect(!store.handleRemovalShortcut(try backspace([]), in: window))
        #expect(!store.handleRemovalShortcut(try backspace([.command, .shift]), in: window))
        #expect(!store.handleRemovalShortcut(shortcut, in: NSWindow()))
        let text = NSTextView(frame: window.contentLayoutRect)
        window.contentView = text
        try #require(window.makeFirstResponder(text))
        #expect(!store.handleRemovalShortcut(shortcut, in: window))
        try #require(window.makeFirstResponder(nil))
        #expect(store.files.map(\.url) == urls)
        #expect(store.handleRemovalShortcut(shortcut, in: window))
        #expect(store.files.map(\.url) == [urls[1]])
        #expect(store.selection.isEmpty)
        #expect(!store.handleRemovalShortcut(shortcut, in: window))
        #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func acceptedGroupDragConsumesOnlyTheOriginalSelectionInTrayOrder() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let urls = try [file("a"), file("b"), file("c")]
        await store.add(urls)
        let ids = store.files.map(\.id)
        try #require(ids.count == 3)
        store.select(ids[2])
        store.select(ids[1], extending: true)
        #expect(store.beginDrag(ids[2]) == [urls[1], urls[2]])
        store.endDrag([])
        #expect(store.selection == [ids[1], ids[2]])
        #expect(store.files.map(\.url) == urls)

        #expect(store.beginDrag(ids[1]) == [urls[1], urls[2]])
        store.select(ids[0])
        store.endDrag(.copy)
        #expect(store.files.map(\.url) == [urls[0]])
        #expect(store.selection == [ids[0]])
        #expect(urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func unselectedDragAndIndividualRemovalLeaveOtherSelectionsAlone() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let urls = try [file("a"), file("b"), file("c")]
        await store.add(urls)
        let ids = store.files.map(\.id)
        try #require(ids.count == 3)
        store.select(ids[1])
        store.select(ids[2], extending: true)
        #expect(store.beginDrag(ids[0]) == [urls[0]])
        store.endDrag(.copy)
        #expect(store.selection == [ids[1], ids[2]])
        store.remove(ids[1])
        #expect(store.selection == [ids[2]])
        store.clearSelection()
        #expect(store.selection.isEmpty)
        #expect(store.files.map(\.url) == [urls[2]])
    }

    @Test func missingFileBlocksTheWholeGroupUntilDeselected() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let urls = try [file("a"), file("b")]
        await store.add(urls)
        let ids = store.files.map(\.id)
        try #require(ids.count == 2)
        store.select(ids[0])
        store.select(ids[1], extending: true)
        try FileManager.default.removeItem(at: urls[1])
        #expect(store.beginDrag(ids[0]) == nil)
        #expect(!store.isDragging)
        #expect(store.files.last?.isAvailable == false)
        #expect(store.selection == Set(ids))
        store.select(ids[0])
        #expect(store.validatedURLs(for: store.actionIDs(for: ids[0])) == [urls[0]])
    }

    @Test func onlyAnAcceptedCopyConsumesTheDraggedEntry() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try file("first.txt")
        let second = try file("second.txt")
        await store.add([first, second])
        let id = try #require(store.files.last?.id)
        #expect(store.beginDrag(id) == [second])
        #expect(!store.receive([NSItemProvider(object: second as NSURL)]))
        store.endDrag([])
        #expect(!store.isDragging)
        #expect(store.files.count == 2)
        #expect(store.beginDrag(id) == [second])
        store.endDrag(.copy)
        #expect(store.files.map(\.url) == [first])
        #expect(try Data(contentsOf: second) == Data("second.txt".utf8))
    }

    @Test func replacementAtOriginalPathIsNeverExported() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = try file("test.txt")
        await store.add([original])
        let id = try #require(store.files.first?.id)
        let moved = directory.appendingPathComponent("moved.txt")
        try FileManager.default.moveItem(at: original, to: moved)
        await store.refresh()
        #expect(store.files.first?.isAvailable == false)
        _ = try file("test.txt")
        #expect(store.beginDrag(id) == nil)
        #expect(!store.isDragging)
        store.remove(id)
        #expect(store.files.isEmpty)
        #expect(FileManager.default.fileExists(atPath: original.path))
    }

    @Test func pinJoinsSpacesAndRestoresTheOriginalWindowSettings() {
        let window = NSPanel(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        let original: NSWindow.CollectionBehavior = [.moveToActiveSpace, .fullScreenNone, .auxiliary, .ignoresCycle]
        window.collectionBehavior = original
        window.level = .normal
        window.hidesOnDeactivate = true

        let pin = TrayWindowPin(window)
        #expect(window.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications, .ignoresCycle])
        #expect(window.level == .floating)
        #expect(!window.hidesOnDeactivate)
        pin.restore()
        #expect(window.collectionBehavior == original)
        #expect(window.level == .normal)
        #expect(window.hidesOnDeactivate)
    }

    @Test func closingResetsOnlyTheTrayPin() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let panel = PanelState()
        var changes: [Bool] = []
        panel.onTrayPinChange = { changes.append($0) }
        panel.isOpen = true
        panel.isTrayPinned = true
        let url = try file("report.pdf")
        await store.add([url])
        panel.isOpen = false
        panel.isOpen = true
        #expect(!panel.isTrayPinned)
        #expect(changes == [true, false])
        #expect(store.files.map(\.url) == [url])
        #expect(FileTrayStore().files.isEmpty)
    }
}
