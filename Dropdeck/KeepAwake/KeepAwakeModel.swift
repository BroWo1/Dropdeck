import Foundation

/// How long Keep Awake stays on. Saved, so the switch reuses the last one.
nonisolated enum KeepAwakeMode: Codable, Hashable, Sendable {
    case indefinitely
    case duration(TimeInterval)
    case untilDownloadsFinish

    static let durations: [TimeInterval] = [15 * 60, 30 * 60, 60 * 60, 2 * 60 * 60, 4 * 60 * 60]

    /// The menu item: "1 Hour", "Until Downloads Finish".
    var menuTitle: String {
        switch self {
        case .indefinitely: "Indefinitely"
        case .duration(let seconds): Self.durationText(seconds).capitalized
        case .untilDownloadsFinish: "Until Downloads Finish"
        }
    }

    /// The card's caption: "For 1 hour", "Until downloads finish".
    var summary: String {
        switch self {
        case .indefinitely: "Indefinitely"
        case .duration(let seconds): "For \(Self.durationText(seconds))"
        case .untilDownloadsFinish: "Until downloads finish"
        }
    }

    /// "15 minutes", "1 hour", "2 hours".
    static func durationText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 || minutes % 60 != 0 {
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        let hours = minutes / 60
        return hours == 1 ? "1 hour" : "\(hours) hours"
    }
}

/// One stretch of keeping awake, from switching on to switching off.
nonisolated struct KeepAwakeSession: Equatable, Sendable {
    var mode: KeepAwakeMode
    var start: Date

    /// When a timed session ends; nil for the other modes.
    var endDate: Date? {
        if case .duration(let seconds) = mode { start.addingTimeInterval(seconds) } else { nil }
    }

    func isExpired(at now: Date) -> Bool {
        endDate.map { now >= $0 } ?? false
    }
}

/// Why Keep Awake switched itself off.
nonisolated enum KeepAwakeEndReason: Equatable, Sendable {
    case timeUp
    case downloadsFinished

    var text: String {
        switch self {
        case .timeUp: "Time's up"
        case .downloadsFinished: "Downloads finished"
        }
    }
}

/// Decides when downloads have finished: no partial files in Downloads and
/// little incoming traffic, both for `quietPeriod`. Partial files keep it on
/// through a stalled download; traffic covers downloads that don't use the
/// Downloads folder, such as the App Store or cloud sync.
nonisolated struct DownloadWatch: Equatable, Sendable {
    static let quietPeriod: TimeInterval = 120
    /// Incoming traffic below this, in bytes per second, counts as quiet.
    /// Background sync and streaming can sit at 200–350 KB/s on a busy Mac,
    /// so the bar is well above that. Browser downloads slower than this
    /// still count through their partial files.
    static let idleRate: Double = 1_000_000

    /// The last time downloads looked active. Starts at the session's start,
    /// so with nothing downloading it ends after one quiet period.
    private(set) var lastActive: Date

    init(start: Date) {
        lastActive = start
    }

    /// Records a reading. A nil rate (traffic not read yet) counts as quiet.
    mutating func record(at now: Date, partialFiles: Int, bytesPerSecond: Double?) {
        if partialFiles > 0 || (bytesPerSecond ?? 0) >= Self.idleRate {
            lastActive = now
        }
    }

    /// When downloads will count as finished if nothing more happens.
    var finishDate: Date { lastActive.addingTimeInterval(Self.quietPeriod) }

    func isFinished(at now: Date) -> Bool { now >= finishDate }
}

/// Partial files that browsers write while downloading.
nonisolated enum PartialDownloads {
    /// Safari (.download), Chromium browsers such as Chrome, Edge, Arc and
    /// Brave (.crdownload), Firefox (.part), Opera (.opdownload).
    static let extensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload"]

    static func isPartial(_ name: String) -> Bool {
        extensions.contains((name as NSString).pathExtension.lowercased())
    }

    /// Partial downloads directly inside `folder`. Zero if it can't be read,
    /// such as when the user declines access to Downloads.
    static func count(in folder: URL) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter(isPartial).count
    }

    static var downloadsFolder: URL? {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    }
}
