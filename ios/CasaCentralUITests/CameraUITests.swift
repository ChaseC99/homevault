import XCTest

@MainActor
final class CameraUITests: XCTestCase {
    private let app = XCUIApplication()

    private func openCamera() {
        continueAfterFailure = false
        app.launchArguments = ["-testInventory", "-longRoom"]
        app.launch()
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 8))
        kitchen.tap()
        tap("Add Items")
        XCTAssertTrue(app.buttons["Take photo"].waitForExistence(timeout: 5))
    }

    private func tap(_ label: String) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(
            (button.exists && button.isHittable) || button.wait(for: \.isHittable, toEqual: true, timeout: 5),
            app.debugDescription)
        button.tap()
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func assertFullScreen(_ finder: XCUIElement) {
        let screen = app.frame
        let preview = finder.frame
        XCTAssertEqual(preview.minX, screen.minX, accuracy: 1)
        XCTAssertEqual(preview.minY, screen.minY, accuracy: 1)
        XCTAssertEqual(preview.maxX, screen.maxX, accuracy: 1)
        XCTAssertEqual(preview.maxY, screen.maxY, accuracy: 1)
    }

    func testFilmstripAndSwipeReview() {
        openCamera()
        let shutter = app.buttons["Take photo"]
        let initial = shutter.frame
        XCTAssertEqual(initial.midX, app.frame.midX, accuracy: 2)
        XCTAssertGreaterThan(initial.midY, app.frame.height * 0.8)
        for label in ["Import", "Done"] {
            XCTAssertEqual(app.buttons[label].frame.midY, initial.midY, accuracy: 2)
        }
        let finder = app.descendants(matching: .any)["Camera viewfinder"].firstMatch
        XCTAssertTrue(finder.waitForExistence(timeout: 4))
        let frame = finder.frame
        assertFullScreen(finder)
        let destination = app.staticTexts["capture.room"]
        XCTAssertEqual(destination.label, "Kitchen")
        XCTAssertGreaterThan(destination.frame.midY, app.frame.midY)
        XCTAssertTrue(app.staticTexts["Item photos"].exists)
        XCTAssertFalse(app.staticTexts["0 to sort"].exists)
        XCTAssertFalse(app.buttons["Last saved photo"].exists)
        for _ in 0..<3 { tap("Take photo") }
        XCTAssertEqual(app.buttons["Last saved photo"].value as? String, "3 saved")
        let count = app.staticTexts["3 to sort"].firstMatch
        XCTAssertTrue(count.exists)
        XCTAssertFalse(destination.exists)
        XCTAssertEqual(count.frame.midY, app.buttons["Last saved photo"].frame.midY, accuracy: 2)
        XCTAssertLessThan(count.frame.maxY, shutter.frame.minY)
        XCTAssertEqual(finder.frame, frame)
        XCTAssertEqual(shutter.frame.midY, initial.midY, accuracy: 1)
        screenshot("Filmstrip")
        tap("Saved photo 2")
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 3))
        XCTAssertEqual(destination.label, "Kitchen")
        XCTAssertFalse(shutter.exists, app.debugDescription)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["3 of 3"].waitForExistence(timeout: 4), app.debugDescription)
        screenshot("Swipe review")
        tap("Saved photo 1")
        XCTAssertTrue(app.staticTexts["1 of 3"].waitForExistence(timeout: 4))
        tap("Delete Photo")
        app.alerts.buttons["Delete Photo"].tap()
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 4))
        tap("Camera")
        XCTAssertTrue(app.staticTexts["2 to sort"].waitForExistence(timeout: 4))
        tap("Take photo")
        XCTAssertEqual(app.buttons["Last saved photo"].value as? String, "3 saved")
        tap("Done")
        let queue = app.buttons["Photos to Sort"]
        XCTAssertTrue(queue.waitForExistence(timeout: 4))
        XCTAssertEqual(queue.value as? String, "3")
    }

    func testZoomAndLandscapeCapture() throws {
        openCamera()
        let finder = app.descendants(matching: .any)["Camera viewfinder"].firstMatch
        XCTAssertTrue(finder.waitForExistence(timeout: 4), app.debugDescription)
        func zoom() throws -> Double {
            let label = try XCTUnwrap(finder.value as? String)
            return try Double(String(label.dropLast()), format: .number)
        }
        XCTAssertFalse(app.buttons["1× zoom"].exists)
        XCTAssertFalse(app.buttons["2× zoom"].exists)
        XCTAssertFalse(app.sliders["Camera zoom"].exists)
        XCTAssertEqual(try zoom(), 1)
        finder.tap()
        finder.pinch(withScale: 1.6, velocity: 1.5)
        let enlarged = try zoom()
        XCTAssertGreaterThan(enlarged, 1)
        XCTAssertLessThanOrEqual(enlarged, 4)
        finder.pinch(withScale: 0.4, velocity: -1.5)
        let reduced = try zoom()
        XCTAssertLessThan(reduced, enlarged)
        XCTAssertGreaterThanOrEqual(reduced, 1)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for _ in 0..<7 { tap("Take photo") }
        XCTAssertGreaterThan(app.buttons["Take photo"].frame.midX, app.frame.width * 0.8)
        assertFullScreen(finder)
        XCTAssertTrue(app.buttons["Last saved photo"].isHittable)
        XCTAssertEqual(app.buttons["Last saved photo"].value as? String, "7 saved")
        screenshot("Landscape filmstrip")
        tap("Last saved photo")
        XCTAssertTrue(app.staticTexts["7 of 7"].waitForExistence(timeout: 4))
        tap("Camera")
        tap("Done")
        XCTAssertTrue(app.buttons["Photos to Sort"].waitForExistence(timeout: 4))
    }
}
