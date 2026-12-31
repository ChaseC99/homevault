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
        XCTAssertTrue(
            button.exists || button.waitForExistence(timeout: 6), "\(name) missing\n\(app.debugDescription)")
        button.tap()
    }

    private func back(from title: String) {
        let bar = app.navigationBars[title]
        XCTAssertTrue(bar.waitForExistence(timeout: 5), app.debugDescription)
        bar.buttons.firstMatch.tap()
    }

    func testSupportAndPrivacyBeforeFirstProperty() {
        launch()
        tap("Settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        for title in ["Contact Support", "Privacy Policy", "Terms of Service"] {
            let link = app.links[title]
            if !link.isHittable { app.swipeUp() }
            XCTAssertTrue(link.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        }
        let version = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch
        if !version.isHittable { app.swipeUp() }
        XCTAssertTrue(version.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts["On this device"].exists)
        XCTAssertFalse(app.buttons["How Your Data Is Used"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Build'")).firstMatch.exists)
        captureScreen("Support and legal")
    }

    func testInventoryFirstRoomPhotos() {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        let tile = app.buttons["Add Room Photo"]
        let photos = app.buttons["Room Photos"]
        let count = app.staticTexts["24 items"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(count.exists)
        XCTAssertGreaterThan(app.buttons["Add Items"].frame.minY, tile.frame.maxY)
        XCTAssertFalse(app.buttons["Add Overview"].exists)
        captureScreen("Inventory without room photos")
        tap("Add Room Photo")
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 4))
        tap("Take Photo")
        XCTAssertTrue(app.staticTexts["Room photos"].waitForExistence(timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 5))
        tap("Done")
        XCTAssertTrue(photos.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(photos.value as? String, "1 photo")
        XCTAssertFalse(app.buttons["Photos to Sort"].exists)
        tap("Room Photos")
        tap("Add Room Photo")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Last saved photo"].waitForExistence(timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["2 saved"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Done")
        let gallery = app.buttons["Add Room Photo"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            .withOffset(CGVector(dx: 0, dy: -240))
        let second = app.buttons["Room photo 2"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        gallery.press(forDuration: 0.05, thenDragTo: gallery.withOffset(CGVector(dx: -155, dy: 0)),
                      withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(second.wait(for: \.isSelected, toEqual: true, timeout: 4), app.debugDescription)
        gallery.press(forDuration: 0.05, thenDragTo: gallery.withOffset(CGVector(dx: 155, dy: 0)),
                      withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["Room cover"].wait(for: \.isSelected, toEqual: true, timeout: 4))
        tap("Room photo 2")
        XCTAssertTrue(app.buttons["Room photo 2"].isSelected)
        captureScreen("Choose room cover")
        tap("Set as Room Cover")
        XCTAssertTrue(app.buttons["Room cover"].isSelected)
        back(from: "Room Photos")
        XCTAssertTrue(photos.waitForExistence(timeout: 5))
        XCTAssertEqual(photos.value as? String, "2 photos")
        captureScreen("Inventory with room photos")
        tap("Room Photos")
        tap("More Actions")
        tap("Delete Room Photo")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Room photo 2"].exists)
        tap("More Actions")
        tap("Delete Room Photo")
        app.alerts.buttons["Delete Room Photo"].tap()
        XCTAssertTrue(app.buttons["Room photo 2"].waitForNonExistence(timeout: 4))
        tap("More Actions")
        tap("Convert to Item")
        XCTAssertTrue(app.buttons["Create Item"].waitForExistence(timeout: 5))
        back(from: "Assign Photos")
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Sort photo 1"].exists)
        XCTAssertTrue(count.exists)
        tap("Search items")
        let field = app.textFields["Search items"]
        XCTAssertTrue(field.waitForExistence(timeout: 4))
        field.tap()
        field.typeText("Plate 9")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 9,'")).firstMatch
            .waitForExistence(timeout: 4))
        tap("Cancel")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
            .waitForExistence(timeout: 4))
    }

    func testEmptyRoomCapture() {
        launch(["-longRoom"])
        let office = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Office,'")).firstMatch
        XCTAssertTrue(office.waitForExistence(timeout: 5))
        office.tap()
        let add = app.buttons["Add Items"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(add.frame.minY, app.buttons["Add Room Photo"].frame.maxY)
        XCTAssertGreaterThanOrEqual(add.frame.height, 44)
        captureScreen("Empty room")
        add.tap()
        XCTAssertTrue(app.staticTexts["Item photos"].waitForExistence(timeout: 5))
    }

    func testPurchaseEntry() {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let store = app.textFields["Store"]
        for number in [24, 23] {
            let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate \(number),'")).firstMatch
            XCTAssertTrue(plate.waitForExistence(timeout: 5))
            plate.tap()
            tap("Purchase")
            let quantity = app.textFields["Quantity"]
            XCTAssertTrue(quantity.waitForExistence(timeout: 4))
            quantity.tap()
            quantity.typeText("24")
            XCTAssertEqual(quantity.value as? String, "24")
            let price = app.textFields["Unit price"]
            price.tap()
            price.typeText("39.99")
            quantity.tap()
            quantity.typeText("3")
            XCTAssertEqual(quantity.value as? String, "3")
            price.tap()
            price.typeText("7.50")
            XCTAssertEqual(price.value as? String, "7.50")
            if !store.isHittable { app.swipeUp() }
            store.tap()
            if number == 24 {
                store.typeText("Cedar Home\n")
            } else {
                store.typeText("ced")
                XCTAssertTrue(app.buttons["Cedar Home"].waitForExistence(timeout: 5))
                captureScreen("Store suggestions")
                tap("Cedar Home")
                XCTAssertEqual(store.value as? String, "Cedar Home")
            }
            back(from: "Item Details")
        }
    }

    func testItemDetailsNavigationAndFields() {
        launch(["-longRoom"])
        let kitchen = app.buttons["Kitchen, 24 items"]
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        let category = app.textFields["Category"]
        XCTAssertTrue(category.waitForExistence(timeout: 4))
        XCTAssertLessThan(app.buttons["Add Receipt"].frame.midY, app.buttons["Purchase"].frame.midY)
        XCTAssertLessThan(app.textFields["Serial number"].frame.midY, app.buttons["Brand & model"].frame.midY)
        if app.buttons["Switch property"].exists {
            XCTAssertTrue(kitchen.isSelected)
            kitchen.tap()
            XCTAssertTrue(plate.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
            plate.tap()
        }
        category.tap()
        category.typeText("Home")
        tap("Home Fixtures / Equipment")
        XCTAssertEqual(category.value as? String, "Home Fixtures / Equipment")
        tap("Brand & model")
        XCTAssertTrue(app.textFields["Model"].wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertTrue(app.textFields["Brand"].isHittable)
        XCTAssertFalse(app.keyboards.firstMatch.isHittable)
        captureScreen("Brand and model")
        let done = app.buttons["Done"].firstMatch
        let originalY = done.frame.midY
        tap("Condition & notes")
        let notes = app.textFields["Notes"]
        XCTAssertTrue(notes.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        app.typeText("Light wear")
        captureScreen("Focused notes")
        XCTAssertEqual(done.frame.midY, originalY, accuracy: 2)
        if let keyboard = app.keyboards.allElementsBoundByIndex.first,
            keyboard.frame.intersects(app.frame), keyboard.frame.width >= app.frame.width {
            XCTAssertLessThanOrEqual(notes.frame.maxY, keyboard.frame.minY)
            XCTAssertGreaterThan(done.frame.minY, keyboard.frame.minY)
        }
        tap("Condition & notes")
        tap("Done")
        XCTAssertTrue(plate.wait(for: \.isHittable, toEqual: true, timeout: 5))
        plate.tap()
        XCTAssertEqual(category.value as? String, "Home Fixtures / Equipment")
        if !app.buttons["Condition & notes"].isHittable { app.swipeUp() }
        XCTAssertEqual(app.buttons["Condition & notes"].value as? String, "Light wear")
    }

    func testAddPhotosDismissesKeyboard() {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        let name = app.textFields["Item name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        name.typeText("A")
        tap("Add Photos")
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
    }

    func testClientPhoneFormatting() {
        launch()
        tap("Add Property")
        XCTAssertTrue(app.textFields["Property name"].waitForExistence(timeout: 5))
        let phone = app.textFields["Phone"]
        if !phone.exists || !phone.isHittable { app.swipeUp() }
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 4), app.debugDescription)
        phone.tap()
        phone.typeText("5035550123")
        XCTAssertEqual(phone.value as? String, "(503) 555-0123")
        phone.typeText(XCUIKeyboardKey.delete.rawValue + "9")
        XCTAssertEqual(phone.value as? String, "(503) 555-0129")
        app.textFields["Email"].tap()
        phone.tap()
        phone.typeText("5035550100")
        XCTAssertEqual(phone.value as? String, "(503) 555-0100")
    }

    func testMoveToRoomPhotos() {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        tap("Add Items")
        tap("Take photo")
        tap("Done")
        tap("Sort photo 1")
        tap("Photo Actions")
        tap("Move to Room Photos")
        XCTAssertTrue(app.buttons["Room Photos"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Photos to Sort"].exists)
    }

    func testDragPhotosToSidebar() throws {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        XCTAssertTrue(app.buttons["Add Items"].waitForExistence(timeout: 5))
        let office = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Office,'")).firstMatch
        try XCTSkipUnless(office.exists, "Requires the two-column room layout")
        tap("Add Items")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 to sort"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["2 to sort"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Done")
        tap("Sort photo 1")
        tap("Photo 2")
        let selection = app.images["Selected photo 2"]
        XCTAssertTrue(selection.waitForExistence(timeout: 4), app.debugDescription)
        selection.press(forDuration: 0.8, thenDragTo: office, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(app.alerts.buttons["Room Photos"].waitForExistence(timeout: 5), app.debugDescription)
        app.alerts.buttons["Room Photos"].tap()
        XCTAssertTrue(app.buttons["Add Items"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photos to Sort"].exists)
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        plate.tap()
        tap("Add Photos")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Done")
        let photo = app.buttons["View cover photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5), app.debugDescription)
        photo.press(forDuration: 0.8, thenDragTo: office, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(app.alerts.buttons["Photos to Sort"].waitForExistence(timeout: 5), app.debugDescription)
        app.alerts.buttons["Photos to Sort"].tap()
        XCTAssertTrue(photo.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Item Details"].exists)
        office.tap()
        XCTAssertTrue(app.buttons["Photos to Sort"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Room Photos"].value as? String, "2 photos")
    }

    func testDeleteActionForRemainingPhotos() {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        tap("Add Items")
        tap("Take photo")
        tap("Take photo")
        tap("Done")
        tap("Sort photo 1")
        tap("Photo Actions")
        tap("Delete Selected Photos")
        XCTAssertTrue(app.staticTexts["This cannot be undone."].waitForExistence(timeout: 4))
        tap("Delete Photo")
        tap("Sort photo 1")
        tap("Photo Actions")
        tap("Delete Photos")
        tap("Delete Photo")
        XCTAssertTrue(app.buttons["Add Items"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Photos to Sort"].exists)
    }

    func testLastPhotoAndExistingItem() {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        tap("Add Items")
        tap("Take photo")
        tap("Done")
        let last = app.buttons["Sort photo 1"]
        let count = app.staticTexts["24 items"]
        tap("Sort photo 1")
        back(from: "Assign Photos")
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(count.exists)
        tap("Sort photo 1")
        let name = app.textFields["Item name"]
        name.tap()
        name.typeText("Unsaved")
        back(from: "Assign Photos")
        XCTAssertTrue(last.waitForExistence(timeout: 5))
        XCTAssertTrue(count.exists)
        tap("Sort photo 1")
        XCTAssertFalse(app.buttons["Create Item"].isEnabled)
        tap("Add to Existing Item")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5), app.debugDescription)
        plate.tap()
        XCTAssertTrue(app.navigationBars["Item Details"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(name.value as? String, "Plate 24")
        XCTAssertTrue(app.buttons["View cover photo"].exists)
        XCTAssertFalse(app.switches["Flag for review"].exists)
        XCTAssertFalse(app.textFields["Unit price"].exists)
        let category = app.textFields["Category"]
        category.tap()
        category.typeText("Kitchenware\n")
        back(from: "Item Details")
        XCTAssertTrue(count.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(last.exists)
        XCTAssertFalse(app.staticTexts["Photos to Sort (0)"].exists)
        plate.tap()
        XCTAssertTrue(app.navigationBars["Item Details"].waitForExistence(timeout: 5))
        XCTAssertEqual(category.value as? String, "Kitchenware")
        tap("Purchase")
        let price = app.textFields["Unit price"]
        XCTAssertTrue(price.waitForExistence(timeout: 4), app.debugDescription)
        price.tap()
        price.typeText("39.95")
        tap("Purchase")
        XCTAssertTrue(price.waitForNonExistence(timeout: 4))
        XCTAssertEqual(app.buttons["Purchase"].value as? String, "$39.95")
        back(from: "Item Details")
        XCTAssertTrue(plate.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        plate.tap()
        XCTAssertTrue(app.navigationBars["Item Details"].waitForExistence(timeout: 5))
        XCTAssertFalse(price.exists)
        captureScreen("Saved item details")
        tap("Purchase")
        XCTAssertTrue(price.waitForExistence(timeout: 4))
        XCTAssertEqual(price.value as? String, "39.95")
        captureScreen("Purchase details")
        back(from: "Item Details")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        tap("Filter items")
        tap("Missing price")
        XCTAssertTrue(plate.waitForNonExistence(timeout: 4))
        tap("Reset")
        XCTAssertTrue(plate.waitForExistence(timeout: 4))
    }

    func testCapture() {
        launch()
        XCTAssertTrue(app.buttons["Add Property"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["New Property"].exists)
        captureScreen("First property")
        tap("Add Property")
        let field = app.textFields["Property name"]
        field.tap()
        field.typeText("Garden House")
        tap("Save")
        tap("Add Rooms")
        XCTAssertTrue(app.navigationBars["Add Rooms to Garden House"].waitForExistence(timeout: 5))
        tap("Living Room")
        XCTAssertEqual(app.buttons["Living Room"].frame.height, app.buttons["Kitchen"].frame.height, accuracy: 1)
        XCTAssertEqual(app.buttons["Living Room"].value as? String, "0 in home, 1 added")
        XCTAssertTrue(app.textFields["Custom room name"].isHittable)
        captureScreen("Selected room")
        tap("Add 1 Room")
        tap("Add Items")
        tap("Take photo")
        tap("Take photo")
        XCTAssertEqual(app.buttons["Last saved photo"].value as? String, "2 saved")
        tap("Done")
        let photo = app.buttons["Sort photo 1"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5), app.debugDescription)
        let sidebarVisible = app.buttons["Switch property"].exists
        captureScreen("Room with Photos to Sort")
        tap("Photos to Sort")
        XCTAssertTrue(app.buttons["Photo 1"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["Photo 1"].isSelected)
        back(from: "Assign Photos")
        tap("Sort photo 2")
        XCTAssertTrue(app.buttons["Photo 2"].isSelected)
        XCTAssertTrue(app.navigationBars["Assign Photos"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Switch property"].exists, sidebarVisible)
        XCTAssertFalse(app.buttons["Create Item"].isEnabled)
        tap("Photo 1")
        XCTAssertTrue(app.staticTexts["2 selected"].exists, app.debugDescription)
        XCTAssertFalse(app.buttons["View full photo"].exists)
        XCTAssertEqual(app.textFields["Item name"].placeholderValue, "Item name")
        captureScreen("Selected photos")
        let name = app.textFields["Item name"]
        name.tap()
        name.typeText("Lamp")
        captureScreen("Assign Photos")
        tap("Create Item")
        XCTAssertTrue(app.navigationBars["Item Details"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(name.value as? String, "Lamp")
        XCTAssertEqual(app.buttons["Switch property"].exists, sidebarVisible)
        XCTAssertTrue(app.buttons["Add Photos"].exists)
        XCTAssertFalse(app.buttons["Label Next Photo"].exists)
        XCTAssertFalse(app.buttons["Mark Reviewed"].exists)
        XCTAssertFalse(app.navigationBars.staticTexts["Saved"].exists)
        captureScreen("Item editor")
        tap("Item Actions")
        tap("Remove Item")
        captureScreen("Remove item")
        app.alerts.buttons["Cancel"].tap()
        tap("Item Actions")
        tap("Remove Item")
        app.alerts.buttons["Remove Item"].tap()
        XCTAssertTrue(app.buttons["Sort photo 2"].waitForExistence(timeout: 5))
        tap("Sort photo 1")
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Lamp")
        tap("Create Item")
        back(from: "Item Details")
        XCTAssertTrue(photo.waitForExistence(timeout: 5), app.debugDescription)
        let lamp = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lamp'")).firstMatch
        XCTAssertTrue(lamp.waitForExistence(timeout: 5), app.debugDescription)
        lamp.tap()
        XCTAssertTrue(app.navigationBars["Item Details"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["Switch property"].exists, sidebarVisible)
        XCTAssertEqual(name.value as? String, "Lamp")
        tap("View cover photo")
        XCTAssertTrue(app.buttons["Delete Photo"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Zoom"].exists)
        tap("Delete Photo")
        app.alerts.buttons["Cancel"].tap()
        tap("Delete Photo")
        app.alerts.buttons["Delete Photo"].tap()
        tap("Undo Photo Removal")
        XCTAssertTrue(app.buttons["View cover photo"].waitForExistence(timeout: 4))
        back(from: "Item Details")
        XCTAssertTrue(photo.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["1 item"].exists)
        XCTAssertFalse(app.staticTexts["Needs review"].exists)
        captureScreen("Room")
        tap("Sort items")
        tap("Name Z–A")
        tap("Filter items")
        tap("Missing photo")
        XCTAssertTrue(app.staticTexts["No matching items"].firstMatch.waitForExistence(timeout: 4))
        tap("Reset")
        if !app.buttons["Inventory Report"].exists {
            app.navigationBars["Living Room"].buttons.firstMatch.tap()
        }
        tap("Inventory Report")
        let download = app.buttons["Download PDF"].firstMatch
        XCTAssertTrue(download.wait(for: \.isEnabled, toEqual: true, timeout: 12), app.debugDescription)
        captureScreen("Report")
        tap("Close")
        XCTAssertTrue(app.buttons["Inventory Report"].waitForExistence(timeout: 5))
    }

    func testReportRefreshesAutomatically() {
        launch(["-longRoom"])
        tap("Inventory Report")
        let download = app.buttons["Download PDF"].firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(download.wait(for: \.isEnabled, toEqual: true, timeout: 12), app.debugDescription)
        captureScreen("Full screen report")
        app.swipeDown()
        XCTAssertTrue(app.navigationBars["Inventory Report"].exists)
        let options = app.buttons["Report Options"]
        let compact = options.exists
        if compact { options.tap() }
        let photos = app.switches["Item photos and Photos to Sort"].firstMatch
        XCTAssertTrue(photos.waitForExistence(timeout: 5), app.debugDescription)
        photos.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(photos.value as? String, "0")
        XCTAssertFalse(app.buttons["Update PDF"].exists)
        XCTAssertFalse(app.staticTexts["PDF up to date"].exists)
        XCTAssertTrue(download.wait(for: \.isEnabled, toEqual: true, timeout: 12), app.debugDescription)
        XCTAssertTrue(app.buttons["Print or Share"].isEnabled)
        captureScreen("Report options")
        if compact { tap("View PDF") }
        tap("Close")
        XCTAssertTrue(app.buttons["Inventory Report"].waitForExistence(timeout: 5))
    }

    func testExteriorCameraAndEmptyReport() {
        launch()
        tap("Add Property")
        let field = app.textFields["Property name"]
        field.tap()
        field.typeText("Garden House\n")
        if app.keyboards.firstMatch.exists {
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        }
        XCTAssertFalse(app.buttons["Use Current Location"].exists)
        tap("Add Cover Photo")
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 4), app.debugDescription)
        tap("Take Photo")
        tap("Take photo")
        XCTAssertTrue(app.buttons["Add Photos"].waitForExistence(timeout: 6))
        tap("Add Photos")
        tap("Take Photo")
        tap("Take photo")
        XCTAssertTrue(app.buttons["Set as Cover"].waitForExistence(timeout: 6))
        tap("Set as Cover")
        XCTAssertTrue(app.buttons["Cover"].firstMatch.wait(for: \.isSelected, toEqual: true, timeout: 4))
        XCTAssertTrue(app.buttons["Delete Exterior Photo"].firstMatch.exists)
        captureScreen("Exterior photos")
        XCTAssertEqual(field.value as? String, "Garden House")
        let address = app.textFields["Address"]
        address.tap()
        address.typeText("1 Apple Park Way")
        let match = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Apple Park Way'")).firstMatch
        if match.waitForExistence(timeout: 4) {
            captureScreen("Address suggestions")
            match.tap()
            let completed = NSPredicate(format: "value CONTAINS[c] 'Cupertino'")
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: completed, object: address)],
                                          timeout: 5), .completed)
        }
        XCTAssertTrue((address.value as? String)?.contains("Apple Park Way") == true)
        tap("Save")
        let overview = app.buttons["Overview"]
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        if !app.buttons["Generate PDF"].exists { overview.tap() }
        let generate = app.buttons["Generate PDF"].firstMatch
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        XCTAssertFalse(generate.isEnabled)
        captureScreen("Property overview")
        if !app.buttons["Inventory Report"].exists {
            app.navigationBars["Overview"].buttons.firstMatch.tap()
        }
        tap("Inventory Report")
        XCTAssertTrue(app.navigationBars["Inventory Report"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Create at least one item in a room to generate a PDF."].exists)
        XCTAssertFalse(app.buttons["Download PDF"].exists)
        tap("Close")
        XCTAssertTrue(app.buttons["Inventory Report"].waitForExistence(timeout: 5))
    }

    func testSerialScanFromPhotos() {
        checkSerialScan(photoCount: 2)
    }

    func testSerialScanFromOnlyPhoto() {
        app.launchEnvironment["TEST_CAMERA_TEXT"] = "Brand: Oak Home\nModel: AX-572\nSerial: 804267"
        checkSerialScan(photoCount: 1)
    }

    // Use an isolated simulator with a synthetic receipt/label as the most recent photo.
    func testImportedScanConfirmation() throws {
        try checkImportedScans(fromCamera: false)
    }

    func testImportedScanConfirmationInsideCamera() throws {
        try checkImportedScans(fromCamera: true)
    }

    private func applyScan() {
        tap("scan.apply")
        XCTAssertTrue(app.buttons["scan.keep"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["scan.undo"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' applied'")).firstMatch.exists)
    }

    private func checkImportedScans(fromCamera: Bool) throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CASA_SCAN_LIBRARY"] == "1")
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 6))
        plate.tap()
        for receipt in [true, false] {
            let source = receipt ? "Add Receipt" : "Scan"
            if !app.buttons[source].isHittable { app.swipeUp() }
            tap(source)
            if fromCamera {
                tap("Take Photo")
                let importButton = app.buttons["Import"]
                XCTAssertTrue(importButton.wait(for: \.isHittable, toEqual: true, timeout: 6))
                importButton.tap()
            } else {
                tap("Photo Library")
            }
            let photo = app.images.matching(identifier: "PXGGridLayout-Info").firstMatch
            // The system picker can take time to index a freshly seeded simulator library.
            XCTAssertTrue(photo.wait(for: \.isHittable, toEqual: true, timeout: 45), app.debugDescription)
            photo.tap()
            if receipt { tap("Add") }
            XCTAssertTrue(app.buttons["scan.apply"].waitForExistence(timeout: 15), app.debugDescription)
            if receipt {
                XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 2 details")
                tap("scan.use.price")
                XCTAssertEqual(app.textFields["scan.edit.price"].value as? String, "760.00")
                XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 3 details")
                captureScreen("Review imported receipt")
                tap("scan.keep")
                XCTAssertTrue(app.buttons["Open Receipt"].waitForExistence(timeout: 5))
            } else {
                captureScreen("Review imported label")
                applyScan()
                XCTAssertEqual(app.textFields["Serial number"].value as? String, "804267")
            }
        }
    }

    func testNoDetailsRetake() {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Scan")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 6))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["No details found"].waitForExistence(timeout: 12))
        let retake = app.buttons["Retake"]
        XCTAssertGreaterThan(retake.frame.midY, app.frame.midY)
        XCTAssertFalse(app.buttons["Read Again"].exists)
        captureScreen("Retake unreadable label")
        retake.tap()
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 6))
        tap("Cancel")
        XCTAssertTrue(app.buttons["Open Label Scan"].waitForExistence(timeout: 5))
        tap("Label Scan Options")
        tap("Review details")
        tap("Scan New Label")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 6))
        tap("Take photo")
        let close = app.buttons["Close review"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        // Tap in the padding outside the visible X.
        close.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open Label Scan"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "Open Label Scan").count, 2)
    }

    func testSavedLabelScan() {
        app.launchEnvironment["TEST_CAMERA_TEXT"] = "Brand: Oak Home\nModel: AX-572\nSerial: 804267"
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Scan")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.buttons["scan.apply"].waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Product label"].exists)
        for name in ["Retake", "Close review"] {
            let frame = app.buttons[name].frame
            XCTContext.runActivity(named: "\(name) button \(frame.width) × \(frame.height) pt") { _ in
                XCTAssertGreaterThanOrEqual(frame.width, 44, name)
                XCTAssertGreaterThanOrEqual(frame.height, 44, name)
            }
        }
        tap("Retake")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 6))
        tap("Take photo")
        XCTAssertTrue(app.buttons["scan.apply"].waitForExistence(timeout: 12))
        captureScreen("Review the captured label")
        let image = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        image.doubleTap()
        XCTAssertTrue(app.buttons["scan.apply"].exists)
        captureScreen("Zoom with details visible")
        image.doubleTap()
        let header = app.staticTexts["Use label details?"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        header.press(forDuration: 0.08, thenDragTo: header.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(app.buttons["Show details"].waitForExistence(timeout: 5), app.debugDescription)
        captureScreen("Full label with details collapsed")
        tap("Show details")
        XCTAssertTrue(app.buttons["scan.keep"].waitForExistence(timeout: 5))
        tap("scan.keep")
        XCTAssertTrue(app.buttons["scan.keep"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open Label Scan"].wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertNotEqual(app.textFields["Serial number"].value as? String, "804267")
        XCTAssertEqual(app.buttons.matching(identifier: "Open Label Scan").count, 1)
        back(from: "Item Details")
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Label Scan Options")
        XCTAssertFalse(app.buttons["Read Again"].exists)
        tap("Review details")
        XCTAssertTrue(app.textFields["scan.edit.serial"].waitForExistence(timeout: 5) || app.textViews["scan.edit.serial"].exists, app.debugDescription)
        tap("scan.dismiss.brand")
        tap("Edit Serial number")
        app.typeText("804269")
        tap("Finish editing Serial number")
        tap("Hide details")
        tap("Show details")
        XCTAssertTrue(app.staticTexts["Brand skipped"].waitForExistence(timeout: 4))
        applyScan()
        XCTAssertEqual(app.textFields["Serial number"].value as? String, "804269")
        tap("Open Label Scan")
        checkShareToolbar()
        tap("More Actions")
        tap("Rotate Right")
        app.navigationBars.buttons["Done"].tap()
        tap("Label Scan Options")
        tap("Delete Label Scan")
        tap("Delete Label Scan")
        XCTAssertTrue(app.buttons["Open Label Scan"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Serial number"].value as? String, "804269")
    }

    private func checkShareToolbar() {
        let share = app.navigationBars.buttons["Share Original"]
        XCTAssertTrue(share.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(share.frame.midY, app.navigationBars.buttons["Done"].frame.midY, accuracy: 4)
        XCTAssertFalse(app.buttons["Save Original"].exists)
    }

    func testShareReceiptOriginal() {
        app.launchEnvironment["TEST_CAMERA_TEXT"] = "OAK HOME STORE\n11/21/2026\nTOTAL $760.00"
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Add Receipt")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 5))
        tap("Done")
        tap("scan.keep")
        tap("Open Receipt")
        checkShareToolbar()
        captureScreen("Receipt photo preview")
        tap("Share Original")
        // iOS hosts the individual activities outside the app's accessibility tree.
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 8), app.debugDescription)
        captureScreen("Share original receipt")
    }

    private func checkSerialScan(photoCount: Int) {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 6))
        plate.tap()
        tap("Add Photos")
        tap("Take Photo")
        for count in 1...photoCount {
            XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
            tap("Take photo")
            XCTAssertTrue(app.staticTexts["\(count) saved"].waitForExistence(timeout: 5))
        }
        tap("Done")
        let scan = app.buttons["Scan"]
        for _ in 0..<3 {
            if scan.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(scan.isHittable, app.debugDescription)
        XCTAssertFalse(app.buttons["Scan Serial Number"].exists)
        let serial = app.textFields["Serial number"]
        serial.tap()
        serial.typeText("S123")
        tap("Scan")
        XCTAssertTrue(app.buttons["Take Photo"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["Photo Library"].exists)
        captureScreen("Serial scan sources")
        tap("From Item Photos")
        if photoCount > 1 {
            let photo = app.buttons["Scan photo 2"]
            XCTAssertTrue(photo.wait(for: \.isHittable, toEqual: true, timeout: 5))
            photo.tap()
        }
        XCTAssertTrue(app.buttons["scan.keep"].waitForExistence(timeout: 10), app.debugDescription)
        if photoCount == 1 {
            XCTAssertTrue(app.buttons["scan.use.serial"].waitForExistence(timeout: 12), app.debugDescription)
            tap("scan.use.serial")
            tap("scan.dismiss.model")
            applyScan()
        } else {
            tap("scan.keep")
        }
        XCTAssertTrue(serial.waitForExistence(timeout: 5))
        XCTAssertEqual(serial.value as? String, photoCount == 1 ? "804267" : "S123")
        XCTAssertTrue(app.buttons["Open Label Scan"].exists)
        XCTAssertFalse(app.staticTexts["Read Serial from Item Photos"].exists)
    }

    func testEditUnnamedItemAndReorderPhotos() {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        let name = app.textFields["Item name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Plate 24".count))
        XCTAssertEqual(name.placeholderValue, "Item name")
        XCTAssertTrue(app.buttons["Item Actions"].exists)
        XCTAssertFalse(app.buttons["Retry"].exists)
        XCTAssertFalse(app.buttons["Discard"].exists)
        back(from: "Item Details")
        let unnamed = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Item 24,'")).firstMatch
        XCTAssertTrue(unnamed.waitForExistence(timeout: 5))
        unnamed.tap()
        XCTAssertEqual(name.value as? String, "Item name")
        tap("Add Photos")
        tap("Take Photo")
        let shutter = app.buttons["Take photo"]
        for count in 1...2 {
            XCTAssertTrue(shutter.wait(for: \.isHittable, toEqual: true, timeout: 6))
            XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 6))
            shutter.tap()
            XCTAssertTrue(app.staticTexts["\(count) saved"].waitForExistence(timeout: 6), app.debugDescription)
        }
        tap("Done")
        tap("View photo 2")
        XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout: 5))
        captureScreen("Item photo review")
        // The editor behind the full-screen review may still expose its own thumbnails.
        let source = app.buttons["review.photo.1"]
        let target = app.buttons["review.photo.0"]
        XCTAssertTrue(source.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(target.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(source.isSelected)
        source.press(forDuration: 0.8, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 5), app.debugDescription)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.4))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
        start.press(forDuration: 0.08, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["2 of 2"].waitForExistence(timeout: 4))
        tap("Set as Item Cover")
        XCTAssertTrue(app.staticTexts["1 of 2"].waitForExistence(timeout: 4))
        tap("Delete Photo")
        app.alerts.buttons["Delete Photo"].tap()
        XCTAssertTrue(app.staticTexts["1 of 1"].waitForExistence(timeout: 4))
        tap("Done")
        tap("Undo Photo Removal")
        XCTAssertTrue(app.buttons["View photo 2"].waitForExistence(timeout: 5))
    }

    func testUseExistingReceipt() {
        app.launchEnvironment["TEST_CAMERA_TEXT"] = "OAK HOME STORE\n11/21/2026\nTOTAL $760.00"
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        for number in [24, 23] {
            let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate \(number),'")).firstMatch
            XCTAssertTrue(plate.waitForExistence(timeout: 5))
            plate.tap()
            tap("Add Receipt")
            if number == 24 {
                tap("Take Photo")
                XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 6))
                tap("Take photo")
                XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 6))
                tap("Done")
                XCTAssertTrue(app.buttons["scan.apply"].waitForExistence(timeout: 12))
                tap("scan.keep")
                XCTAssertTrue(app.buttons["scan.keep"].waitForNonExistence(timeout: 5))
                back(from: "Item Details")
            } else {
                tap("Use Existing Receipt")
                let existing = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Plate 24'")).firstMatch
                XCTAssertTrue(existing.wait(for: \.isHittable, toEqual: true, timeout: 6), app.debugDescription)
                captureScreen("Choose a shared receipt")
                existing.tap()
                XCTAssertTrue(app.buttons["scan.use.price"].waitForExistence(timeout: 8), app.debugDescription)
                XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 2 details")
                captureScreen("Shared receipt review")
                applyScan()
                XCTAssertEqual(app.buttons["Receipts"].value as? String, "1 attached")
                tap("Receipts")
                tap("Purchase")
                XCTAssertTrue(app.textFields["Unit price"].waitForExistence(timeout: 5))
                XCTAssertEqual(app.textFields["Unit price"].value as? String, "Add price")
            }
        }
    }

    func testReceiptBatchReview() {
        app.launchEnvironment["TEST_CAMERA_TEXT"] = "OAK HOME STORE\n11/21/2026\nTOTAL $760.00"
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Add Receipt")
        tap("Take Photo")
        for n in 1...2 {
            XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
            tap("Take photo")
            XCTAssertTrue(app.staticTexts["\(n) saved"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["scan.keep"].exists)
        }
        tap("Done")
        XCTAssertTrue(app.buttons["scan.apply"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 2 details")
        tap("scan.use.price")
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 3 details")
        tap("scan.dismiss.price")
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 2 details")
        tap("Restore Unit price")
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 3 details")
        tap("scan.dismiss.store")
        tap("Next scan")
        XCTAssertTrue(app.buttons["scan.dismiss.store"].waitForExistence(timeout: 12))
        tap("Previous scan")
        XCTAssertTrue(app.staticTexts["Store skipped"].waitForExistence(timeout: 6))
        tap("scan.keep")
        XCTAssertTrue(app.buttons["Open Receipt"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons.matching(identifier: "Open Receipt").count, 2)
    }

    func testReceiptSuggestions() {
        app.launchEnvironment["TEST_CAMERA_TEXT"] = """
            CUSTOMER COPY
            Sales Receipt
            OAK HOME STORE
            11/21/2026
            Receipt 12345

            2 END TABLES
            SUBTOTAL 700.00
            TAX 60.00
            TOTAL $760.00
            """
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Purchase")
        let store = app.textFields["Store"]
        if !store.exists || !store.isHittable { app.swipeUp() }
        tap("Purchase date")
        store.tap()
        store.typeText("Original store\n")
        tap("Purchase")
        if !app.buttons["Add Receipt"].isHittable { app.swipeDown() }
        tap("Add Receipt")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 5))
        tap("Done")
        let useStore = app.buttons["scan.use.store"]
        XCTAssertTrue(useStore.waitForExistence(timeout: 12), app.debugDescription)
        XCTAssertFalse(app.buttons["scan.apply"].exists)
        tap("scan.use.price")
        let price = app.textFields["scan.edit.price"]
        XCTAssertEqual(price.value as? String, "760.00")
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 1 detail")
        captureScreen("Confirm receipt details")
        useStore.tap()
        tap("scan.use.date")
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 3 details")
        tap("Edit Unit price")
        price.typeText("699.95")
        XCTAssertEqual(price.value as? String, "699.95")
        tap("Finish editing Unit price")
        applyScan()
        XCTAssertEqual(app.buttons["Open Receipt"].value as? String, "OAK HOME STORE")
        tap("Receipts")
        tap("Purchase")
        XCTAssertTrue(app.textFields["Unit price"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Unit price"].value as? String, "699.95")
        tap("Purchase")
        tap("Receipts")
        tap("Receipt Options")
        tap("Review details")
        XCTAssertTrue(app.buttons["scan.use.price"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["scan.apply"].exists)
        tap("scan.use.price")
        XCTAssertEqual(app.buttons["scan.apply"].label, "Apply 1 detail")
        applyScan()
        tap("Receipts")
        tap("Purchase")
        XCTAssertEqual(app.textFields["Unit price"].value as? String, "760.00")
        if !store.exists { app.swipeUp() }
        XCTAssertEqual(store.value as? String, "OAK HOME STORE")
    }

    func testReceiptActions() {
        launch(["-longRoom"])
        tap("Kitchen, 24 items")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Add Receipt")
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Done")
        tap("scan.keep")
        XCTAssertTrue(app.buttons["Open Receipt"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Receipt Options")
        tap("Rename")
        let receiptName = app.alerts.textFields.firstMatch
        receiptName.tap()
        receiptName.typeText(" April")
        app.alerts.buttons["Save"].tap()
        let renamed = NSPredicate(format: "label == 'Open Receipt' AND value CONTAINS 'April'")
        XCTAssertTrue(app.buttons.matching(renamed).firstMatch.waitForExistence(timeout: 4))
        captureScreen("Renamed receipt")
        back(from: "Item Details")
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        tap("Receipts")
        let opened = app.buttons["Open Receipt"]
        XCTAssertTrue(opened.waitForExistence(timeout: 4))
        XCTAssertTrue((opened.value as? String)?.contains("April") == true)
        opened.tap()
        checkShareToolbar()
        captureScreen("Receipt preview toolbar")
        app.navigationBars.buttons["Done"].tap()
        tap("Receipt Options")
        tap("Delete Receipt")
        tap("Delete Receipt")
        XCTAssertTrue(opened.waitForNonExistence(timeout: 4))
    }

    func testItemAttachments() {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        tap("Add Items")
        tap("Take photo")
        tap("Done")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 6), app.debugDescription)
        plate.tap()
        tap("Add Photos")
        XCTAssertTrue(app.buttons["Take Photo"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(app.buttons["Photo Library"].exists)
        tap("Photos to Sort")
        XCTAssertTrue(app.navigationBars["Photos to Sort"].waitForExistence(timeout: 5))
        let photo = app.buttons["Photo 1"]
        XCTAssertTrue(photo.wait(for: \.isHittable, toEqual: true, timeout: 5))
        photo.tap()
        XCTAssertTrue(photo.wait(for: \.isSelected, toEqual: true, timeout: 4), app.debugDescription)
        tap("Add 1")
        XCTAssertTrue(app.buttons["View cover photo"].waitForExistence(timeout: 5))
        tap("Brand & model")
        let brand = app.textFields["Brand"]
        XCTAssertTrue(brand.waitForExistence(timeout: 4))
        brand.tap()
        brand.typeText("Heath\n")
        let model = app.textFields["Model"]
        model.tap()
        model.typeText("Coupe\n")
        tap("Brand & model")
        let serial = app.textFields["Serial number"]
        serial.tap()
        serial.typeText("C-104\n")
        let receipt = app.buttons["Add Receipt"]
        if !receipt.isHittable { app.swipeUp() }
        tap("Add Receipt")
        XCTAssertTrue(app.buttons["Choose from Files"].waitForExistence(timeout: 4), app.debugDescription)
        XCTAssertTrue(app.buttons["Photo Library"].exists)
        tap("Take Photo")
        XCTAssertTrue(app.buttons["Take photo"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        tap("Take photo")
        XCTAssertTrue(app.staticTexts["1 saved"].waitForExistence(timeout: 5), app.debugDescription)
        tap("Done")
        tap("scan.keep")
        XCTAssertTrue(app.buttons["Open Receipt"].waitForExistence(timeout: 5), app.debugDescription)
        back(from: "Item Details")
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        XCTAssertTrue(app.buttons["Receipts"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(app.buttons["Receipts"].value as? String, "1 attached")
        XCTAssertEqual(serial.value as? String, "C-104")
        XCTAssertFalse(brand.exists)
        captureScreen("Item with receipt and serial number")
        tap("Brand & model")
        XCTAssertEqual(brand.value as? String, "Heath")
        XCTAssertEqual(model.value as? String, "Coupe")
        tap("Item Actions")
        tap("Remove Item")
        app.alerts.buttons["Remove Item"].tap()
        XCTAssertTrue(app.buttons["Sort photo 1"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["23 items"].exists)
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
        tap("Add Property")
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
        let properties = app.buttons["Properties"].firstMatch
        XCTAssertTrue(properties.waitForExistence(timeout: 5))
        XCTAssertEqual(properties.frame.midY, settings.frame.midY, accuracy: 2)
        properties.tap()
        captureScreen("All properties")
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
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 1,'")).firstMatch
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
