import XCTest

@MainActor
final class CasaCentralUITests: XCTestCase {
    private lazy var app = XCUIApplication()

    private func launch(_ arguments: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["-testInventory"] + arguments
        app.launch()
    }

    private func tap(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 6), "\(name) missing\n\(app.debugDescription)")
        button.tap()
    }

    func testCapture() {
        launch()
        tap("New Property")
        let field = app.textFields["Property name"]
        field.tap()
        field.typeText("Garden House")
        tap("Save")
        tap("Add Rooms")
        tap("Living Room")
        tap("Add 1 Room")
        tap("Add Items")
        tap("Take photo")
        tap("Take photo")
        XCTAssertEqual(app.buttons["Last saved photo"].value as? String, "2 saved")
        tap("Done")
        XCTAssertTrue(app.navigationBars["Label Photos"].waitForExistence(timeout: 5), app.debugDescription)
        captureScreen("Label Photos")
        tap("Select")
        tap("Select photo 2")
        XCTAssertTrue(app.buttons["Group as One Item"].isEnabled, app.debugDescription)
        tap("Select photo 1")
        tap("Group as One Item")
        tap("Undo Grouping")
        tap("Label photo 1")
        let name = app.textFields["Item name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Lamp")
        tap("Save")
        XCTAssertTrue(app.buttons["Label photo 1"].waitForExistence(timeout: 5))
        tap("Label photo 1")
        tap("Undo Grouping")
        XCTAssertTrue(app.buttons["Label photo 1"].waitForExistence(timeout: 5))
        tap("Done")
        XCTAssertTrue(
            app.staticTexts["1 item · 1 unlabeled"].firstMatch.waitForExistence(timeout: 5),
            app.debugDescription)
        captureScreen("Room")
        tap("Sort items")
        tap("Name Z–A")
        tap("Filter items")
        tap("Reviewed")
        XCTAssertTrue(app.staticTexts["No matching items"].firstMatch.waitForExistence(timeout: 4))
        tap("Reset")
        if !app.buttons["Inventory Report"].exists {
            app.navigationBars["Living Room"].buttons.firstMatch.tap()
        }
        tap("Inventory Report")
        XCTAssertTrue(app.buttons["Finish Details"].waitForExistence(timeout: 4))
        captureScreen("Report options")
        tap("Finish Details")
        tap("Skip")
        tap("Generate PDF")
        XCTAssertTrue(
            app.buttons["Save to Files"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        captureScreen("Report")
        tap("Done")
        XCTAssertTrue(app.buttons["Inventory Report"].waitForExistence(timeout: 5))
    }

    func testPropertySwitcher() {
        launch()
        func checkProperty(_ name: String) {
            let query = NSPredicate(format: "label == 'Switch property' AND value == %@", name)
            XCTAssertTrue(
                app.buttons.matching(query).firstMatch.waitForExistence(timeout: 6), app.debugDescription)
        }
        func create(_ name: String) {
            let field = app.textFields["Property name"]
            XCTAssertTrue(field.waitForExistence(timeout: 4))
            field.tap()
            field.typeText(name)
            tap("Save")
            checkProperty(name)
        }
        tap("New Property")
        create("Garden House")
        XCTAssertGreaterThan(app.buttons["Switch property"].firstMatch.frame.width, 100)
        XCTAssertFalse(app.buttons["Start Walkthrough"].exists)
        tap("Add Rooms")
        tap("Kitchen")
        tap("Add 1 Room")
        XCTAssertTrue(app.buttons["Add Items"].waitForExistence(timeout: 5))
        let wide = app.buttons["Switch property"].exists
        if !wide { app.navigationBars["Kitchen"].buttons.firstMatch.tap() }
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertFalse(app.buttons["New Room"].exists)
        XCTAssertFalse(app.buttons["Capture in Room"].exists)
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(settings.frame.midY, app.frame.midY)
        captureScreen("Room sidebar")
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tap("Done")
        tap("Switch property")
        tap("Add Property")
        create("Maple Cottage at Lake Oswego")
        XCTAssertFalse(app.buttons["Add Items"].exists)
        captureScreen("Long property title")
        tap("Switch property")
        let search = app.textFields["Name, address or client"]
        XCTAssertTrue(search.waitForExistence(timeout: 4), app.debugDescription)
        captureScreen("Property picker")
        search.tap()
        search.typeText("Garden")
        let garden = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Garden House'")).firstMatch
        XCTAssertTrue(garden.waitForExistence(timeout: 4), app.debugDescription)
        let cottage = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Maple Cottage'")).firstMatch
        XCTAssertTrue(cottage.waitForNonExistence(timeout: 4))
        garden.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Add Items"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Kitchen"].exists)
        if !wide { app.navigationBars["Kitchen"].buttons.firstMatch.tap() }
        checkProperty("Garden House")
    }

    func testReturningToLongRoom() {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 8), app.debugDescription)
        kitchen.tap()
        XCTAssertTrue(app.buttons["Add Items"].waitForExistence(timeout: 5))
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24'")).firstMatch
        for _ in 0..<6 {
            if last.exists && last.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(last.isHittable, app.debugDescription)
        if app.buttons["Overview"].exists {
            app.buttons["Overview"].tap()
        } else {
            app.navigationBars["Kitchen"].buttons.firstMatch.tap()
        }
        kitchen.tap()
        XCTAssertTrue(last.wait(for: \.isHittable, toEqual: true, timeout: 4), app.debugDescription)
    }

    private func captureScreen(_ title: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }
}
