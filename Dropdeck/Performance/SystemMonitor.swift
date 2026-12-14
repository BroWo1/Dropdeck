import Foundation
import Observation

/// Whole-system readings for the Activity graph and the status cards.
///
/// Runs from launch so the graph already has history when the panel opens.
/// Each reading is a handful of cheap calls (no per-process work), every two
/// seconds. Storage is slower to read, so it's only refreshed while the panel
/// is open, at most every 30 seconds.
@Observable
final class SystemMonitor {
    static let shared = SystemMonitor()

    private(set) var history = ActivityHistory()
    private(set) var cpu: CPUBreakdown?
    private(set) var memory: MemoryStatus?
    private(set) var battery: BatteryStatus?
    /// Whole-system and battery power, from the SMC where available.
    private(set) var power = PowerReading()
    /// False until the first reading, so cards can tell "not read yet" from "no battery".
    private(set) var hasRead = false
    private(set) var thermalState = ProcessInfo.processInfo.thermalState
    private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    private(set) var storage: StorageStatus?

    struct StorageStatus: Equatable {
        var available: Int64
        var total: Int64
    }

    static let interval: Duration = .seconds(2)
    static let storageInterval: TimeInterval = 30

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var lastTicks: CPUTicks?
    @ObservationIgnored private var lastStorageRead = Date.distantPast

    func start() {
        guard task == nil else { return }
        task = Task {
            while !Task.isCancelled {
                await tick()
                // The tolerance lets macOS batch our wakeups with others.
                try? await Task.sleep(for: Self.interval, tolerance: .milliseconds(500))
            }
        }
    }

    private func tick() async {
        let readStorage = PanelState.shared.isOpen
            && Date().timeIntervalSince(lastStorageRead) >= Self.storageInterval
        let reading = await Task.detached(priority: .utility) {
            Reading(
                ticks: SystemReaders.cpuTicks(),
                memory: SystemReaders.memory(),
                battery: SystemReaders.battery(),
                smc: SystemReaders.smcPower(),
                storage: readStorage ? SystemReaders.storage() : nil
            )
        }.value

        if let ticks = reading.ticks {
            cpu = lastTicks.flatMap { CPUTicks.breakdown(from: $0, to: ticks) }
            lastTicks = ticks
        }
        memory = reading.memory
        battery = reading.battery
        power = PowerReading.resolve(smc: reading.smc, battery: reading.battery)
        hasRead = true
        thermalState = ProcessInfo.processInfo.thermalState
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        if let disk = reading.storage {
            lastStorageRead = Date()
            storage = StorageStatus(available: disk.available, total: disk.total)
        }

        history.append(ActivityPoint(
            time: Date(),
            cpu: cpu,
            memory: reading.memory.map { Double($0.used) / Double(max($0.total, 1)) },
            power: power.system
        ))
    }

    private struct Reading: Sendable {
        var ticks: CPUTicks?
        var memory: MemoryStatus?
        var battery: BatteryStatus?
        var smc: SMCPower?
        var storage: (available: Int64, total: Int64)?
    }
}
