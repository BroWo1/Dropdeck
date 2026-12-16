import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

extension FileTrayStore {
    func handleRemovalShortcut(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.keyCode == kVK_Delete,
              event.modifierFlags.intersection([.command, .option, .shift, .control, .function]) == .command,
              event.window === window, !(window.firstResponder is NSText),
              !selection.isEmpty else { return false }
        remove(selection)
        return true
    }
}

struct FileTrayCard: DeckCard {
    static let title = "File Tray"
    static let symbol = "tray"
    static let size = CardSize.full

    private var store: FileTrayStore { .shared }
    private var panel: PanelState { .shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropCount = 0

    private var trayAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }

    private var countLabel: String {
        store.selection.isEmpty ? store.files.count.formatted() : "\(store.selection.count) selected"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { panel.isTrayPinned.toggle() } label: {
                HStack(spacing: 6) {
                    Label(Self.title, systemImage: Self.symbol)
                        .font(.subheadline.weight(.semibold))
                    if let message = store.message {
                        Text(message).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    } else if !store.files.isEmpty {
                        Text(countLabel).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: panel.isTrayPinned ? "pin.fill" : "pin")
                        .foregroundStyle(panel.isTrayPinned ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(panel.isTrayPinned ? "Unpin the deck" : "Keep the deck open across apps and desktops")
            .accessibilityLabel(panel.isTrayPinned ? "File Tray, unpin deck" : "File Tray, pin deck")
            .accessibilityValue(store.message ?? "\(store.files.count) files, \(store.selection.count) selected")

            ZStack {
                if dropCount > 0 {
                    Label(dropCount == 1 ? "Add 1 file" : "Add \(dropCount) files",
                          systemImage: "plus.circle")
                        .foregroundStyle(.tint)
                        .transition(TrayTransition())
                } else if store.files.isEmpty {
                    emptyTray
                        .id(panel.isTrayPinned)
                        .transition(TrayTransition())
                } else {
                    fileStrip
                        .transition(TrayTransition())
                }
            }
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: 76)
            .animation(trayAnimation, value: panel.isTrayPinned)
            .animation(trayAnimation, value: dropCount > 0)
            .animation(trayAnimation, value: store.files.count)
        }
        .padding(12)
        .background(.quaternary, in: .rect(cornerRadius: 12))
        .overlay {
            if dropCount > 0 {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.tint.opacity(0.08))
                    .strokeBorder(.tint, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .onDrop(of: [.fileURL], delegate: FileTrayDrop(store: store, count: $dropCount))
        .contextMenu {
            Button("Add Files…") { chooseFiles() }
            if !store.selection.isEmpty {
                Button("Deselect All") { store.clearSelection() }
            }
        }
        .task(id: panel.isOpen) {
            if panel.isOpen { await store.refresh() }
            else { dropCount = 0 }
        }
        .onDisappear { panel.isTrayPinned = false }
    }

    private var emptyTray: some View {
        Button { panel.isTrayPinned.toggle() } label: {
            VStack(spacing: 4) {
                Image(systemName: panel.isTrayPinned ? "tray.and.arrow.down" : "pin")
                    .font(.title2)
                    .foregroundStyle(.tint)
                Text(panel.isTrayPinned ? "Drop files here" : "Click to pin the deck")
                    .font(.subheadline.weight(.medium))
                if panel.isTrayPinned {
                    Text("Originals stay in place").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(panel.isTrayPinned ? "Unpin deck" : "Pin deck to add files")
    }

    private var fileStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 6) {
                    ForEach(store.files) { file in
                        TrayTile(file: file, store: store)
                            .transition(TrayTransition())
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: store.files.last?.id) { _, id in
                if let id { proxy.scrollTo(id, anchor: .trailing) }
            }
        }
    }

    private func chooseFiles() {
        panel.isTrayPinned = true
        let picker = NSOpenPanel()
        picker.allowsMultipleSelection = true
        picker.prompt = "Add to Tray"
        if picker.runModal() == .OK {
            let urls = picker.urls
            Task { await store.add(urls) }
        }
    }
}

private struct TrayTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .blur(radius: phase.isIdentity ? 0 : 4)
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

struct TrayTile: View {
    let file: TrayFile
    let store: FileTrayStore
    private var name: String { file.url.lastPathComponent }
    private var selected: Bool { store.selection.contains(file.id) }
    private var actionIDs: Set<UUID> { store.actionIDs(for: file.id) }
    private var copyLabel: String { actionIDs.count > 1 ? "Copy \(actionIDs.count) Files" : "Copy" }
    private var removeLabel: String {
        actionIDs.count > 1 ? "Remove \(actionIDs.count) Files from Tray" : "Remove from Tray"
    }

    var body: some View {
        VStack(spacing: 4) {
            if file.isAvailable {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file.url.path))
                    .resizable().scaledToFit().frame(width: 38, height: 38)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2).foregroundStyle(.orange).frame(height: 38)
            }
            Text(file.isAvailable ? name : "Unavailable")
                .font(.caption).lineLimit(1).truncationMode(.middle)
        }
        .frame(width: 68, height: 72)
        .background(Color.accentColor.opacity(selected ? 0.16 : 0), in: .rect(cornerRadius: 9))
        .overlay { FileDragHandle(id: file.id, store: store) }
        .focusable()
        .onKeyPress(.space, phases: .down) { press in
            store.select(file.id, extending: press.modifiers.contains(.shift))
            return .handled
        }
        .help(file.url.path)
        .contextMenu {
            Button(copyLabel) { copy() }
            Button(removeLabel) { store.remove(actionIDs) }
            if !store.selection.isEmpty {
                Divider()
                Button("Deselect All") { store.clearSelection() }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(file.isAvailable ? name : "\(name), unavailable")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { store.select(file.id) }
        .accessibilityAction(named: Text(copyLabel)) { copy() }
        .accessibilityAction(named: Text(removeLabel)) { store.remove(actionIDs) }
        .overlay(alignment: .topTrailing) {
            Button { store.remove(file.id) } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help("Remove \(name) from the tray")
            .accessibilityLabel("Remove \(name) from the tray")
        }
    }

    private func copy() {
        guard let urls = store.validatedURLs(for: actionIDs) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls.map { $0 as NSURL })
    }
}
