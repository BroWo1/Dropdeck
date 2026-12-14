import Charts
import SwiftUI

/// The last 2.5 minutes of whole-system CPU, memory or power as a graph.
struct ActivityCard: DeckCard {
    static let title = "Activity"
    static let symbol = "waveform.path.ecg"
    static let size = CardSize.full
    static let category: CardCategory? = .performance

    @AppStorage(PerformanceMetric.storageKey) private var metric = PerformanceMetric.cpu
    private var monitor: SystemMonitor { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 8) {
                MetricHeader(metric: $metric)
                headline
                ActivityChart(metric: metric, history: monitor.history, memoryColor: memoryColor)
                    .frame(height: 104)
            }
        }
    }

    private var headline: some View {
        let (value, color, detail) = current
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("Last 2.5 min")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .combine)
    }

    private var current: (String, Color, String) {
        switch metric {
        case .cpu:
            guard let cpu = monitor.cpu else { return ("—", .secondary, "") }
            return (percent(cpu.total), cpu.total > 0.85 ? .orange : .primary,
                    "User \(percent(cpu.user)) · System \(percent(cpu.system))")
        case .memory:
            guard let memory = monitor.memory else { return ("—", .secondary, "") }
            return (Int64(memory.used).formatted(.byteCount(style: .memory)), memoryColor,
                    "of \(Int64(memory.total).formatted(.byteCount(style: .memory)))")
        case .energy:
            guard let watts = monitor.power.system else {
                return ("—", .secondary, monitor.hasRead ? "Not available on this Mac" : "")
            }
            var detail = monitor.history.averagePower.map { String(format: "Avg %.1f W", $0) } ?? ""
            if monitor.power.systemSource == .telemetry {
                // Without the SMC sensor, readings only change once a minute.
                detail += " · updates each minute"
            }
            return (String(format: "%.1f W", watts), .primary, detail)
        }
    }

    private var memoryColor: Color {
        switch monitor.memory?.pressure {
        case .critical: .red
        case .warning: .yellow
        case .normal, nil: .green
        }
    }

    private func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
}

private struct ActivityChart: View {
    let metric: PerformanceMetric
    let history: ActivityHistory
    let memoryColor: Color

    /// One area sample. Gaps in the history start a new series so the graph
    /// doesn't draw across them.
    private struct Sample: Identifiable {
        var id: Int
        var time: Date
        var value: Double
        var series: String
        var color: Color
    }

    var body: some View {
        let end = history.points.last?.time ?? Date()
        let start = end.addingTimeInterval(-ActivityHistory.window)

        Chart(samples) { sample in
            AreaMark(
                x: .value("Time", sample.time),
                y: .value(metric.displayName, sample.value),
                series: .value("Series", sample.series),
                stacking: .standard
            )
            .foregroundStyle(sample.color.opacity(0.6))
        }
        .chartXScale(domain: start...end)
        .chartXAxis(.hidden)
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: yAxisValues) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(metric == .energy ? "\(Int(number)) W" : "\(Int(number))%")
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .chartPlotStyle { $0.clipped() }
        .transaction { $0.animation = nil }
        .accessibilityLabel("\(metric.displayName) over the last 2.5 minutes")
    }

    private var samples: [Sample] {
        let segments = history.segments()
        var result: [Sample] = []
        for (index, point) in history.points.enumerated() {
            let segment = segments[index]
            switch metric {
            case .cpu:
                guard let cpu = point.cpu else { continue }
                // System first so it stacks at the bottom, as in Activity Monitor.
                result.append(Sample(id: result.count, time: point.time, value: cpu.system * 100,
                                     series: "System \(segment)", color: .red))
                result.append(Sample(id: result.count, time: point.time, value: cpu.user * 100,
                                     series: "User \(segment)", color: .blue))
            case .memory:
                guard let memory = point.memory else { continue }
                result.append(Sample(id: result.count, time: point.time, value: memory * 100,
                                     series: "Memory \(segment)", color: memoryColor))
            case .energy:
                guard let power = point.power else { continue }
                result.append(Sample(id: result.count, time: point.time, value: power,
                                     series: "Power \(segment)", color: .orange))
            }
        }
        return result
    }

    private var peakPower: Double {
        history.points.compactMap(\.power).max() ?? 0
    }

    private var yDomain: ClosedRange<Double> {
        metric == .energy ? 0...max((peakPower * 1.2).rounded(.up), 5) : 0...100
    }

    private var yAxisValues: [Double] {
        metric == .energy ? [0, (yDomain.upperBound / 2).rounded(), yDomain.upperBound] : [0, 50, 100]
    }
}
