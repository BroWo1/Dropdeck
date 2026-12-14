import SwiftUI

/// The CPU / Memory / Energy picker with the Activity Monitor button at the
/// right. Shared by Top Processes and Activity.
struct MetricHeader: View {
    @Binding var metric: PerformanceMetric

    var body: some View {
        HStack(spacing: 6) {
            Picker("Metric", selection: $metric) {
                ForEach(PerformanceMetric.allCases) { metric in
                    Text(metric.displayName).tag(metric)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Spacer(minLength: 0)

            Button {
                ActivityMonitor.open(metric)
            } label: {
                Image(systemName: "arrow.up.forward.app")
            }
            .buttonStyle(.borderless)
            .help("Open \(metric.displayName) in Activity Monitor")
            .accessibilityLabel("Open \(metric.displayName) in Activity Monitor")
        }
    }
}

struct TopProcessesCard: DeckCard {
    static let title = "Top Processes"
    static let symbol = "list.bullet.rectangle"
    static let size = CardSize.full
    static let category: CardCategory? = .performance

    @AppStorage(PerformanceMetric.storageKey) private var metric = PerformanceMetric.cpu
    private var monitor: ProcessMonitor { .shared }
    private var panel: PanelState { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 10) {
                MetricHeader(metric: $metric)
                TopUsageList(metric: metric)
            }
        }
        // Sample only while the panel is open and this card is on screen;
        // the task is cancelled when either stops being true.
        .task(id: panel.isOpen) {
            if panel.isOpen { await monitor.run() }
        }
    }
}

private struct TopUsageList: View {
    let metric: PerformanceMetric
    @State private var hovered: UsageGroup.ID?
    private var monitor: ProcessMonitor { .shared }

    static let rowCount = 5
    static let rowHeight: CGFloat = 30

    var body: some View {
        let rows = topRows
        let top = rows.first.map(value) ?? 0

        VStack(spacing: 0) {
            if rows.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Measuring")
            } else {
                ForEach(rows) { group in
                    UsageRow(
                        group: group,
                        metric: metric,
                        fraction: top > 0 ? value(group) / top : 0,
                        isHovered: hovered == group.id
                    )
                    .onHover { inside in
                        if inside {
                            hovered = group.id
                        } else if hovered == group.id {
                            hovered = nil
                        }
                    }
                }
            }
        }
        .frame(height: CGFloat(Self.rowCount) * Self.rowHeight, alignment: .top)
    }

    /// CPU and energy need two samples; memory is ready after one.
    private var topRows: [UsageGroup] {
        guard metric == .memory || monitor.hasRates else { return [] }
        let sorted = monitor.groups.sorted { lhs, rhs in
            let (a, b) = (value(lhs), value(rhs))
            return a != b ? a > b : lhs.name < rhs.name
        }
        return Array(sorted.prefix(Self.rowCount))
    }

    private func value(_ group: UsageGroup) -> Double {
        switch metric {
        case .cpu: group.cpu
        case .memory: Double(group.memory)
        case .energy: group.power
        }
    }
}

private struct UsageRow: View {
    let group: UsageGroup
    let metric: PerformanceMetric
    let fraction: Double
    let isHovered: Bool
    private var monitor: ProcessMonitor { .shared }

    var body: some View {
        Group {
            if monitor.pendingForceQuit == group.id {
                forceQuitConfirmation
            } else {
                usage
            }
        }
        .frame(height: TopUsageList.rowHeight)
    }

    private var usage: some View {
        HStack(spacing: 8) {
            icon
                .frame(width: 16, height: 16)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(group.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text(valueText)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                UsageBar(fraction: fraction)
            }

            quitButton
                .frame(width: 16)
        }
        .contentShape(.rect)
        .help(group.processCount > 1 ? "\(group.name) and \(group.processCount - 1) helper processes" : group.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(group.name)
        .accessibilityValue(valueText)
        .accessibilityActions {
            if group.isApp {
                Button("Quit") { monitor.quit(group, force: false) }
                Button("Force Quit") { monitor.pendingForceQuit = group.id }
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let image = monitor.icon(for: group) {
            Image(nsImage: image).resizable()
        } else {
            Image(systemName: "terminal")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var quitButton: some View {
        if group.isApp {
            Button {
                if NSEvent.modifierFlags.contains(.option) {
                    monitor.pendingForceQuit = group.id
                } else {
                    monitor.quit(group, force: false)
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .opacity(isHovered ? 1 : 0)
            .help("Quit \(group.name) (⌥-click to force quit)")
        } else {
            // Holds the same space so every row's bar has the same width.
            Color.clear
        }
    }

    private var forceQuitConfirmation: some View {
        HStack(spacing: 6) {
            Text("Force quit \(group.name)?")
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button("Cancel") { monitor.pendingForceQuit = nil }
                .controlSize(.small)
            Button("Force Quit", role: .destructive) { monitor.quit(group, force: true) }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.red)
        }
    }

    private var valueText: String {
        switch metric {
        case .cpu:
            let percent = group.cpu * 100
            return percent < 10 ? String(format: "%.1f%%", percent) : String(format: "%.0f%%", percent)
        case .memory:
            return Int64(group.memory).formatted(.byteCount(style: .memory))
        case .energy:
            // Background processes draw milliwatts; show them in mW.
            return group.power < 1 ? String(format: "≈%.0f mW", group.power * 1000) : String(format: "≈%.1f W", group.power)
        }
    }
}

/// A thin bar showing a row's share of the top row's value. Drawn instead of
/// `ProgressView`, whose AppKit indicator animates every value change.
private struct UsageBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(.tint)
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 4)
            .transaction { $0.animation = nil }
            .accessibilityHidden(true)
    }
}
