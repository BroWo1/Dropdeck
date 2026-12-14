import Foundation
import Testing
@testable import Dropdeck

struct PerformanceMathTests {
    func sample(_ pid: pid_t, path: String?, cpu: UInt64 = 0, memory: UInt64 = 0, energy: UInt64 = 0) -> ProcessSample {
        ProcessSample(pid: pid, path: path, cpuTime: cpu, footprint: memory, energy: energy)
    }

    func set(_ time: UInt64, _ samples: ProcessSample...) -> SampleSet {
        SampleSet(time: time, processes: Dictionary(uniqueKeysWithValues: samples.map { ($0.pid, $0) }))
    }

    @Test func cpuAndPowerAreRatesOverElapsedTime() {
        // 2 s apart: 1 s of CPU is 50% of a core; 3 J is 1.5 W.
        let old = set(1_000_000_000, sample(10, path: "/bin/a", cpu: 5_000_000_000, energy: 1_000_000_000))
        let new = set(3_000_000_000, sample(10, path: "/bin/a", cpu: 6_000_000_000, memory: 42, energy: 4_000_000_000))
        let usage = PerformanceMath.usage(from: old, to: new)
        #expect(usage == [ProcessUsage(pid: 10, path: "/bin/a", cpu: 0.5, memory: 42, power: 1.5)])
    }

    @Test func newOrReusedPIDsReportNoRate() {
        let old = set(0, sample(10, path: "/bin/a", cpu: 9_000, energy: 9_000))
        let new = set(1_000_000_000,
                      sample(10, path: "/bin/b", cpu: 10, energy: 10),   // counters went backwards
                      sample(11, path: "/bin/c", cpu: 500_000_000))      // started in between
        let usage = PerformanceMath.usage(from: old, to: new).sorted { $0.pid < $1.pid }
        #expect(usage.map(\.cpu) == [0, 0])
        #expect(usage.map(\.power) == [0, 0])
    }

    @Test func helpersAreCountedTowardTheirApp() {
        let apps = [AppInfo(pid: 100, name: "Chrome", bundlePath: "/Applications/Google Chrome.app")]
        let usages = [
            ProcessUsage(pid: 100, path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", cpu: 0.1, memory: 100, power: 1),
            ProcessUsage(pid: 101, path: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper", cpu: 0.2, memory: 50, power: 2),
            ProcessUsage(pid: 200, path: "/usr/local/bin/node", cpu: 0.3, memory: 10, power: 0),
        ]
        let groups = PerformanceMath.group(usages, apps: apps).sorted { $0.name < $1.name }

        #expect(groups.count == 2)
        let chrome = groups[0]
        #expect(chrome.name == "Chrome")
        #expect(chrome.kind == .app(pid: 100))
        #expect(abs(chrome.cpu - 0.3) < 1e-9)
        #expect(chrome.memory == 150)
        #expect(chrome.power == 3)
        #expect(chrome.processCount == 2)

        #expect(groups[1].name == "node")
        #expect(groups[1].kind == .process(pid: 200))
    }

    @Test func deepestBundleWinsAndPrefixNeedsPathBoundary() {
        let apps = [
            AppInfo(pid: 1, name: "Outer", bundlePath: "/Applications/Outer.app"),
            AppInfo(pid: 2, name: "Inner", bundlePath: "/Applications/Outer.app/Contents/Inner.app"),
            AppInfo(pid: 3, name: "Note", bundlePath: "/Applications/Note.app"),
        ]
        let usages = [
            ProcessUsage(pid: 50, path: "/Applications/Outer.app/Contents/Inner.app/Contents/MacOS/x", cpu: 0, memory: 1, power: 0),
            // "Notes.app" must not match the "Note.app" bundle.
            ProcessUsage(pid: 51, path: "/Applications/Notes.app/Contents/MacOS/Notes", cpu: 0, memory: 1, power: 0),
        ]
        let names = Set(PerformanceMath.group(usages, apps: apps).map(\.name))
        #expect(names == ["Inner", "Notes"])
    }

    @Test func processesWithoutPathOrAppAreSkipped() {
        let usages = [ProcessUsage(pid: 9, path: nil, cpu: 1, memory: 1, power: 1)]
        #expect(PerformanceMath.group(usages, apps: []).isEmpty)
    }

    @Test func cpuLoadHandlesWrappingCounters() {
        let old = CPUTicks(user: UInt32.max - 9, system: 0, idle: 0, nice: 0)
        let new = CPUTicks(user: 10, system: 0, idle: 20, nice: 0)
        // 20 busy ticks (wrapped) and 20 idle ticks.
        #expect(CPUTicks.breakdown(from: old, to: new)?.total == 0.5)
        #expect(CPUTicks.breakdown(from: new, to: new) == nil)
    }

    @Test func cpuBreakdownCountsNiceAsUser() {
        let old = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        let new = CPUTicks(user: 10, system: 20, idle: 60, nice: 10)
        #expect(CPUTicks.breakdown(from: old, to: new) == CPUBreakdown(user: 0.2, system: 0.2))
    }
}

struct ActivityHistoryTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    func point(at seconds: TimeInterval) -> ActivityPoint {
        ActivityPoint(time: start.addingTimeInterval(seconds), memory: 0.5)
    }

    @Test func averagePowerCoversOnlyTheWindow() {
        var history = ActivityHistory()
        #expect(history.averagePower == nil)
        // 100 W just before the window (kept for the graph's left edge, but
        // not averaged), then 10 W and 20 W inside it, and one reading with
        // no power, which is skipped.
        history.append(ActivityPoint(time: start, power: 100))
        history.append(ActivityPoint(time: start.addingTimeInterval(151), power: 10))
        history.append(ActivityPoint(time: start.addingTimeInterval(152), power: nil))
        history.append(ActivityPoint(time: start.addingTimeInterval(153), power: 20))
        #expect(history.points.count == 4)
        #expect(history.averagePower == 15)
    }

    @Test func keepsTheWindowPlusOneEarlierPoint() {
        var history = ActivityHistory()
        for second in stride(from: 0.0, through: 300, by: 2) {
            history.append(point(at: second))
        }
        let times = history.points.map { $0.time.timeIntervalSince(start) }
        // Window is 150 s back from 300 s; one point before 150 is kept so the
        // line reaches the left edge.
        #expect(times.first == 148)
        #expect(times.last == 300)
        #expect(history.points.count == 77)
    }

    @Test func gapsStartNewSegments() {
        var history = ActivityHistory()
        for second in [0.0, 2, 4, 20, 22, 40] {
            history.append(point(at: second))
        }
        #expect(history.segments() == [0, 0, 0, 1, 1, 2])
    }
}

struct PowerReadingTests {
    func battery(watts: Double?, systemWatts: Double?) -> BatteryStatus {
        BatteryStatus(charge: 0.5, isCharging: false, isOnAC: false, watts: watts, systemWatts: systemWatts)
    }

    @Test func prefersSMCOverBatteryRegistry() {
        let reading = PowerReading.resolve(smc: SMCPower(system: 7.2, battery: 6.1),
                                           battery: battery(watts: -5, systemWatts: 9.5))
        #expect(reading == PowerReading(system: 7.2, systemSource: .smc, battery: 6.1))
    }

    @Test func fallsBackToTelemetryThenDischargeRate() {
        #expect(PowerReading.resolve(smc: nil, battery: battery(watts: -5, systemWatts: 9.5))
                == PowerReading(system: 9.5, systemSource: .telemetry, battery: 5))
        #expect(PowerReading.resolve(smc: nil, battery: battery(watts: -5.5, systemWatts: nil))
                == PowerReading(system: 5.5, systemSource: .batteryDraw, battery: 5.5))
        // While charging, battery power isn't the system's draw.
        #expect(PowerReading.resolve(smc: nil, battery: battery(watts: 30, systemWatts: nil)).system == nil)
    }

    @Test func desktopHasSystemPowerButNoBatteryPower() {
        let reading = PowerReading.resolve(smc: SMCPower(system: 40, battery: nil), battery: nil)
        #expect(reading == PowerReading(system: 40, systemSource: .smc, battery: nil))
    }

    @Test func fourCharCodesAreBigEndianLetters() {
        #expect(SMC.fourCharCode("PSTR") == 0x5053_5452)
        #expect(SMC.fourCharCode("flt ") == 0x666C_7420)
        #expect(SMC.fourCharCode("TOOLONG") == nil)
    }
}

struct ActivityMonitorTests {
    @Test func metricsMapToActivityMonitorTabs() {
        #expect(PerformanceMetric.allCases.map(\.activityMonitorTab) == [0, 1, 2])
    }
}

/// Sanity checks against the live system; they only assert what holds on any Mac.
struct SystemReaderTests {
    @Test func samplerSeesThisProcess() {
        let sample = ProcessSampler.sample()
        let me = sample.processes[getpid()]
        #expect(me != nil)
        #expect((me?.footprint ?? 0) > 0)
        #expect(sample.processes.count > 10)
    }

    @Test func cpuTimeIsInNanoseconds() {
        // Burn ~200 ms of CPU and check the counter moved by a plausible amount.
        // If ticks were not converted, Apple Silicon would read ~41× too low.
        let before = ProcessSampler.sample().processes[getpid()]!.cpuTime
        let start = Date()
        var x = 0.0
        while Date().timeIntervalSince(start) < 0.2 { x += sin(x) }
        let after = ProcessSampler.sample().processes[getpid()]!.cpuTime
        let burned = Double(after - before) / 1e9
        #expect(burned > 0.1 && burned < 1.0, "burned \(burned) s, x=\(x)")
    }

    @Test func smcSystemPowerIsPlausibleWhenPresent() {
        // Not every Mac has these keys, so only check values that are read.
        guard let power = SystemReaders.smcPower() else { return }
        if let system = power.system { #expect(system > 0 && system < 500) }
        if let battery = power.battery { #expect(battery >= 0 && battery < 300) }
    }

    @Test func memoryReadingIsPlausible() throws {
        let memory = try #require(SystemReaders.memory())
        #expect(memory.total == ProcessInfo.processInfo.physicalMemory)
        #expect(memory.used > 0 && memory.used <= memory.total)
    }
}
