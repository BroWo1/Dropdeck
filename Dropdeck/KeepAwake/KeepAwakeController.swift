import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac awake with a power assertion, the mechanism `caffeinate`
/// uses. macOS releases the assertion by itself if Dropdeck quits.
@Observable
final class KeepAwakeController {
    static let shared = KeepAwakeController()

    static let modeKey = "keepAwake.mode"
    static let displayKey = "keepAwake.keepDisplayOn"
    static let checkInterval: TimeInterval = 5

    private(set) var session: KeepAwakeSession?
    /// Why and when the last session switched itself off. Cleared on the next start.
    private(set) var lastEnd: (reason: KeepAwakeEndReason, date: Date)?

    /// The mode the switch starts.
    private(set) var lastMode: KeepAwakeMode {
        didSet { save(lastMode, forKey: Self.modeKey) }
    }

    /// On: the display stays on too. Off: only the system stays awake.
    var keepDisplayOn: Bool {
        didSet {
            defaults.set(keepDisplayOn, forKey: Self.displayKey)
            if session != nil, keepDisplayOn != oldValue { replaceAssertion() }
        }
    }

    // Download mode readings, for the card.
    private(set) var downloadRate: Double?
    private(set) var partialDownloads = 0
    private(set) var downloadWatch: DownloadWatch?

    var isOn: Bool { session != nil }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var assertionID: IOPMAssertionID = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastCounters: (time: Date, bytes: [String: UInt32])?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastMode = defaults.data(forKey: Self.modeKey)
            .flatMap { try? JSONDecoder().decode(KeepAwakeMode.self, from: $0) } ?? .indefinitely
        keepDisplayOn = defaults.object(forKey: Self.displayKey) as? Bool ?? true
    }

    // MARK: Switching

    func start(_ mode: KeepAwakeMode) {
        end(reason: nil)
        let now = Date()
        session = KeepAwakeSession(mode: mode, start: now)
        lastMode = mode
        lastEnd = nil
        if mode == .untilDownloadsFinish {
            downloadWatch = DownloadWatch(start: now)
        }
        replaceAssertion()
        task = Task { [weak self] in await self?.run() }
    }

    func turnOff() {
        end(reason: nil)
    }

    func setOn(_ on: Bool) {
        on ? start(lastMode) : turnOff()
    }

    private func end(reason: KeepAwakeEndReason?) {
        task?.cancel()
        task = nil
        releaseAssertion()
        if session != nil, let reason { lastEnd = (reason, Date()) }
        session = nil
        downloadWatch = nil
        downloadRate = nil
        partialDownloads = 0
        lastCounters = nil
    }

    // MARK: Checking

    private func run() async {
        while !Task.isCancelled, let session {
            let now = Date()
            if session.isExpired(at: now) {
                end(reason: .timeUp)
                return
            }
            if downloadWatch != nil {
                await checkDownloads()
                if Task.isCancelled { return }
                if downloadWatch?.isFinished(at: Date()) == true {
                    end(reason: .downloadsFinished)
                    return
                }
            }
            // Wake right at the end of a timed session rather than up to 5 s late.
            let untilEnd = session.endDate.map { max($0.timeIntervalSince(now), 0.1) } ?? .infinity
            let wait = min(Self.checkInterval, untilEnd)
            try? await Task.sleep(for: .seconds(wait), tolerance: .milliseconds(500))
        }
    }

    private func checkDownloads() async {
        let (partial, counters) = await Task.detached(priority: .utility) {
            (PartialDownloads.downloadsFolder.map(PartialDownloads.count) ?? 0, NetworkCounters.read())
        }.value
        let now = Date()

        var rate: Double?
        if let counters {
            if let last = lastCounters {
                let elapsed = now.timeIntervalSince(last.time)
                if elapsed > 0 {
                    rate = Double(NetworkCounters.bytesReceived(from: last.bytes, to: counters)) / elapsed
                }
            }
            lastCounters = (now, counters)
        }

        partialDownloads = partial
        downloadRate = rate
        downloadWatch?.record(at: now, partialFiles: partial, bytesPerSecond: rate)
    }

    // MARK: Power assertion

    private func replaceAssertion() {
        releaseAssertion()
        guard let session else { return }
        let type = keepDisplayOn ? kIOPMAssertPreventUserIdleDisplaySleep : kIOPMAssertPreventUserIdleSystemSleep
        // The name shows in `pmset -g assertions` and Activity Monitor.
        let name = "Dropdeck Keep Awake: \(session.mode.summary.lowercased())"
        var id: IOPMAssertionID = 0
        if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                       name as CFString, &id) == kIOReturnSuccess {
            assertionID = id
        }
    }

    private func releaseAssertion() {
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    /// Whether a power assertion is currently held, for tests.
    var holdsAssertion: Bool { assertionID != 0 }

    private func save(_ mode: KeepAwakeMode, forKey key: String) {
        if let data = try? JSONEncoder().encode(mode) { defaults.set(data, forKey: key) }
    }
}
