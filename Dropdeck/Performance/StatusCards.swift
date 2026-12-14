import SwiftUI

// Four half-width cards with one system status each. They read from the
// always-on SystemMonitor, so they show values as soon as the panel opens.

struct MemoryStatusCard: DeckCard {
    static let title = "Memory"
    static let symbol = "memorychip"
    static let size = CardSize.half
    static let category: CardCategory? = .performance

    var body: some View {
        let memory = SystemMonitor.shared.memory
        // Physical memory used, colored by memory pressure.
        let color: Color = switch memory?.pressure {
        case .critical: .red
        case .warning: .yellow
        case .normal: .green
        case nil: .secondary
        }
        StatusCardBody(
            title: Self.title, symbol: Self.symbol,
            status: memory.map { "\(bytes($0.used)) of \(bytes($0.total))" } ?? "—",
            statusColor: color,
            detail: memory.flatMap { $0.swapUsed > 0 ? "\(bytes($0.swapUsed)) swap" : nil }
        )
    }

    private func bytes(_ value: UInt64) -> String {
        Int64(value).formatted(.byteCount(style: .memory))
    }
}

struct ThermalStatusCard: DeckCard {
    static let title = "Thermal"
    static let symbol = "thermometer.medium"
    static let size = CardSize.half
    static let category: CardCategory? = .performance

    var body: some View {
        let monitor = SystemMonitor.shared
        let (status, color, detail): (String, Color, String) = switch monitor.thermalState {
        case .nominal: ("Normal", .green, "No throttling")
        case .fair: ("Warm", .yellow, "Fans may speed up")
        case .serious: ("Throttling", .orange, "Performance reduced")
        case .critical: ("Critical", .red, "Heavily throttled")
        @unknown default: ("Unknown", .secondary, "—")
        }
        StatusCardBody(title: Self.title, symbol: Self.symbol, status: status, statusColor: color,
                       detail: monitor.isLowPowerMode ? "Low Power Mode on" : detail)
    }
}

struct BatteryStatusCard: DeckCard {
    static let title = "Battery"
    static let symbol = "battery.100percent"
    static let size = CardSize.half
    static let category: CardCategory? = .performance

    var body: some View {
        let monitor = SystemMonitor.shared
        if let battery = monitor.battery {
            let percent = Int((battery.charge * 100).rounded())
            // Battery power from the sensor: green while charging, red when low.
            let color: Color = battery.isCharging ? .green : percent <= 15 ? .red : .primary
            StatusCardBody(
                title: Self.title, symbol: Self.symbol,
                status: monitor.power.battery.map { String(format: "%.1f W", $0) } ?? "—",
                statusColor: color,
                detail: battery.health.map { "Health \(Int(($0 * 100).rounded()))%" }
            )
        } else {
            StatusCardBody(title: Self.title, symbol: Self.symbol,
                           status: monitor.hasRead ? "No battery" : "—", statusColor: .secondary)
        }
    }
}

struct StorageStatusCard: DeckCard {
    static let title = "Storage"
    static let symbol = "internaldrive"
    static let size = CardSize.half
    static let category: CardCategory? = .performance

    var body: some View {
        if let storage = SystemMonitor.shared.storage {
            let lowSpace = storage.total > 0 && Double(storage.available) / Double(storage.total) < 0.1
            StatusCardBody(title: Self.title, symbol: Self.symbol,
                           status: "\(storage.available.formatted(.byteCount(style: .file))) free",
                           statusColor: lowSpace ? .orange : .primary)
        } else {
            StatusCardBody(title: Self.title, symbol: Self.symbol, status: "—", statusColor: .secondary)
        }
    }
}

/// A status value with an optional line of detail under it.
private struct StatusCardBody: View {
    let title: String
    let symbol: String
    let status: String
    let statusColor: Color
    var detail: String? = nil

    var body: some View {
        CardContainer(title: title, symbol: symbol) {
            VStack(alignment: .leading, spacing: 2) {
                Text(status)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(statusColor)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
