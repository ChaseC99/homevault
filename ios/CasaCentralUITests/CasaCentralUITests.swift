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
        XCTAssertTrue(app.staticTexts["0 items · 2 unlabeled"].firstMatch.waitForExistence(timeout: 4))
    }
}
