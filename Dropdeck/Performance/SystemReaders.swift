import Darwin
import Foundation
import IOKit
import IOKit.ps

// Reads raw numbers from the system. All public APIs; none needs a
// permission prompt. Every function is synchronous and may be called off
// the main thread.

nonisolated enum ProcessSampler {
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(info.denom))
    }()

    /// Mach ticks to nanoseconds. On Apple Silicon `ri_user_time` and
    /// `ri_system_time` are in ticks (24 MHz), not nanoseconds.
    private static func nanoseconds(fromTicks ticks: UInt64) -> UInt64 {
        timebase.numer == timebase.denom ? ticks : ticks / timebase.denom * timebase.numer
    }

    /// Counters for every process this user can read. Root-owned processes
    /// (WindowServer, kernel_task…) refuse `proc_pid_rusage` and are skipped.
    static func sample() -> SampleSet {
        let estimate = proc_listallpids(nil, 0)
        var pids = [pid_t](repeating: 0, count: Int(max(estimate, 0)) + 64)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }

        var processes: [pid_t: ProcessSample] = [:]
        processes.reserveCapacity(Int(max(count, 0)))
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)

        for pid in pids.prefix(Int(max(count, 0))) where pid > 0 {
            var info = rusage_info_v6()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
                }
            }
            guard status == 0 else { continue }

            let length = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
            let path = length > 0 ? String(cString: pathBuffer) : nil

            processes[pid] = ProcessSample(
                pid: pid,
                path: path,
                cpuTime: nanoseconds(fromTicks: info.ri_user_time + info.ri_system_time),
                footprint: info.ri_phys_footprint,
                energy: info.ri_energy_nj
            )
        }
        return SampleSet(time: clock_gettime_nsec_np(CLOCK_UPTIME_RAW), processes: processes)
    }
}

// MARK: Memory

nonisolated struct MemoryStatus: Equatable, Sendable {
    enum Pressure: Sendable { case normal, warning, critical }

    var pressure: Pressure
    /// App memory + wired + compressed, as Activity Monitor counts "Memory Used".
    var used: UInt64
    var total: UInt64
    var swapUsed: UInt64
}

nonisolated enum SystemReaders {
    private static let host = mach_host_self()

    static func memory() -> MemoryStatus? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let pageSize = UInt64(vm_kernel_page_size)
        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let appMemory = (internalPages > purgeable ? internalPages - purgeable : 0) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize

        // 1 normal, 2 warning, 4 critical.
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        let pressure: MemoryStatus.Pressure = switch level {
        case 4: .critical
        case 2: .warning
        default: .normal
        }

        var swap = xsw_usage()
        size = MemoryLayout<xsw_usage>.size
        sysctlbyname("vm.swapusage", &swap, &size, nil, 0)

        return MemoryStatus(
            pressure: pressure,
            used: appMemory + wired + compressed,
            total: ProcessInfo.processInfo.physicalMemory,
            swapUsed: swap.xsu_used
        )
    }

    // MARK: CPU load

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks // (user, system, idle, nice)
        return CPUTicks(user: ticks.0, system: ticks.1, idle: ticks.2, nice: ticks.3)
    }

    // MARK: Battery

    static func battery() -> BatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }

            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(description[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let minutes = description[kIOPSTimeToEmptyKey] as? Int ?? -1
            var status = BatteryStatus(
                charge: Double(current) / Double(maximum),
                isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                isOnAC: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                minutesRemaining: minutes > 0 ? minutes : nil
            )
            readSmartBattery(into: &status)
            return status
        }
        return nil
    }

    /// Health, battery power and whole-system power from the battery's
    /// registry entry.
    private static func readSmartBattery(into status: inout BatteryStatus) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any]
        else { return }

        // Some keys sit at the top level, others only inside "BatteryData",
        // depending on the Mac.
        let nested = dictionary["BatteryData"] as? [String: Any] ?? [:]
        func number(_ key: String) -> Int64? {
            // IOKit stores these as unsigned 64-bit; int64Value recovers
            // negative values such as Amperage while discharging.
            ((dictionary[key] ?? nested[key]) as? NSNumber)?.int64Value
        }

        // Matches "Maximum Capacity" in System Settings.
        if let design = number("DesignCapacity"), design > 0,
           let capacity = number("NominalChargeCapacity") ?? number("AppleRawMaxCapacity"), capacity > 0 {
            status.health = min(Double(capacity) / Double(design), 1)
        }
        status.cycleCount = number("CycleCount").map(Int.init)
        if let milliamps = number("Amperage"), let millivolts = number("Voltage") {
            // Negative while discharging.
            status.watts = Double(milliamps) * Double(millivolts) / 1_000_000
        }
        // Undocumented: the whole machine's power draw in milliwatts, on
        // battery or on power. Present on recent Apple silicon laptops.
        if let telemetry = dictionary["PowerTelemetryData"] as? [String: Any],
           let milliwatts = (telemetry["SystemLoad"] as? NSNumber)?.int64Value, milliwatts > 0 {
            status.systemWatts = Double(milliwatts) / 1000
        }
    }

    // MARK: SMC power

    /// Whole-system power (PSTR) and battery power (PPBR) from the SMC,
    /// refreshed every second. Nil where the SMC or the keys are missing.
    static func smcPower() -> SMCPower? {
        guard let smc = SMC.shared else { return nil }
        // A running Mac never draws 0 W, so treat 0 as "no reading".
        let system = smc.readFloat("PSTR").map(Double.init).flatMap { $0 > 0 ? $0 : nil }
        let battery = smc.readFloat("PPBR").map { Double(abs($0)) }
        guard system != nil || battery != nil else { return nil }
        return SMCPower(system: system, battery: battery)
    }

    // MARK: Storage

    /// Free and total bytes on the startup volume. Can take tens of
    /// milliseconds because the system computes purgeable space.
    static func storage() -> (available: Int64, total: Int64)? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity
        else { return nil }
        return (available, Int64(total))
    }
}

nonisolated struct BatteryStatus: Equatable, Sendable {
    /// 0...1
    var charge: Double
    var isCharging: Bool
    var isOnAC: Bool
    var minutesRemaining: Int?
    /// Maximum capacity relative to design capacity, 0...1.
    var health: Double?
    var cycleCount: Int?
    /// Battery power: positive while charging, negative while discharging.
    var watts: Double?
    /// Whole-system power from the power telemetry, if the Mac reports it.
    /// Republished only about once a minute; see `PowerReading`.
    var systemWatts: Double?
}
