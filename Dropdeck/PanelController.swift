import AppKit
import SwiftUI

/// Owns the menu bar icon and the popover that holds the deck.
final class PanelController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var keyMonitor: Any?
    private var lastCloseTime = Date.distantPast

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
        ).environment(DeckStore.shared))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        PanelState.shared.onClose = { [weak self] in self?.close() }
    }

    func toggle() {
        popover.isShown ? close() : show()
    }

    func show() {
        guard !popover.isShown, let button = statusItem.button else { return }
        // Activate so text fields get keyboard focus and Esc reaches the popover.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func close() {
        popover.performClose(nil)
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

    func popoverWillShow(_ notification: Notification) {
        PanelState.shared.isOpen = true
        statusItem.button?.highlight(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.popover.isShown, event.keyCode == 53 /* Esc */ else { return event }
            let store = DeckStore.shared
            if store.isEditing {
                // Esc leaves edit mode first; a second Esc closes the panel.
                withAnimation(.snappy(duration: 0.3)) { store.isEditing = false }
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
        BundleStore.shared.panelDidClose()
        AppLibrary.shared.forgetResolved()
        statusItem.button?.highlight(false)
        lastCloseTime = Date()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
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
