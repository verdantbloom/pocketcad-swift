import XCTest

/// Draws sketches with a finger, on an iPhone and on an iPad. The expected volumes are those of `SketchScenarioTests`.
@MainActor
final class SketchingUITests: XCTestCase {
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
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func keepScreenshot(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitFor(_ identifier: String, toSay text: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", text), object: element(identifier))
        let result = XCTWaiter().wait(for: [found], timeout: 90)
        let said = element(identifier).exists ? element(identifier).label : "nothing"
        XCTAssertEqual(result, .completed, "\(identifier) says \(said), not \(text)", file: file, line: line)
    }

    private func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = element(identifier)
        XCTAssertTrue(found.waitForExistence(timeout: 60), identifier, file: file, line: line)
        // Buttons further down in the panel.
        for _ in 0..<4 where !found.isHittable { app.scrollViews.firstMatch.swipeUp() }
        found.tap()
    }

    private func newSketch() {
        tap("add")
        app.buttons["New sketch"].tap()
        let plane = app.buttons["On XY, seen from above"]
        XCTAssertTrue(plane.waitForExistence(timeout: 60))
        plane.tap()
        XCTAssertTrue(element("sketch").waitForExistence(timeout: 60))
        // Time for the panel to finish sliding, because the view is fitted to what is left.
        sleep(1)
    }

    /// Where a place of the sketch is on the screen. The view says how it is moved and zoomed.
    private func place(_ x: Double, _ y: Double) -> XCUICoordinate {
        let view = element("sketch")
        let numbers = (view.value as? String ?? "").matches(of: /-?[0-9.]+(e-?[0-9]+)?/).compactMap { Double($0.output.0) }
        XCTAssertEqual(numbers.count, 3, "\(view.value ?? "")")
        let size = view.frame.size
        return view.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(
                dx: Double(size.width) / 2 + (x - numbers[0]) * numbers[2],
                dy: Double(size.height) / 2 - (y - numbers[1]) * numbers[2]))
    }

    private func enter(_ text: String, into field: String) {
        let input = element(field)
        XCTAssertTrue(input.waitForExistence(timeout: 60), field)
        for _ in 0..<4 where !input.isHittable { app.scrollViews.firstMatch.swipeUp() }
        input.tap()
        input.typeText(text + "\n")
        sleep(1)
    }

    /// A plate of 50 by 40 with a round hole, with every size given. It goes down from the origin, because the button
    /// "Show all" covers the corner at the top.
    private func drawPlate() {
        newSketch()
        tap("tool-rectangle")
        place(0, 0).tap()
        place(40, -40).tap()
        waitFor("freedom", toSay: "2 degrees of freedom left")
        tap("tool-circle")
        place(20, -20).tap()
        place(30, -20).tap()
        waitFor("freedom", toSay: "5 degrees of freedom left")
        keepScreenshot("50-drawn")

        tap("tool-select")
        place(10, 0).tap()
        waitFor("chosen", toSay: "Line")
        keepScreenshot("51-line-chosen")
        tap("constrain-distance")
        waitFor("chosen", toSay: "Distance 40 mm")
        enter("50", into: "sketch-Value")
        waitFor("chosen", toSay: "Distance 50 mm")
        tap("choose-nothing")
        place(0, -20).tap()
        tap("constrain-distance")
        waitFor("freedom", toSay: "3 degrees of freedom left")
        tap("choose-nothing")
        place(20, -10).tap()
        waitFor("chosen", toSay: "Circle")
        tap("constrain-radius")
        waitFor("freedom", toSay: "2 degrees of freedom left")
        for (type, left) in [("distance_x", "1 degree of freedom left"), ("distance_y", "0 degrees of freedom: fully constrained")] {
            tap("choose-nothing")
            place(0, 0).tap()
            place(20, -20).tap()
            tap("constrain-\(type)")
            waitFor("freedom", toSay: left)
        }
        tap("choose-nothing")
        keepScreenshot("52-fully-constrained")
    }

    // MARK: Tests

    func testAPlateIsDrawnPaddedChangedAndPocketed() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("drawn-plate.pcad")
        let start = #"{"format":"pocketcad","version":1,"features":[{"id":"box1","type":"box","x":20,"y":20,"z":20}],"root":"box1"}"#
        try Data(start.utf8).write(to: file)
        launch("-open", file.path)
        waitFor("volume", toSay: "8,000 mm³")
        drawPlate()
        tap("finish")
        waitFor("selected", toSay: "sketch1")
        keepScreenshot("53-finished")
        tap("pad")
        waitFor("selected", toSay: "pad1")
        waitFor("volume", toSay: "16,863.5 mm³")
        waitFor("size", toSay: "50 × 40 × 10 mm")
        keepScreenshot("54-pad")

        select("sketch1")
        tap("edit-sketch")
        let width = app.buttons["Distance 50 mm"]
        XCTAssertTrue(element("sketch").waitForExistence(timeout: 60))
        // The list only makes the rows that are on screen.
        for _ in 0..<8 where !(width.exists && width.isHittable) { app.scrollViews.firstMatch.swipeUp() }
        width.tap()
        enter("60", into: "sketch-Value")
        waitFor("chosen", toSay: "Distance 60 mm")
        waitFor("freedom", toSay: "0 degrees of freedom: fully constrained")
        keepScreenshot("55-changed")
        tap("finish")
        waitFor("volume", toSay: "20,863.5 mm³")

        newSketch()
        enter("10", into: "number-Offset")
        tap("tool-rectangle")
        place(40, -10).tap()
        place(50, -30).tap()
        keepScreenshot("56-second-sketch")
        tap("finish")
        waitFor("selected", toSay: "sketch2")
        tap("pocket")
        waitFor("selected", toSay: "pocket1")
        waitFor("volume", toSay: "19,863.5 mm³")
        keepScreenshot("57-pocket")
        app.buttons["Undo"].tap()
        waitFor("volume", toSay: "20,863.5 mm³")
        app.buttons["Redo"].tap()
        waitFor("volume", toSay: "19,863.5 mm³")

        app.buttons["File"].tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 60))
        save.tap()
        XCTAssertTrue(element("unsaved").waitForNonExistence(timeout: 60))
        app.terminate()
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(saved["version"] as? Int, 2)
        XCTAssertEqual(saved["requires"] as? [String], ["sketch"])
        XCTAssertEqual(saved["root"] as? String, "pocket1")
        launch("-open", file.path)
        waitFor("volume", toSay: "19,863.5 mm³")
        XCTAssertFalse(element("unsaved").exists)
        select("sketch1")
        tap("edit-sketch")
        waitFor("freedom", toSay: "0 degrees of freedom: fully constrained")
        keepScreenshot("58-opened-again")
    }

    private func select(_ feature: String) {
        let back = app.buttons["Features"]
        if back.exists { back.tap() }
        tap("feature-\(feature)")
        waitFor("selected", toSay: feature)
    }

    func testDraggingProblemsAndRestoring() {
        launch("-new", "YES")
        waitFor("volume", toSay: "8,000 mm³")
        newSketch()
        tap("tool-line")
        for (x, y) in [(0.0, 0.0), (30.0, 0.0), (30.0, 20.0)] { place(x, y).tap() }
        // The chain stops with a second tap on its last point.
        sleep(1)
        place(30, 20).tap()
        waitFor("fault", toSay: "Cannot be filled yet: the outline is open.")
        keepScreenshot("60-open-outline")
        tap("tool-arc")
        place(30, 20).tap()
        place(0, 0).tap()
        place(10, 20).tap()
        XCTAssertTrue(element("fault").waitForNonExistence(timeout: 60))
        waitFor("freedom", toSay: "3 degrees of freedom left")
        keepScreenshot("61-arc")

        // Held for a while, so that the magnifying glass can be seen in the recording.
        tap("tool-select")
        place(30, 20).press(forDuration: 0.2, thenDragTo: place(35, 30), withVelocity: .slow, thenHoldForDuration: 3)
        waitFor("freedom", toSay: "3 degrees of freedom left")
        XCTAssertTrue(app.buttons["Undo"].isEnabled)
        keepScreenshot("62-dragged")

        place(10, 0).tap()
        waitFor("chosen", toSay: "Line")
        tap("constrain-distance")
        XCTAssertTrue(element("chosen").waitForExistence(timeout: 60))
        tap("choose-nothing")
        tap("grid")
        XCTAssertEqual(element("grid").value as? String, "Off")

        // The app is ended in the middle of the sketch.
        sleep(3)
        app.terminate()
        launch(fresh: false)
        waitFor("freedom", toSay: "2 degrees of freedom left")
        XCTAssertTrue(element("sketch").exists)
        keepScreenshot("63-restored")
        tap("tool-rectangle")
        place(-20, -20).tap()
        app.buttons["Undo"].tap()
        tap("finish")
        waitFor("selected", toSay: "sketch1")
    }

    func testConflictsAreExplained() {
        launch("-new", "YES")
        waitFor("volume", toSay: "8,000 mm³")
        drawPlate()
        // The opposite side is as long already.
        place(10, -40).tap()
        waitFor("chosen", toSay: "Line")
        tap("constrain-distance")
        XCTAssertTrue(element("redundant").waitForExistence(timeout: 60))
        XCTAssertTrue(element("redundant").label.hasPrefix("Said more than once: "), element("redundant").label)
        keepScreenshot("64-redundant")
        enter("45", into: "sketch-Value")
        XCTAssertTrue(element("problem").waitForExistence(timeout: 60))
        XCTAssertTrue(
            element("problem").label.hasPrefix("These constraints cannot all hold together: "), element("problem").label)
        keepScreenshot("65-conflict")
        tap("delete-chosen")
        XCTAssertTrue(element("redundant").waitForNonExistence(timeout: 60))
        waitFor("freedom", toSay: "0 degrees of freedom: fully constrained")
    }

    func testSketchingSideways() {
        launch("-new", "YES")
        waitFor("volume", toSay: "8,000 mm³")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        newSketch()
        tap("tool-rectangle")
        place(0, 0).tap()
        place(20, 20).tap()
        waitFor("freedom", toSay: "2 degrees of freedom left")
        keepScreenshot("66-sideways")
    }
}
