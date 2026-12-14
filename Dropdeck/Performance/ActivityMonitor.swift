import AppKit

/// The metric shown by Top Processes and Activity. Both cards store it under
/// the same key, so switching one switches the other.
enum PerformanceMetric: String, CaseIterable, Identifiable {
    case cpu, memory, energy

    static let storageKey = "performance.metric"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .energy: "Energy"
        }
    }

    /// Index of the matching tab in Activity Monitor's toolbar.
    var activityMonitorTab: Int {
        switch self {
        case .cpu: 0
        case .memory: 1
        case .energy: 2
        }
    }
}

/// Opens Activity Monitor on the tab matching a metric.
///
/// Activity Monitor isn't scriptable. It reads its tab from the `SelectedTab`
/// preference at launch and writes it back when it quits. So: quit it if it's
/// running (and wait, so it can't overwrite our value), set the preference,
/// then launch it.
enum ActivityMonitor {
    static let bundleID = "com.apple.ActivityMonitor"
    private static let tabKey = "SelectedTab" as CFString

    static func open(_ metric: PerformanceMetric) {
        Task {
            await quitIfRunning()
            CFPreferencesSetAppValue(tabKey, metric.activityMonitorTab as CFNumber, bundleID as CFString)
            CFPreferencesAppSynchronize(bundleID as CFString)

            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        }
    }

    private static func quitIfRunning() async {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard !running.isEmpty else { return }
        running.forEach { $0.terminate() }
        // Give it up to 3 seconds to exit.
        for _ in 0..<60 where running.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }
}
