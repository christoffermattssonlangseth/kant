import XCTest

final class EditBakeUITests: XCTestCase {
    func testTypingANoteWhenEditingABake() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "journal", "-demoPhoto"]
        app.launch()

        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Best one yet'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "journal row")
        row.tap()

        let edit = app.buttons["Edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), "Edit button")
        edit.tap()

        let note = app.descendants(matching: .any)["bakeNote"].firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "note field")
        // Tap the box's bottom edge, outside the text itself.
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.92)).tap()
        sleep(1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "keyboard appears")
        note.typeText(" Extra words.")
        let value = (note.value as? String) ?? ""
        XCTAssertTrue(value.contains("Extra words"), "note value was: \(value)")
    }
}
