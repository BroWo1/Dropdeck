import Foundation

// Pure value types and calculations for the Performance Monitor. Nothing here
// touches the system, so it can run off the main thread and be unit tested.

/// One reading of a process's cumulative counters.
nonisolated struct ProcessSample: Equatable, Sendable {
    var pid: pid_t
    /// Executable path, if readable.
    var path: String?
    /// Total CPU time (user + system) in nanoseconds.
    var cpuTime: UInt64
    /// Physical footprint in bytes (Activity Monitor's "Memory" column).
    var footprint: UInt64
    /// Total energy in nanojoules.
    var energy: UInt64
}

/// All readable processes at one moment.
nonisolated struct SampleSet: Sendable {
    /// Monotonic timestamp in nanoseconds.
    var time: UInt64
    var processes: [pid_t: ProcessSample]
}

/// A process's activity between two samples.
nonisolated struct ProcessUsage: Equatable, Sendable {
    var pid: pid_t
    var path: String?
    /// Fraction of one core: 1.0 is 100%.
    var cpu: Double
    var memory: UInt64
    /// Average power in watts.
    var power: Double
}

/// A running app the user knows (a regular, Dock-style app).
nonisolated struct AppInfo: Sendable {
    var pid: pid_t
    var name: String
    /// Path of the .app bundle, without a trailing slash.
    var bundlePath: String
}

/// A row in the list: an app with its helpers, or a lone process.
nonisolated struct UsageGroup: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// `pid` is the app's main process, used for Quit.
        case app(pid: pid_t)
        case process(pid: pid_t)
    }

    var id: String
    var name: String
    var kind: Kind
    var cpu: Double = 0
    var memory: UInt64 = 0
    var power: Double = 0
    var processCount = 0

    var isApp: Bool {
        if case .app = kind { true } else { false }
    }
}

nonisolated enum PerformanceMath {
    /// Activity between two samples. Processes that started in between, or whose
    /// counters went backwards (a reused pid), report zero CPU and power.
    static func usage(from old: SampleSet, to new: SampleSet) -> [ProcessUsage] {
        let elapsed = Double(new.time &- old.time)
        return new.processes.values.map { sample in
            var cpu = 0.0
            var power = 0.0
            if elapsed > 0, let previous = old.processes[sample.pid] {
                if sample.cpuTime >= previous.cpuTime {
                    cpu = Double(sample.cpuTime - previous.cpuTime) / elapsed
                }
                if sample.energy >= previous.energy {
                    // nanojoules per nanosecond is joules per second: watts.
                    power = Double(sample.energy - previous.energy) / elapsed
                }
            }
            return ProcessUsage(pid: sample.pid, path: sample.path, cpu: cpu,
                                memory: sample.footprint, power: power)
        }
    }

    /// Groups processes into apps. A process belongs to an app when it is the
    /// app's main process, or when its executable lives inside the app's bundle
    /// (helpers such as "Google Chrome Helper"). The deepest bundle wins.
    /// Anything else becomes its own row, named after its executable.
    static func group(_ usages: [ProcessUsage], apps: [AppInfo]) -> [UsageGroup] {
        let appsByPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let appsByDepth = apps.sorted { $0.bundlePath.count > $1.bundlePath.count }
        var groups: [String: UsageGroup] = [:]

        for usage in usages {
            let owner = appsByPID[usage.pid] ?? usage.path.flatMap { path in
                appsByDepth.first { path.hasPrefix($0.bundlePath + "/") }
            }

            let key: String
            if let owner {
                key = "app:" + owner.bundlePath
                if groups[key] == nil {
                    groups[key] = UsageGroup(id: key, name: owner.name, kind: .app(pid: owner.pid))
                }
            } else {
                guard let path = usage.path else { continue }
                key = "pid:\(usage.pid)"
                groups[key] = UsageGroup(id: key, name: (path as NSString).lastPathComponent,
                                         kind: .process(pid: usage.pid))
            }

            groups[key]!.cpu += usage.cpu
            groups[key]!.memory += usage.memory
            groups[key]!.power += usage.power
            groups[key]!.processCount += 1
        }
        return Array(groups.values)
    }
}

// MARK: Whole-system CPU load

/// Cumulative CPU ticks for the whole machine, from HOST_CPU_LOAD_INFO.
nonisolated struct CPUTicks: Equatable, Sendable {
    var user: UInt32
    var system: UInt32
    var idle: UInt32
    var nice: UInt32

    /// User and system shares (0...1) of all cores between two readings.
    /// Nice time counts as user. Tick counters are 32-bit and wrap, so the
    /// differences use wrapping subtraction.
    static func breakdown(from old: CPUTicks, to new: CPUTicks) -> CPUBreakdown? {
        let user = Double(new.user &- old.user) + Double(new.nice &- old.nice)
        let system = Double(new.system &- old.system)
        let total = user + system + Double(new.idle &- old.idle)
        guard total > 0 else { return nil }
        return CPUBreakdown(user: user / total, system: system / total)
    }
}

nonisolated struct CPUBreakdown: Equatable, Sendable {
    var user: Double
    var system: Double
    var total: Double { user + system }
}

// MARK: Activity history

/// One whole-system reading for the Activity graph.
nonisolated struct ActivityPoint: Equatable, Sendable {
    var time: Date
    /// Shares of all cores, 0...1.
    var cpu: CPUBreakdown?
    /// Physical memory used as a share of total, 0...1.
    var memory: Double?
    /// Whole-system power in watts.
    var power: Double?
}

/// The last 2.5 minutes of readings. Readings can be missing for a while
/// (App Nap slows timers while the panel is closed), so the graph splits the
/// line into segments at gaps instead of drawing across them.
nonisolated struct ActivityHistory: Equatable, Sendable {
    static let window: TimeInterval = 150
    /// Readings further apart than this start a new segment.
    static let maxGap: TimeInterval = 6

    private(set) var points: [ActivityPoint] = []

    mutating func append(_ point: ActivityPoint) {
        points.append(point)
        // Keep one reading past the left edge so the line reaches it.
        let cutoff = point.time.addingTimeInterval(-Self.window)
        if let firstInside = points.firstIndex(where: { $0.time >= cutoff }), firstInside > 1 {
            points.removeFirst(firstInside - 1)
        }
    }

    /// Mean power over the window, ending at the newest reading. Readings
    /// come every 2 seconds, so a plain mean weights time evenly. Nil
    /// without any power readings in the window.
    var averagePower: Double? {
        guard let newest = points.last?.time else { return nil }
        let cutoff = newest.addingTimeInterval(-Self.window)
        let readings = points.lazy.filter { $0.time >= cutoff }.compactMap(\.power)
        guard !readings.isEmpty else { return nil }
        return readings.reduce(0, +) / Double(readings.count)
    }

    /// A segment number for each point, increasing after every gap.
    func segments() -> [Int] {
        var result: [Int] = []
        result.reserveCapacity(points.count)
        var segment = 0
        for (index, point) in points.enumerated() {
            if index > 0, point.time.timeIntervalSince(points[index - 1].time) > Self.maxGap {
                segment += 1
            }
            result.append(segment)
        }
        return result
    }
}

// MARK: Power sources

/// Power sensors read from the SMC, in watts.
nonisolated struct SMCPower: Equatable, Sendable {
    /// Whole-system power (PSTR).
    var system: Double?
    /// Battery charge or discharge power (PPBR), as a magnitude.
    var battery: Double?
}

/// The power figures the cards show, from the best source available.
nonisolated struct PowerReading: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        /// SMC sensor, refreshed every second.
        case smc
        /// Battery power telemetry, refreshed about once a minute.
        case telemetry
        /// The battery's discharge rate, which equals system power while unplugged.
        case batteryDraw
    }

    var system: Double?
    var systemSource: Source?
    /// Battery charge or discharge rate as a magnitude; nil without a battery.
    var battery: Double?

    /// Prefers the SMC, which updates every second, over the battery's
    /// registry entry, which the driver republishes only about once a minute.
    static func resolve(smc: SMCPower?, battery: BatteryStatus?) -> PowerReading {
        var reading = PowerReading()
        if let system = smc?.system {
            reading.system = system
            reading.systemSource = .smc
        } else if let telemetry = battery?.systemWatts {
            reading.system = telemetry
            reading.systemSource = .telemetry
        } else if let watts = battery?.watts, watts < 0 {
            reading.system = -watts
            reading.systemSource = .batteryDraw
        }
        if let battery {
            reading.battery = smc?.battery ?? battery.watts.map(abs)
        }
        return reading
    }
}
