import Observation

/// Whether the panel is on screen. Cards use it to do work only while visible.
@Observable
final class PanelState {
    static let shared = PanelState()
    var isOpen = false

    /// Set by the panel controller; cards call `close()` after launching an app.
    @ObservationIgnored var onClose: () -> Void = {}

    func close() { onClose() }
}
