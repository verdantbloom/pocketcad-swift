import XCTest

/// Changes documents as a person would, on an iPhone and on an iPad. The expected volumes come from the formulas of
/// the shared format. The screenshots are kept for somebody to look at.
@MainActor
final class EditingUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: Helpers

    private func launch(fresh: Bool = true, _ arguments: String...) {
        // No test may reach the real feedback service.
        app.launchArguments = (fresh ? ["-fresh", "YES"] : []) + ["-feedbackPort", "1"] + arguments
        app.launch()
        XCTAssertTrue(element("viewport").waitForExistence(timeout: 60))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func keepScreenshot(_ name: String) {
        // Time for the panel and the keyboard to finish sliding.
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitFor(_ identifier: String, toSay text: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", text), object: element(identifier))
        // A busy CI machine was seen to need 18 seconds for a single look at the screen.
        let result = XCTWaiter().wait(for: [found], timeout: 90)
        let said = element(identifier).exists ? element(identifier).label : "nothing"
        XCTAssertEqual(result, .completed, "\(identifier) says \(said), not \(text)", file: file, line: line)
    }

    private func type(_ text: String, into field: String, isDone: Bool = true) {
        let input = element("number-\(field)")
        XCTAssertTrue(input.waitForExistence(timeout: 60), field)
        input.tap()
        input.typeText(isDone ? text + "\n" : text)
    }

    private func add(feature: String) {
        app.buttons["add"].tap()
        let item = app.buttons[feature]
        XCTAssertTrue(item.waitForExistence(timeout: 60), feature)
        item.tap()
    }

    /// On an iPhone the list and the numbers take turns. On an iPad both are there.
    private func showList() {
        let back = app.buttons["Features"]
        if back.exists { back.tap() }
    }

    private func select(_ feature: String) {
        showList()
        let row = element("feature-\(feature)")
        XCTAssertTrue(row.waitForExistence(timeout: 60), feature)
        row.tap()
        waitFor("selected", toSay: feature)
    }

    private func choose(_ action: String) {
        app.buttons["feature-actions"].tap()
        let item = app.buttons[action]
        XCTAssertTrue(item.waitForExistence(timeout: 60), action)
        item.tap()
    }

    private func fileMenu(_ action: String) {
        app.buttons["File"].tap()
        let item = app.buttons[action]
        XCTAssertTrue(item.waitForExistence(timeout: 60), action)
        item.tap()
    }

    // MARK: Tests

    func testAPlateWithAHoleIsSavedAndOpenedAgain() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("plate.pcad")
        let start = #"{"format":"pocketcad","version":1,"name":"Test plate","note":"keep me","features":"#
            + #"[{"id":"box1","type":"box","x":20,"y":20,"z":20,"color":"red"}],"root":"box1"}"#
        try Data(start.utf8).write(to: file)
        launch("-open", file.path)
        waitFor("volume", toSay: "8,000 mm³")
        XCTAssertFalse(app.buttons["Undo"].isEnabled)
        keepScreenshot("20-opened")

        select("box1")
        type("60", into: "Size X", isDone: false)
        // While typing, before the number is finished.
        waitFor("volume", toSay: "24,000 mm³")
        XCTAssertGreaterThan(element("viewport").frame.height, 120, "the part must stay in view while typing")
        keepScreenshot("21-typing")
        element("number-Size X").typeText("\n")
        type("10", into: "Size Z")
        waitFor("volume", toSay: "12,000 mm³")

        add(feature: "Cylinder")
        waitFor("selected", toSay: "cylinder1")
        waitFor("volume", toSay: "2,341.1 mm³")
        keepScreenshot("22-cylinder")
        add(feature: "Subtract")
        waitFor("selected", toSay: "subtract1")
        waitFor("volume", toSay: "11,219.6 mm³")
        waitFor("size", toSay: "60 × 20 × 10 mm")
        keepScreenshot("23-hole")

        select("cylinder1")
        type("7.5", into: "Radius")
        waitFor("volume", toSay: "10,244.2 mm³")
        app.buttons["Undo"].tap()
        waitFor("volume", toSay: "11,219.6 mm³")
        XCTAssertEqual(element("number-Radius").value as? String, "5")
        keepScreenshot("24-undone")
        app.buttons["Redo"].tap()
        waitFor("volume", toSay: "10,244.2 mm³")
        XCTAssertEqual(element("number-Radius").value as? String, "7.5")
        XCTAssertFalse(app.buttons["Redo"].isEnabled)
        showList()
        keepScreenshot("25-list")

        XCTAssertTrue(element("unsaved").exists)
        fileMenu("Save")
        XCTAssertTrue(element("unsaved").waitForNonExistence(timeout: 60))
        app.terminate()
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(saved["root"] as? String, "subtract1")
        XCTAssertEqual(saved["note"] as? String, "keep me")
        let features = try XCTUnwrap(saved["features"] as? [[String: Any]])
        XCTAssertEqual(features.compactMap { $0["id"] as? String }, ["box1", "cylinder1", "subtract1"])
        XCTAssertEqual(features[0]["color"] as? String, "red")
        XCTAssertEqual(features[0]["x"] as? Double, 60)
        XCTAssertEqual(features[1]["r"] as? Double, 7.5)

        launch("-open", file.path)
        waitFor("volume", toSay: "10,244.2 mm³")
        XCTAssertFalse(element("unsaved").exists)
        keepScreenshot("26-opened-again")
    }

    func testMistakesAreExplainedAndTheShapeStays() {
        launch("-new", "YES")
        add(feature: "Cylinder")
        waitFor("volume", toSay: "2,341.1 mm³")
        type("0", into: "Radius")
        waitFor("problem", toSay: "Radius must be greater than 0.")
        waitFor("volume", toSay: "2,341.1 mm³")
        keepScreenshot("27-refused")
        type("6", into: "Radius")
        XCTAssertTrue(element("problem").waitForNonExistence(timeout: 60))
        waitFor("volume", toSay: "3,371.2 mm³")

        // Far from the box nothing is left of an intersection.
        add(feature: "Move / turn")
        type("500", into: "Move X")
        add(feature: "Intersect")
        waitFor("problem", toSay: "The result \"intersect1\" is empty: nothing is left of the solid.")
        waitFor("volume", toSay: "3,371.2 mm³")
        XCTAssertFalse(app.buttons["Export STL"].isEnabled)
        showList()
        keepScreenshot("28-last-shape-stays")
        element("see-why").tap()
        waitFor("selected", toSay: "intersect1")
        select("transform1")
        type("0", into: "Move X")
        XCTAssertTrue(element("see-why").waitForNonExistence(timeout: 60))
        // The cylinder is 30 high, the box only 20.
        waitFor("volume", toSay: "2,247.4 mm³")
    }

    func testNamesOrderAndDeleting() {
        launch("-new", "YES")
        add(feature: "Cylinder")
        choose("Rename…")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 60))
        XCTAssertEqual(name.value as? String, "cylinder1")
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "drill")
        keepScreenshot("29-rename")
        app.alerts.buttons["Rename"].tap()
        waitFor("selected", toSay: "drill")
        add(feature: "Subtract")
        waitFor("volume", toSay: "6,439.3 mm³")

        select("drill")
        choose("Move down")
        waitFor("problem", toSay: "\"subtract1\" uses \"drill\", so \"drill\" must stay above it.")
        keepScreenshot("30-order-refused")
        choose("Move up")
        XCTAssertTrue(element("problem").waitForNonExistence(timeout: 60))
        waitFor("volume", toSay: "6,439.3 mm³")

        // The base takes the subtraction with it, so the app asks.
        select("box1")
        choose("Delete")
        let deleteAll = app.alerts.buttons["Delete all"]
        XCTAssertTrue(deleteAll.waitForExistence(timeout: 60))
        keepScreenshot("31-asks-before-deleting")
        deleteAll.tap()
        waitFor("volume", toSay: "2,341.1 mm³")
        showList()
        XCTAssertFalse(element("feature-subtract1").exists)
        app.buttons["Undo"].tap()
        waitFor("volume", toSay: "6,439.3 mm³")
        select("drill")
        choose("Delete")
        waitFor("volume", toSay: "8,000 mm³")
    }

    func testAnOutlineCanBeChanged() {
        launch("-new", "YES")
        add(feature: "Extrude")
        waitFor("volume", toSay: "4,000 mm³")
        type("40", into: "Point 2 X")
        waitFor("volume", toSay: "4,500 mm³")
        type("0", into: "Point 2 X")
        waitFor("problem", toSay: "The outline repeats point 1.")
        waitFor("volume", toSay: "4,500 mm³")
        keepScreenshot("32-outline")
        app.buttons["Point 1 actions"].tap()
        app.buttons["Add point after this"].tap()
        // Halfway between (0, 0) and (40, 0).
        let input = element("number-Point 2 X")
        let halfway = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '20'"), object: input)
        XCTAssertEqual(XCTWaiter().wait(for: [halfway], timeout: 60), .completed, "\(input.value ?? "")")
        waitFor("volume", toSay: "4,500 mm³")
    }

    func testUnsavedWorkSurvivesAndIsNotThrownAway() {
        launch("-new", "YES")
        select("box1")
        type("30", into: "Size Y")
        waitFor("volume", toSay: "12,000 mm³")
        // The app keeps its work a second after the last change.
        sleep(3)
        app.terminate()

        launch(fresh: false)
        waitFor("volume", toSay: "12,000 mm³")
        XCTAssertTrue(element("notice").label.contains("unsaved work"))
        XCTAssertTrue(element("unsaved").exists)
        keepScreenshot("33-restored")
        fileMenu("New")
        XCTAssertTrue(app.alerts.buttons["Discard changes"].waitForExistence(timeout: 60))
        keepScreenshot("34-asks-before-discarding")
        app.alerts.buttons["Cancel"].tap()
        waitFor("volume", toSay: "12,000 mm³")
        fileMenu("New")
        app.alerts.buttons["Discard changes"].tap()
        waitFor("volume", toSay: "8,000 mm³")
        XCTAssertFalse(element("unsaved").exists)
    }

    func testSideways() {
        launch("-new", "YES")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        select("box1")
        type("40", into: "Size X", isDone: false)
        waitFor("volume", toSay: "16,000 mm³")
        XCTAssertGreaterThan(element("viewport").frame.width, 200)
        keepScreenshot("35-sideways-typing")
        element("number-Size X").typeText("\n")
        keepScreenshot("36-sideways")
    }

    // MARK: The files window

    func testSavesThroughTheFilesWindow() {
        launch("-new", "YES")
        select("box1")
        type("50", into: "Size X")
        waitFor("volume", toSay: "20,000 mm³")
        fileMenu("Save")
        let save = app.navigationBars.buttons.matching(NSPredicate(format: "label IN {'Save', 'Move'}")).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 60))
        let ownFolder = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'pocketcad'")).firstMatch
        if ownFolder.waitForExistence(timeout: 5) { ownFolder.tap() }
        sleep(2)
        keepScreenshot("37-save-window")
        save.tap()
        // There is a file already when the test ran before.
        let replace = app.buttons["Replace"]
        if replace.waitForExistence(timeout: 3) { replace.tap() }
        XCTAssertTrue(element("unsaved").waitForNonExistence(timeout: 60))
        // Now there is a file, so this saves without a window.
        type("55", into: "Size X")
        waitFor("volume", toSay: "22,000 mm³")
        XCTAssertTrue(element("unsaved").exists)
        fileMenu("Save")
        XCTAssertTrue(element("unsaved").waitForNonExistence(timeout: 60))
    }

    /// Opens the file of the test above, which must have run before.
    /// Needs a build with a signature, at least an ad-hoc one: otherwise iOS does not hand over the picked file.
    func testSavesThroughTheFilesWindowThenOpens() {
        launch("-new", "YES")
        fileMenu("Open file…")
        // The window starts with recent files.
        let browse = app.tabBars.buttons["Browse"]
        XCTAssertTrue(browse.waitForExistence(timeout: 60))
        browse.tap()
        // It shows the folder used last, which is the app's own; if not, that folder is one or two steps away.
        let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'Untitled'")).firstMatch
        for place in ["On My iPhone", "pocketcad"] where !file.waitForExistence(timeout: 8) {
            let folder = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", place)).firstMatch
            if folder.exists { folder.tap() }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 60))
        sleep(2)
        keepScreenshot("38-open-window")
        file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        waitFor("volume", toSay: "22,000 mm³")
        keepScreenshot("39-opened-from-files")
    }
}
