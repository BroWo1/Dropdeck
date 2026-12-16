import XCTest

final class CustomizationUITests: XCTestCase {
    @MainActor
    func testJoinedPopover() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--test-customization", "--show-panel", "-hasLaunchedDropdeck", "YES",
            "-SUEnableAutomaticChecks", "NO", "-deck.order", "(activity,network,fileTray)",
            "-deck.hidden", "(performance,memoryStatus,thermalStatus,batteryStatus,storageStatus,drives,nextEvent,keepAwake,quickReminder,appBundles)",
        ]
        app.launch()
        defer { app.terminate() }

        let customize = app.buttons["Customize"]
        if !customize.waitForExistence(timeout: 3) {
            if app.statusItems["Dropdeck"].waitForExistence(timeout: 3) {
                app.statusItems["Dropdeck"].click()
            } else {
                app.activate()
                app.typeKey("d", modifierFlags: [.control, .option])
            }
        }
        XCTAssertTrue(customize.waitForExistence(timeout: 5))
        app.buttons["File Tray, pin deck"].click()
        customize.click()

        let add = app.buttons["Add Memory"]
        let network = app.buttons["Hide Network"]
        let done = app.buttons["Done"]
        XCTAssertTrue(add.waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(network.exists)
        XCTAssertGreaterThan(abs(network.frame.midX - add.frame.midX), 250)
        XCTAssertFalse(app.buttons["File Tray, unpin deck"].exists)
        let thermal = app.buttons["Add Thermal"]
        XCTAssertEqual(thermal.frame.minY, add.frame.minY, accuracy: 1)
        XCTAssertEqual(thermal.frame.minX - add.frame.minX, 163, accuracy: 2)

        let files = app.buttons["Files & Drives"]
        let drives = app.buttons["Add Drives"]
        XCTAssertTrue(drives.exists)
        files.click()
        XCTAssertTrue(drives.waitForNonExistence(timeout: 2))
        XCTAssertTrue(add.exists)
        files.click()
        XCTAssertTrue(drives.waitForExistence(timeout: 2))
        XCTAssertTrue(add.exists)

        let search = app.textFields["Search cards"]
        search.click()
        search.typeText("memory")
        XCTAssertFalse(thermal.exists)
        XCTAssertTrue(done.exists)
        add.click()
        let hide = app.buttons["Hide Memory"]
        XCTAssertTrue(hide.waitForExistence(timeout: 3))
        XCTAssertFalse(add.exists)
        app.buttons["Undo"].click()
        XCTAssertTrue(add.waitForExistence(timeout: 3))

        // Drop the filtered preview onto the right side of a stretched half.
        let center = CGVector(dx: 0.5, dy: 0.5)
        add.coordinate(withNormalizedOffset: center).withOffset(CGVector(dx: 55, dy: 32))
            .click(forDuration: 0.3, thenDragTo: network.coordinate(withNormalizedOffset: center)
                .withOffset(CGVector(dx: 240, dy: 35)))
        XCTAssertTrue(hide.waitForExistence(timeout: 3))
        XCTAssertEqual(hide.frame.minY, network.frame.minY, accuracy: 1)
        XCTAssertEqual(hide.frame.minX - network.frame.minX, 163, accuracy: 2)

        // Reorder two very different heights without splitting the paired row.
        let tray = app.buttons["Hide File Tray"]
        let activity = app.buttons["Hide Activity"]
        tray.coordinate(withNormalizedOffset: center).withOffset(CGVector(dx: 75, dy: 50))
            .click(forDuration: 0.3, thenDragTo: activity.coordinate(withNormalizedOffset: center)
                .withOffset(CGVector(dx: 75, dy: 20)))
        XCTAssertLessThan(tray.frame.minY, activity.frame.minY)
        XCTAssertEqual(hide.frame.minY, network.frame.minY, accuracy: 1)
        app.buttons["Undo"].click()
        XCTAssertGreaterThan(tray.frame.minY, network.frame.minY)

        done.click()
        XCTAssertTrue(customize.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["File Tray, pin deck"].exists)
        XCTAssertFalse(search.exists)
        customize.click()
        XCTAssertTrue(hide.waitForExistence(timeout: 3))
        hide.click()
        XCTAssertTrue(add.waitForExistence(timeout: 3))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(customize.waitForExistence(timeout: 3))
        XCTAssertFalse(add.exists)
    }
}
