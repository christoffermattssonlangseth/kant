import XCTest

final class EditBakeUITests: XCTestCase {
    func testTypingANoteWhenEditingABakeWithAPortraitPhoto() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "journal", "-demoPhoto"]
        app.launch()

        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Portrait bake'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "journal row")
        row.tap()

        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "Edit button")
        edit.tap()

        XCTAssertTrue(app.staticTexts["Edit bake"].waitForExistence(timeout: 5), "editor")
        XCTAssertTrue(app.buttons["Choose another photo"].exists, "existing portrait photo")

        let note = app.descendants(matching: .any)["bakeNote"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "note field")
        // Tap the edge closest to the cropped photo, outside the note text.
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.92)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "keyboard appears")

        let words = "Extra words \(UUID().uuidString.prefix(8))."
        note.typeText(" \(words)")
        let value = try XCTUnwrap(note.value as? String)
        XCTAssertTrue(value.contains(words), "note value was: \(value)")

        // Close the keyboard with the toolbar's Done, then scroll to Save.
        let done = app.toolbars.buttons["Done"]
        if done.exists { done.tap() }
        let save = app.buttons["Save"]
        for _ in 0..<3 where !save.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(save.isHittable, "Save button")
        save.tap()

        XCTAssertTrue(edit.waitForExistence(timeout: 5), "returned to bake detail")
        edit.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5), "reopened note field")
        XCTAssertTrue((note.value as? String)?.contains(words) == true, "saved note survives reopening")
    }
}
