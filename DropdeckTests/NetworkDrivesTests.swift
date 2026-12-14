import Foundation
import Testing
@testable import Dropdeck

struct NetworkRatesTests {
    let old: [String: InterfaceBytes] = [
        "en0": InterfaceBytes(received: 1_000, sent: 500),
        "utun3": InterfaceBytes(received: 1_000, sent: 500),
        "en5": InterfaceBytes(received: 0, sent: 0),
    ]
    let new: [String: InterfaceBytes] = [
        "en0": InterfaceBytes(received: 5_000, sent: 1_500),
        "utun3": InterfaceBytes(received: 4_900, sent: 1_400),
        "en5": InterfaceBytes(received: 2_000, sent: 0),
        "en9": InterfaceBytes(received: 99_999, sent: 99_999),
    ]

    @Test func countsOnlyThePhysicalInterfaceWhenKnown() {
        // The VPN tunnel repeats en0's traffic; counting both would double it.
        let rates = NetworkCounters.rates(from: old, to: new, interface: "en0", elapsed: 2)
        #expect(rates == NetworkRates(down: 2_000, up: 500))
    }

    @Test func withoutAnInterfaceSkipsTunnelsAndNewInterfaces() {
        let rates = NetworkCounters.rates(from: old, to: new, interface: nil, elapsed: 2)
        #expect(rates == NetworkRates(down: 3_000, up: 500))
    }

    @Test func wrappedCountersAndZeroElapsed() {
        let before = ["en0": InterfaceBytes(received: .max - 9, sent: .max)]
        let after = ["en0": InterfaceBytes(received: 10, sent: 0)]
        #expect(NetworkCounters.rates(from: before, to: after, interface: "en0", elapsed: 1) == NetworkRates(down: 20, up: 1))
        #expect(NetworkCounters.rates(from: before, to: after, interface: "en0", elapsed: 0) == nil)
    }

    @Test func rateText() {
        #expect(NetworkCounters.rateText(820) == "820 B/s")
        #expect(NetworkCounters.rateText(-5) == "0 B/s")
        #expect(NetworkCounters.rateText(140_000).lowercased().hasSuffix("kb/s"))
        #expect(NetworkCounters.rateText(2_300_000).hasPrefix("2.3"))
    }

    @Test func connectionTitles() {
        #expect(ConnectionInfo(kind: .wifi).title == "Wi-Fi")
        #expect(ConnectionInfo(kind: .ethernet, isVPN: true).title == "Ethernet · VPN")
        #expect(ConnectionInfo(kind: .offline, isVPN: true).title == "Offline")
    }

    @Test func liveCountersAndLoopbackLeftOut() throws {
        let counters = try #require(NetworkCounters.readTraffic())
        #expect(counters["lo0"] == nil)
        #expect(NetworkCounters.ipv4Address(of: "lo0") == "127.0.0.1")
    }
}

struct DriveTests {
    @Test func whichVolumesAreListed() {
        #expect(DriveInfo.isListed(ejectable: true, removable: false, local: true, path: "/Volumes/Backup"))
        #expect(DriveInfo.isListed(ejectable: false, removable: true, local: true, path: "/Volumes/SD"))
        #expect(DriveInfo.isListed(ejectable: false, removable: false, local: false, path: "/Volumes/Share"))
        #expect(!DriveInfo.isListed(ejectable: false, removable: false, local: true, path: "/Volumes/Data"))
        #expect(!DriveInfo.isListed(ejectable: true, removable: true, local: true, path: "/"))
    }

    @Test func summary() {
        let drives = ["Backup", "Photos", "Card"].map { DriveInfo(url: URL(fileURLWithPath: "/Volumes/\($0)"), name: $0) }
        #expect(DriveInfo.summary(Array(drives.prefix(1))) == "Backup")
        #expect(DriveInfo.summary(Array(drives.prefix(2))) == "Backup, Photos")
        #expect(DriveInfo.summary(drives) == "Backup, Photos +1")
    }

    @Test func scanSkipsTheStartupDisk() {
        #expect(!DriveInfo.scan().contains { $0.url.path == "/" })
    }
}
