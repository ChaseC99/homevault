import XCTest

@MainActor
final class CasaCentralUITests: XCTestCase {
    func testCapture() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-testInventory"]
        app.launch()
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 6), "\(name) missing\n\(app.debugDescription)")
            button.tap()
        }
        if !app.buttons["New Property"].firstMatch.waitForExistence(timeout: 3)
            && app.buttons["Show Sidebar"].exists
        {
            tap("Show Sidebar")
        }
        tap("New Property")
        let field = app.textFields["Property name"]
        field.tap()
        field.typeText("Garden House")
        tap("Save")
        tap("New Room")
        tap("Living Room")
        tap("Add Items")
        tap("Take photo")
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["2 saved"].waitForExistence(timeout: 4))
        tap("Done")
        XCTAssertTrue(
            app.staticTexts["0 items · 2 unlabeled"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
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
        XCTAssertTrue(
            app.staticTexts["1 item · 1 unlabeled"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        captureScreen("Room")
        tap("Reports")
        let property = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Garden House")).firstMatch
        XCTAssertTrue(property.waitForExistence(timeout: 4), app.debugDescription)
        property.tap()
        tap("Generate PDF")
        XCTAssertTrue(app.buttons["Save to Files"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        captureScreen("Report")
    }

    private func captureScreen(_ title: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = title
        image.lifetime = .keepAlways
        add(image)
    }
}
