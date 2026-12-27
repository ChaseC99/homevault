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
        XCTAssertLessThan(abs(tile.frame.midY - app.buttons["Add Items"].frame.midY), 10)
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
        field.typeText("Plate 24")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 24,'")).firstMatch
            .waitForExistence(timeout: 4))
        tap("Cancel")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 1,'")).firstMatch
            .waitForExistence(timeout: 4))
    }

    func testItemDetailsNavigationAndFields() {
        launch(["-longRoom"])
        let kitchen = app.buttons["Kitchen, 24 items"]
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 1,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5))
        plate.tap()
        let category = app.textFields["Category"]
        XCTAssertTrue(category.waitForExistence(timeout: 4))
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
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        captureScreen("Brand and model")
        tap("Condition & notes")
        let notes = app.textFields["Notes"]
        XCTAssertTrue(notes.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
        app.typeText("Light wear")
        captureScreen("Focused notes")
        let done = app.buttons["Done"].firstMatch
        XCTAssertLessThanOrEqual(notes.frame.maxY, done.frame.minY)
        if let keyboard = app.keyboards.allElementsBoundByIndex.first {
            XCTAssertLessThanOrEqual(done.frame.maxY, keyboard.frame.minY)
        }
        tap("Done")
        XCTAssertTrue(plate.wait(for: \.isHittable, toEqual: true, timeout: 5))
        plate.tap()
        XCTAssertEqual(category.value as? String, "Home Fixtures / Equipment")
        XCTAssertEqual(app.buttons["Condition & notes"].value as? String, "Light wear")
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
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 1,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 5), app.debugDescription)
        plate.tap()
        XCTAssertTrue(app.navigationBars["Item Details"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(name.value as? String, "Plate 1")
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
        tap("New Property")
        let field = app.textFields["Property name"]
        field.tap()
        field.typeText("Garden House")
        tap("Save")
        tap("Add Rooms")
        tap("Living Room")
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
        XCTAssertTrue(app.buttons["More Actions"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Delete Photo"].exists)
        tap("More Actions")
        tap("Delete Photo")
        app.alerts.buttons["Cancel"].tap()
        tap("More Actions")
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
        XCTAssertTrue(app.buttons["Generate PDF"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["Start Walkthrough"].exists)
        XCTAssertFalse(app.buttons["Finish Details"].exists)
        captureScreen("Report options")
        tap("Generate PDF")
        XCTAssertTrue(
            app.buttons["Save to Files"].firstMatch.waitForExistence(timeout: 12), app.debugDescription)
        captureScreen("Report")
        tap("Close")
        XCTAssertTrue(app.buttons["Inventory Report"].waitForExistence(timeout: 5))
    }

    func testExteriorCameraAndEmptyReport() {
        launch()
        tap("New Property")
        let field = app.textFields["Property name"]
        field.tap()
        field.typeText("Garden House")
        XCTAssertFalse(app.buttons["Use Current Location"].exists)
        tap("Add Cover Photo")
        XCTAssertTrue(app.buttons["Photo Library"].waitForExistence(timeout: 4), app.debugDescription)
        tap("Take Photo")
        tap("Take photo")
        XCTAssertTrue(app.buttons["Change Cover Photo"].waitForExistence(timeout: 6))
        XCTAssertEqual(field.value as? String, "Garden House")
        let address = app.textFields["Address"]
        address.tap()
        address.typeText("1 Apple Park Way")
        let match = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Apple Park Way'")).firstMatch
        if match.waitForExistence(timeout: 4) {
            captureScreen("Address suggestions")
            match.tap()
            XCTAssertNotEqual(address.value as? String, "1 Apple Park Way")
        }
        XCTAssertTrue((address.value as? String)?.contains("Apple Park Way") == true)
        tap("Save")
        let overview = app.buttons["Overview"]
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        if !app.buttons["Generate PDF"].exists { overview.tap() }
        let generate = app.buttons["Generate PDF"].firstMatch
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        XCTAssertFalse(generate.isEnabled)
        if !app.buttons["Inventory Report"].exists {
            app.navigationBars["Overview"].buttons.firstMatch.tap()
        }
        tap("Inventory Report")
        XCTAssertTrue(app.navigationBars["Inventory Report"].waitForExistence(timeout: 5))
        XCTAssertFalse(generate.isEnabled)
        tap("Close")
        XCTAssertTrue(app.buttons["Inventory Report"].waitForExistence(timeout: 5))
    }

    func testSerialScanFromPhotos() {
        checkSerialScan(photoCount: 2)
    }

    func testSerialScanFromOnlyPhoto() {
        checkSerialScan(photoCount: 1)
    }

    private func checkSerialScan(photoCount: Int) {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 1,'")).firstMatch
        XCTAssertTrue(plate.waitForExistence(timeout: 6))
        plate.tap()
        tap("Add Photos")
        tap("Take Photo")
        for _ in 0..<photoCount { tap("Take photo") }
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
        XCTAssertTrue(app.buttons["Dismiss scan"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertEqual(serial.value as? String, "S123")
        tap("Dismiss scan")
        XCTAssertFalse(app.staticTexts["Read Serial from Item Photos"].exists)
    }

    func testItemAttachments() {
        launch(["-longRoom"])
        let kitchen = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kitchen'")).firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 6))
        kitchen.tap()
        tap("Add Items")
        tap("Take photo")
        tap("Done")
        let plate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plate 1'")).firstMatch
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
        tap("Take photo")
        tap("Done")
        XCTAssertTrue(app.buttons["Receipt 1"].waitForExistence(timeout: 5), app.debugDescription)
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
