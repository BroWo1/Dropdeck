import Observation

/// Whether the panel is on screen. Cards use it to do work only while visible.
@Observable
final class PanelState {
    static let shared = PanelState()
    var isOpen = false {
        didSet { if !isOpen { isTrayPinned = false } }
    }

    /// Only the hold requested by File Tray. AppKit can also keep a popover open.
    var isTrayPinned = false {
        didSet {
            if oldValue != isTrayPinned { onTrayPinChange(isTrayPinned) }
        }
    }

    @ObservationIgnored var onTrayPinChange: (Bool) -> Void = { _ in }

    /// Set by the panel controller; cards call `close()` after launching an app.
    @ObservationIgnored var onClose: () -> Void = {}

    func close() { onClose() }
}
