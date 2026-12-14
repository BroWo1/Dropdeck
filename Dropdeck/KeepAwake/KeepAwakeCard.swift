import SwiftUI

/// Keeps the Mac awake indefinitely, for a set time, or until downloads finish.
struct KeepAwakeCard: DeckCard {
    static let title = "Keep Awake"
    static let symbol = "cup.and.saucer"
    static let size = CardSize.full

    private var controller: KeepAwakeController { .shared }

    var body: some View {
        CardContainer(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 6) {
                // Status and detail on the left, the switch on the right.
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        status
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                        detail
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    Toggle("Keep Awake", isOn: Binding(
                        get: { controller.isOn },
                        set: { controller.setOn($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                ModeMenu()
            }
        }
    }

    /// Off, On, or the time left in a timed session.
    @ViewBuilder
    private var status: some View {
        if let session = controller.session {
            if let end = session.endDate {
                Text(timerInterval: session.start...end, countsDown: true)
                    .accessibilityLabel("On, time left")
            } else {
                Text("On")
            }
        } else {
            Text("Off").foregroundStyle(.secondary)
        }
    }

    /// Download progress while waiting, or why the last session ended.
    @ViewBuilder
    private var detail: some View {
        if let session = controller.session {
            if session.mode == .untilDownloadsFinish, let watch = controller.downloadWatch {
                DownloadDetail(watch: watch, rate: controller.downloadRate, partialFiles: controller.partialDownloads)
            } else if let end = session.endDate {
                Text("Until \(end.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("Until turned off")
            }
        } else if let lastEnd = controller.lastEnd {
            Text("\(lastEnd.reason.text) at \(lastEnd.date.formatted(date: .omitted, time: .shortened))")
        } else {
            Text(controller.keepDisplayOn ? "Display stays on" : "Display can sleep")
        }
    }
}

private struct DownloadDetail: View {
    let watch: DownloadWatch
    let rate: Double?
    let partialFiles: Int

    var body: some View {
        let isActive = partialFiles > 0 || (rate ?? 0) >= DownloadWatch.idleRate
        if isActive {
            let speed = rate.map { Int64($0).formatted(.byteCount(style: .file)) + "/s" } ?? "Downloading"
            Text(partialFiles > 0 ? "\(speed) · \(partialFiles) file\(partialFiles == 1 ? "" : "s")" : speed)
        } else {
            // Quiet: count down to switching off.
            Text("Quiet · off in \(Text(timerInterval: watch.lastActive...watch.finishDate, countsDown: true))")
        }
    }
}

/// Picking a mode starts it straight away.
private struct ModeMenu: View {
    private var controller: KeepAwakeController { .shared }

    var body: some View {
        Menu {
            item(.indefinitely)
            Section("For a Duration") {
                ForEach(KeepAwakeMode.durations, id: \.self) { item(.duration($0)) }
            }
            item(.untilDownloadsFinish)
            Divider()
            Toggle("Keep Display On", isOn: Binding(
                get: { controller.keepDisplayOn },
                set: { controller.keepDisplayOn = $0 }
            ))
            if controller.isOn {
                Divider()
                Button("Turn Off") { controller.turnOff() }
            }
        } label: {
            Label((controller.session?.mode ?? controller.lastMode).summary, systemImage: "timer")
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
        .help("Choose how long to keep your Mac awake")
    }

    /// A checkmarked item; choosing it starts that mode, even if it's already on.
    private func item(_ mode: KeepAwakeMode) -> some View {
        Toggle(mode.menuTitle, isOn: Binding(
            get: { controller.session?.mode == mode },
            set: { _ in controller.start(mode) }
        ))
    }
}
