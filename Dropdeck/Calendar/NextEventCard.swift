import SwiftUI

/// A countdown to the next event today, or the time left in the current one.
struct NextEventCard: DeckCard {
    static let title = "Next Event"
    static let symbol = "calendar"
    static let size = CardSize.half

    private var model: CalendarModel { .shared }
    private var panel: PanelState { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 2) {
                switch model.access {
                case .granted:
                    // Redrawn on each minute boundary, when event times change over.
                    TimelineView(.everyMinute) { context in
                        EventLines(next: NextEvent.pick(from: model.events, at: context.date), now: context.date)
                    }
                case .notDetermined:
                    status("Not connected", color: .secondary)
                    Button("Connect Calendar") { Task { await model.requestAccess() } }
                        .buttonStyle(.link)
                        .font(.caption)
                case .denied:
                    status("No access", color: .secondary)
                    Button("Open Privacy Settings") { CalendarModel.openPrivacySettings() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            }
        }
        // Today's events are reread each time the panel opens.
        .task(id: panel.isOpen) {
            if panel.isOpen { model.refresh() }
        }
    }

    private func status(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

private struct EventLines: View {
    let next: NextEvent
    let now: Date

    var body: some View {
        // An explicit leading stack: TimelineView would otherwise stack its
        // lines centered.
        VStack(alignment: .leading, spacing: 2) {
            switch next {
            case .upcoming(let event):
                let remaining = event.start.timeIntervalSince(now)
                headline("in \(Countdown.text(remaining))", color: remaining <= 5 * 60 ? .orange : .primary)
                caption(event.title, time: event.start)
            case .inProgress(let event):
                headline("\(Countdown.text(event.end.timeIntervalSince(now))) left", color: .green)
                caption(event.title, time: event.end, prefix: "until ")
            case .none:
                headline("Free", color: .secondary)
                Text("No more events today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func headline(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .foregroundStyle(color)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// The title truncates; the time always shows in full.
    private func caption(_ title: String, time: Date, prefix: String = "") -> some View {
        HStack(spacing: 0) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(" · \(prefix)\(time.formatted(date: .omitted, time: .shortened))")
                .fixedSize()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }
}
