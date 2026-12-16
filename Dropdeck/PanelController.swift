import AppKit
import SwiftUI

/// Owns the menu bar icon and the popover that holds the deck.
final class PanelController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let editor = DeckEditor()
    private var keyMonitor: Any?
    private var lastCloseTime = Date.distantPast
    private var trayPin: TrayWindowPin?

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        if let button = statusItem.button {
            // Let macOS tint the logo for light and dark menu bars.
            let icon = NSImage(named: "MenuBarIcon")
            icon?.isTemplate = true
            icon?.accessibilityDescription = "Dropdeck"
            button.image = icon ?? NSImage(systemSymbolName: "rectangle.stack", accessibilityDescription: "Dropdeck")
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.behavior = .transient
        popover.delegate = self
        let host = NSHostingController(rootView: DeckPanelView(
            hotKey: .openPanel,
            onClose: { [weak self] in self?.close() }
        ).environment(DeckStore.shared).environment(editor))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        editor.host = host.view
        PanelState.shared.onClose = { [weak self] in self?.close() }
        PanelState.shared.onTrayPinChange = { [weak self] in self?.setTrayPinned($0) }
    }

    func toggle() {
        popover.isShown ? close() : show()
    }

    func show() {
        guard !popover.isShown, let button = statusItem.button else { return }
        if let screen = button.window?.screen ?? NSScreen.main {
            editor.screenSize = screen.visibleFrame.size
        }
        // Activate so text fields get keyboard focus and Esc reaches the popover.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func close() {
        PanelState.shared.isTrayPinned = false
        popover.performClose(nil)
    }

    private func setTrayPinned(_ pinned: Bool) {
        if pinned {
            popover.behavior = .applicationDefined
            if let window = popover.contentViewController?.view.window {
                trayPin = TrayWindowPin(window)
            }
        } else {
            trayPin?.restore()
            trayPin = nil
            popover.behavior = .transient
        }
    }

    // MARK: Status item

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
            return
        }
        if popover.isShown {
            close()
        } else if Date().timeIntervalSince(lastCloseTime) > 0.3 {
            // A transient popover closes itself on the mouse-down that hits the
            // status item; without this check the mouse-up would reopen it.
            show()
        }
    }

    private func showStatusMenu() {
        close()
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Dropdeck", action: #selector(openFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Dropdeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openFromMenu() { show() }
    @objc private func openSettingsFromMenu() { AppActions.openSettings() }

    // MARK: NSPopoverDelegate

    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        !PanelState.shared.isTrayPinned
    }

    func popoverWillShow(_ notification: Notification) {
        PanelState.shared.isOpen = true
        statusItem.button?.highlight(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown,
                  NSApp.modalWindow == nil, !FileTrayStore.shared.isDragging else { return event }
            let store = DeckStore.shared
            if !store.isEditing, store.order.contains(.fileTray),
               let window = self.popover.contentViewController?.view.window,
               FileTrayStore.shared.handleRemovalShortcut(event, in: window) {
                return nil
            }
            guard event.keyCode == 53 /* Esc */ else { return event }
            if store.isEditing {
                let animation = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : DeckEditor.spring
                if self.editor.drag != nil {
                    self.editor.cancel(animation: animation)
                } else if !self.editor.query.isEmpty {
                    self.editor.query = ""
                } else {
                    withAnimation(animation) {
                        store.isEditing = false
                        self.editor.finish()
                    }
                }
            } else if store.order.contains(.appBundles), BundleStore.shared.goBack() {
                // An open bundle folder or editor steps back one level.
            } else {
                self.close()
            }
            return nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        PanelState.shared.isOpen = false
        DeckStore.shared.isEditing = false
        editor.finish()
        BundleStore.shared.panelDidClose()
        AppLibrary.shared.forgetResolved()
        statusItem.button?.highlight(false)
        lastCloseTime = Date()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

/// Apply only for the duration of an explicit File Tray pin. AppKit may
/// reuse the popover window, including its original Space and level settings.
struct TrayWindowPin {
    private let window: NSWindow
    private let level: NSWindow.Level
    private let behavior: NSWindow.CollectionBehavior
    private let hidesOnDeactivate: Bool

    init(_ window: NSWindow) {
        self.window = window
        level = window.level
        behavior = window.collectionBehavior
        hidesOnDeactivate = window.hidesOnDeactivate

        // These groups contain mutually exclusive AppKit options.
        var pinned = behavior
        pinned.subtract([.moveToActiveSpace, .fullScreenPrimary, .fullScreenNone, .primary, .auxiliary])
        pinned.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications])
        window.hidesOnDeactivate = false
        if level < .floating { window.level = .floating }
        window.collectionBehavior = pinned
    }

    func restore() {
        window.level = level
        window.collectionBehavior = behavior
        window.hidesOnDeactivate = hidesOnDeactivate
    }
}

enum AppActions {
    /// Opens the SwiftUI Settings scene by invoking the app menu's Settings item,
    /// which works from AppKit code and from views hosted outside a SwiftUI scene.
    static func openSettings() {
        NSApp.activate()
        guard let appMenu = NSApp.mainMenu?.items.first?.submenu,
              let index = appMenu.items.firstIndex(where: { $0.keyEquivalent == "," })
        else { return }
        appMenu.performActionForItem(at: index)
    }
}
