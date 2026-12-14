import AppKit
import Network

/// How the Mac is connected, from the system's current network path.
nonisolated struct ConnectionInfo: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case wifi, ethernet, cellular, other, offline

        var title: String {
            switch self {
            case .wifi: "Wi-Fi"
            case .ethernet: "Ethernet"
            case .cellular: "Cellular"
            case .other: "Connected"
            case .offline: "Offline"
            }
        }
    }

    var kind: Kind
    /// Traffic goes through a VPN tunnel.
    var isVPN = false
    /// The Wi-Fi or Ethernet interface underneath, such as "en0".
    var physicalInterface: String?

    var title: String { isVPN && kind != .offline ? "\(kind.title) · VPN" : kind.title }

    init(kind: Kind, isVPN: Bool = false, physicalInterface: String? = nil) {
        self.kind = kind
        self.isVPN = isVPN
        self.physicalInterface = physicalInterface
    }

    init(_ path: NWPath) {
        let physical = path.availableInterfaces.first { [.wifi, .wiredEthernet, .cellular].contains($0.type) }
        let kind: Kind = if path.status != .satisfied {
            .offline
        } else if path.usesInterfaceType(.wifi) {
            .wifi
        } else if path.usesInterfaceType(.wiredEthernet) {
            .ethernet
        } else if path.usesInterfaceType(.cellular) {
            .cellular
        } else {
            switch physical?.type {
            case .wifi?: .wifi
            case .wiredEthernet?: .ethernet
            case .cellular?: .cellular
            default: .other
            }
        }
        self.init(
            kind: kind,
            isVPN: path.availableInterfaces.first.map { NetworkCounters.isTunnel($0.name) } ?? false,
            physicalInterface: physical?.name
        )
    }
}

/// Live download and upload speed, read while the panel is open.
@Observable
final class NetworkMonitor {
    static let shared = NetworkMonitor()
    static let interval: Duration = .seconds(2)

    private(set) var connection: ConnectionInfo?
    private(set) var rates: NetworkRates?
    private(set) var ipAddress: String?

    @ObservationIgnored private let pathMonitor = NWPathMonitor()
    @ObservationIgnored private var last: (time: Date, counters: [String: InterfaceBytes])?

    init() {
        pathMonitor.pathUpdateHandler = { path in
            let info = ConnectionInfo(path)
            Task { @MainActor in NetworkMonitor.shared.apply(info) }
        }
        pathMonitor.start(queue: DispatchQueue(label: "Dropdeck.NetworkPath", qos: .utility))
    }

    private func apply(_ info: ConnectionInfo) {
        if info.physicalInterface != connection?.physicalInterface {
            // A different interface has unrelated counters.
            last = nil
            rates = nil
        }
        connection = info
        ipAddress = info.physicalInterface.flatMap(NetworkCounters.ipv4Address)
    }

    /// Samples until cancelled. The card runs this while the panel is open.
    func run() async {
        last = nil
        while !Task.isCancelled {
            sample()
            try? await Task.sleep(for: Self.interval, tolerance: .milliseconds(300))
        }
    }

    private func sample() {
        guard let counters = NetworkCounters.readTraffic() else { return }
        let now = Date()
        if let last {
            rates = NetworkCounters.rates(from: last.counters, to: counters,
                                          interface: connection?.physicalInterface,
                                          elapsed: now.timeIntervalSince(last.time))
        }
        last = (now, counters)
        if let interface = connection?.physicalInterface {
            ipAddress = NetworkCounters.ipv4Address(of: interface)
        }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
