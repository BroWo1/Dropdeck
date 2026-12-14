import Foundation

/// Bytes received and sent by one network interface since it came up. The
/// system keeps these as 32-bit counters, so differences use wrapping
/// subtraction.
nonisolated struct InterfaceBytes: Equatable, Sendable {
    var received: UInt32
    var sent: UInt32
}

/// Download and upload speed, in bytes per second.
nonisolated struct NetworkRates: Equatable, Sendable {
    var down: Double
    var up: Double
}

nonisolated enum NetworkCounters {
    /// Counters of interfaces that are up, leaving out loopback.
    static func readTraffic() -> [String: InterfaceBytes]? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }

        var counters: [String: InterfaceBytes] = [:]
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  interface.ifa_flags & UInt32(IFF_UP) != 0,
                  interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self)
            else { continue }
            counters[String(cString: interface.ifa_name)] =
                InterfaceBytes(received: data.pointee.ifi_ibytes, sent: data.pointee.ifi_obytes)
        }
        return counters
    }

    /// Received-byte counters only.
    static func read() -> [String: UInt32]? {
        readTraffic()?.mapValues(\.received)
    }

    /// Bytes counted between two readings, over interfaces in both.
    static func bytesReceived(from old: [String: UInt32], to new: [String: UInt32]) -> UInt64 {
        new.reduce(0) { total, item in
            guard let before = old[item.key] else { return total }
            return total + UInt64(item.value &- before)
        }
    }

    /// Speeds between two readings. With `interface` given and present in
    /// both, only it counts: a VPN's tunnel carries the same traffic as the
    /// Wi-Fi or Ethernet under it, so summing both would double it. Without
    /// one, every interface but tunnels counts.
    static func rates(from old: [String: InterfaceBytes], to new: [String: InterfaceBytes],
                      interface: String?, elapsed: TimeInterval) -> NetworkRates? {
        guard elapsed > 0 else { return nil }
        var names = Set(old.keys).intersection(new.keys)
        if let interface, names.contains(interface) {
            names = [interface]
        } else {
            names = names.filter { !isTunnel($0) }
        }
        let pick = { (keyPath: KeyPath<InterfaceBytes, UInt32>) -> Double in
            let before = Dictionary(uniqueKeysWithValues: names.map { ($0, old[$0]![keyPath: keyPath]) })
            let after = Dictionary(uniqueKeysWithValues: names.map { ($0, new[$0]![keyPath: keyPath]) })
            return Double(bytesReceived(from: before, to: after)) / elapsed
        }
        return NetworkRates(down: pick(\.received), up: pick(\.sent))
    }

    static func isTunnel(_ name: String) -> Bool {
        ["utun", "ipsec", "ppp", "gif", "stf"].contains { name.hasPrefix($0) }
    }

    /// "820 B/s", "140 KB/s", "2.3 MB/s".
    static func rateText(_ bytesPerSecond: Double) -> String {
        let bytes = Int64(max(bytesPerSecond, 0).rounded())
        if bytes < 1000 { return "\(bytes) B/s" }
        return bytes.formatted(.byteCount(style: .file)) + "/s"
    }

    /// The first IPv4 address of `interface`, such as "192.168.1.23".
    static func ipv4Address(of interface: String) -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return nil }
        defer { freeifaddrs(head) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            guard String(cString: entry.ifa_name) == interface,
                  let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET)
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        return nil
    }
}
