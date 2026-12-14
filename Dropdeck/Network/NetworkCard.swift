import AppKit
import SwiftUI

/// Download speed, with upload speed and the connection type underneath.
struct NetworkCard: DeckCard {
    static let title = "Network"
    static let symbol = "network"
    static let size = CardSize.half
    static let category: CardCategory? = .performance

    private var monitor: NetworkMonitor { .shared }
    private var panel: PanelState { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(monitor.connection?.kind == .offline ? .secondary : .primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .accessibilityElement(children: .combine)
        }
        .contentShape(.rect)
        .onTapGesture { NetworkMonitor.openSettings() }
        .help(monitor.ipAddress.map { "IP address \($0). Click for Network settings." } ?? "Click for Network settings.")
        .contextMenu {
            if let ip = monitor.ipAddress {
                Button("Copy IP Address (\(ip))") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(ip, forType: .string)
                }
            }
            Button("Open Network Settings") { NetworkMonitor.openSettings() }
        }
        .task(id: panel.isOpen) {
            if panel.isOpen { await monitor.run() }
        }
    }

    private var headline: String {
        if monitor.connection?.kind == .offline { return "Offline" }
        guard let rates = monitor.rates else { return "—" }
        return "↓ " + NetworkCounters.rateText(rates.down)
    }

    private var caption: String {
        guard let connection = monitor.connection else { return "" }
        if connection.kind == .offline { return "No connection" }
        guard let rates = monitor.rates else { return connection.title }
        return "↑ \(NetworkCounters.rateText(rates.up)) · \(connection.title)"
    }
}
