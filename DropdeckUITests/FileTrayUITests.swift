import AppKit
import XCTest

final class FileTrayUITests: XCTestCase {
    /// Exercise real file drags. Finder only sees a fresh temporary folder.
    @MainActor
    func testFinderRoundTrip() throws {
        continueAfterFailure = false
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("Tray-\(UUID().uuidString)")
        let destination = folder.appendingPathComponent("Destination")
        let original = folder.appendingPathComponent("TraySample.txt")
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let content = Data("File Tray test".utf8)
        try content.write(to: original)
        NSWorkspace.shared.activateFileViewerSelecting([original])
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let window = finder.windows[folder.lastPathComponent]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        let source = window.descendants(matching: .any)
            .matching(NSPredicate(format: "value BEGINSWITH %@ OR label BEGINSWITH %@", "TraySample", "TraySample"))
            .firstMatch
        let target = window.descendants(matching: .any)
            .matching(NSPredicate(format: "value == %@ OR label == %@", "Destination", "Destination"))
            .firstMatch
        XCTAssertTrue(source.exists && target.exists)

        let app = XCUIApplication()
        app.launchArguments = [
            "-hasLaunchedDropdeck", "YES", "-SUEnableAutomaticChecks", "NO",
            "-deck.order", "(fileTray)", "-deck.showCustomizeHint", "NO",
            "-deck.hidden", "(performance,activity,memoryStatus,thermalStatus,batteryStatus,storageStatus,network,drives,nextEvent,keepAwake,quickReminder,appBundles)",
        ]
        app.launch()
        defer { app.terminate() }
        app.statusItems["Dropdeck"].click()
        let pin = app.buttons["File Tray, pin deck"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5), app.debugDescription.split(separator: "\n")
            .filter { $0.contains("Button,") || $0.contains("Window,") || $0.contains("Popover,") }.joined(separator: "\n"))
        pin.click()
        let well = app.buttons["Unpin deck"]
        XCTAssertTrue(well.waitForExistence(timeout: 2))
        finder.activate()
        XCTAssertTrue(well.exists)
        source.click(forDuration: 0.25, thenDragTo: well)
        let file = app.descendants(matching: .any)["TraySample.txt"]
        XCTAssertTrue(file.waitForExistence(timeout: 5))
        file.click(forDuration: 0.25, thenDragTo: target)
        XCTAssertTrue(well.waitForExistence(timeout: 5))
        let copy = destination.appendingPathComponent(original.lastPathComponent)
        let copied = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            manager.fileExists(atPath: copy.path)
        }, object: nil)
        wait(for: [copied], timeout: 5)
        XCTAssertEqual(try Data(contentsOf: copy), content)
        XCTAssertEqual(try Data(contentsOf: original), content)
    }
}
