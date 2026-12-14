import Foundation
import Testing
@testable import Dropdeck

struct KeepAwakeModelTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func modeTitles() {
        #expect(KeepAwakeMode.durations.map { KeepAwakeMode.duration($0).menuTitle }
                == ["15 Minutes", "30 Minutes", "1 Hour", "2 Hours", "4 Hours"])
        #expect(KeepAwakeMode.duration(3600).summary == "For 1 hour")
        #expect(KeepAwakeMode.duration(90 * 60).summary == "For 90 minutes")
        #expect(KeepAwakeMode.untilDownloadsFinish.summary == "Until downloads finish")
    }

    @Test func modeSurvivesSaving() throws {
        for mode in [KeepAwakeMode.indefinitely, .duration(1800), .untilDownloadsFinish] {
            let data = try JSONEncoder().encode(mode)
            #expect(try JSONDecoder().decode(KeepAwakeMode.self, from: data) == mode)
        }
    }

    @Test func timedSessionExpiresAtItsEnd() {
        let session = KeepAwakeSession(mode: .duration(600), start: start)
        #expect(session.endDate == start.addingTimeInterval(600))
        #expect(!session.isExpired(at: start.addingTimeInterval(599)))
        #expect(session.isExpired(at: start.addingTimeInterval(600)))
        #expect(!KeepAwakeSession(mode: .indefinitely, start: start).isExpired(at: .distantFuture))
        #expect(KeepAwakeSession(mode: .untilDownloadsFinish, start: start).endDate == nil)
    }

    @Test func nothingDownloadingFinishesAfterOneQuietPeriod() {
        var watch = DownloadWatch(start: start)
        watch.record(at: start.addingTimeInterval(5), partialFiles: 0, bytesPerSecond: nil)
        watch.record(at: start.addingTimeInterval(60), partialFiles: 0, bytesPerSecond: 1_000)
        #expect(!watch.isFinished(at: start.addingTimeInterval(119)))
        #expect(watch.isFinished(at: start.addingTimeInterval(120)))
    }

    @Test func trafficOrPartialFilesKeepItGoing() {
        var watch = DownloadWatch(start: start)
        watch.record(at: start.addingTimeInterval(100), partialFiles: 0, bytesPerSecond: 2_000_000)
        #expect(watch.finishDate == start.addingTimeInterval(220))
        // A stalled download: no traffic, but its partial file is still there.
        watch.record(at: start.addingTimeInterval(200), partialFiles: 1, bytesPerSecond: 0)
        #expect(!watch.isFinished(at: start.addingTimeInterval(300)))
        #expect(watch.isFinished(at: start.addingTimeInterval(320)))
    }

    @Test func partialFileNames() {
        for name in ["movie.mp4.download", "setup.dmg.crdownload", "a.zip.part", "x.OPDOWNLOAD"] {
            #expect(PartialDownloads.isPartial(name))
        }
        for name in ["movie.mp4", "notes.txt", "download", "part"] {
            #expect(!PartialDownloads.isPartial(name))
        }
    }

    @Test func countsPartialFilesInAFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["a.dmg.crdownload", "b.zip.part", "done.pdf"] {
            FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data())
        }
        #expect(PartialDownloads.count(in: folder) == 2)
        #expect(PartialDownloads.count(in: folder.appendingPathComponent("missing")) == 0)
    }

    @Test func networkBytesWrapAndIgnoreNewInterfaces() {
        let old: [String: UInt32] = ["en0": UInt32.max - 99, "en1": 1_000]
        let new: [String: UInt32] = ["en0": 100, "en1": 1_500, "utun4": 9_999]
        // en0 wrapped: 100 to the top, then 100 more, plus the step through zero.
        #expect(NetworkCounters.bytesReceived(from: old, to: new) == 200 + 500)
    }

    @Test func networkCountersAreReadable() {
        #expect(NetworkCounters.read() != nil)
    }
}

@MainActor
struct KeepAwakeControllerTests {
    let defaults: UserDefaults

    init() {
        let suite = "KeepAwakeControllerTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    @Test func startHoldsAnAssertionAndTurnOffReleasesIt() {
        let controller = KeepAwakeController(defaults: defaults)
        #expect(!controller.isOn)
        controller.start(.duration(1800))
        #expect(controller.isOn)
        #expect(controller.holdsAssertion)
        controller.keepDisplayOn = false
        #expect(controller.holdsAssertion)
        controller.turnOff()
        #expect(!controller.isOn)
        #expect(!controller.holdsAssertion)
        #expect(controller.lastEnd == nil)
    }

    @Test func remembersLastModeAndDisplayChoice() {
        let controller = KeepAwakeController(defaults: defaults)
        controller.keepDisplayOn = false
        controller.start(.untilDownloadsFinish)
        #expect(controller.downloadWatch != nil)
        controller.turnOff()
        let reloaded = KeepAwakeController(defaults: defaults)
        #expect(reloaded.lastMode == .untilDownloadsFinish)
        #expect(!reloaded.keepDisplayOn)
        reloaded.setOn(true)
        #expect(reloaded.session?.mode == .untilDownloadsFinish)
        reloaded.turnOff()
    }

    @Test func timedSessionEndsItself() async throws {
        let controller = KeepAwakeController(defaults: defaults)
        controller.start(.duration(0.3))
        try await Task.sleep(for: .seconds(1))
        #expect(!controller.isOn)
        #expect(!controller.holdsAssertion)
        #expect(controller.lastEnd?.reason == .timeUp)
    }
}
