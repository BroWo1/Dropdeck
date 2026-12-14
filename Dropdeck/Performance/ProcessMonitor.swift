import AppKit
import Observation

/// Per-app usage for the Top Processes card. Reading every process is the
/// expensive part, so it runs only while `run()` is awaited, which the card
/// does only while the panel is open and the card is shown.
@Observable
final class ProcessMonitor {
    static let shared = ProcessMonitor()

    /// Apps and lone processes with their usage. Empty until the first sample.
    private(set) var groups: [UsageGroup] = []
    /// False until two samples exist, so CPU and energy rates are meaningful.
    private(set) var hasRates = false
    /// The row asking "Force quit?", if any.
    var pendingForceQuit: UsageGroup.ID?

    @ObservationIgnored private var lastSample: SampleSet?
    @ObservationIgnored private var icons: [String: NSImage] = [:]

    static let tickInterval: Duration = .seconds(2)

    /// Samples until the calling task is cancelled: once at once, again after
    /// one second so rates appear quickly, then every two seconds.
    func run() async {
        lastSample = nil
        hasRates = false
        pendingForceQuit = nil

        await tick()
        try? await Task.sleep(for: .seconds(1))
        while !Task.isCancelled {
            await tick()
            try? await Task.sleep(for: Self.tickInterval)
        }
    }

    func icon(for group: UsageGroup) -> NSImage? {
        guard case .app(let pid) = group.kind else { return nil }
        if let cached = icons[group.id] { return cached }
        let image = NSRunningApplication(processIdentifier: pid)?.icon
        icons[group.id] = image
        return image
    }

    func quit(_ group: UsageGroup, force: Bool) {
        guard case .app(let pid) = group.kind,
              let app = NSRunningApplication(processIdentifier: pid) else { return }
        if force {
            app.forceTerminate()
        } else {
            app.terminate()
        }
        pendingForceQuit = nil
    }

    private func tick() async {
        let sample = await Task.detached(priority: .utility) { ProcessSampler.sample() }.value
        guard !Task.isCancelled else { return }

        let usages: [ProcessUsage]
        if let lastSample {
            usages = PerformanceMath.usage(from: lastSample, to: sample)
            hasRates = true
        } else {
            usages = PerformanceMath.usage(from: sample, to: sample)
        }
        lastSample = sample
        groups = PerformanceMath.group(usages, apps: Self.runningApps())
    }

    private static func runningApps() -> [AppInfo] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let bundleURL = app.bundleURL else { return nil }
            return AppInfo(
                pid: app.processIdentifier,
                name: app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent,
                bundlePath: bundleURL.path(percentEncoded: false).trimmingSuffix("/")
            )
        }
    }
}

private extension String {
    func trimmingSuffix(_ suffix: String) -> String {
        hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
