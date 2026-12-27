import XCTest

/// Rounds and bevels corners of sketches and edges of solids, on an iPhone and on an iPad. The expected volumes are those
/// of `RimTests.theStepsOfTheUITests`, which does the same steps.
@MainActor
final class RimUITests: DrawingTestCase {
    private func waitForProblem(_ part: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", part), object: element("problem"))
        let result = XCTWaiter().wait(for: [found], timeout: 90)
        let said = element("problem").exists ? element("problem").label : "nothing"
        XCTAssertEqual(result, .completed, "problem says \(said), not \(part)", file: file, line: line)
    }

    /// Chooses from a menu in the panel.
    private func choose(_ words: String, from menu: String) {
        tap(menu)
        let button = app.buttons[words].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 60), words)
        button.tap()
    }

    private func isChosen(_ identifier: String) -> Bool { element(identifier).isSelected }

    func testAPlateWithRoundedCornersAndEdges() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("rounded-plate.pcad")
        let start = #"{"format":"pocketcad","version":1,"features":[{"id":"box1","type":"box","x":20,"y":20,"z":20}],"root":"box1"}"#
        try Data(start.utf8).write(to: file)
        launch("-open", file.path)
        waitFor("volume", toSay: "8,000 mm³")
        newSketch()
        tap("tool-rectangle")
        place(0, 0).tap()
        place(40, -30).tap()
        waitFor("freedom", toSay: "2 degrees of freedom left")
        tap("tool-select")
        place(20, 0).tap()
        waitFor("chosen", toSay: "Line")
        tap("constrain-distance")
        waitFor("chosen", toSay: "Distance 40 mm")
        tap("choose-nothing")
        place(0, -15).tap()
        waitFor("chosen", toSay: "Line")
        tap("constrain-distance")
        waitFor("chosen", toSay: "Distance 30 mm")
        tap("choose-nothing")

        // A corner by its point, with other sizes.
        place(40, -30).tap()
        keepScreenshot("70-corner-chosen")
        tap("corner-round")
        waitFor("chosen", toSay: "Radius 5 mm")
        enter("8", into: "sketch-Value")
        waitFor("chosen", toSay: "Radius 8 mm")
        keepScreenshot("71-corner-rounded")
        enter("100", into: "sketch-Value")
        waitForProblem("This size does not fit: ")
        waitFor("chosen", toSay: "Radius 8 mm")
        keepScreenshot("72-corner-too-large")
        app.buttons["Undo"].tap()
        waitFor("chosen", toSay: "Radius 5 mm")
        app.buttons["Redo"].tap()
        waitFor("chosen", toSay: "Radius 8 mm")
        tap("choose-nothing")
        // Another one by its two lines.
        place(0, -15).tap()
        place(20, -30).tap()
        tap("corner-bevel")
        waitFor("chosen", toSay: "Distance 5 mm")
        waitFor("freedom", toSay: "0 degrees of freedom: fully constrained")
        tap("choose-nothing")
        keepScreenshot("73-both-corners")
        tap("finish")
        waitFor("selected", toSay: "sketch1")
        tap("pad")
        waitFor("volume", toSay: "11,736.8 mm³")

        tap("round-edges")
        waitFor("selected", toSay: "round1")
        waitFor("volume", toSay: "11,622.3 mm³")
        keepScreenshot("74-top-rounded")
        enter("3", into: "number-Radius")
        waitFor("volume", toSay: "11,482.4 mm³")
        enter("40", into: "number-Radius")
        waitForProblem("does not fit")
        keepScreenshot("75-radius-too-large")
        app.buttons["Undo"].tap()
        XCTAssertTrue(element("problem").waitForNonExistence(timeout: 60))
        waitFor("volume", toSay: "11,482.4 mm³")

        newSketch()
        enter("10", into: "number-Offset")
        tap("tool-rectangle")
        place(10, -10).tap()
        place(20, -20).tap()
        tap("finish")
        waitFor("selected", toSay: "sketch2")
        tap("pocket")
        waitFor("selected", toSay: "pocket1")
        waitFor("volume", toSay: "10,982.4 mm³")
        tap("bevel-edges")
        waitFor("selected", toSay: "bevel1")
        waitFor("volume", toSay: "10,891.7 mm³")
        XCTAssertTrue(element("rim-place").label.contains("Pocket opening"), element("rim-place").label)
        keepScreenshot("76-pocket-bevelled")
        app.buttons["Undo"].tap()
        waitFor("volume", toSay: "10,982.4 mm³")
        app.buttons["Redo"].tap()
        waitFor("volume", toSay: "10,891.7 mm³")

        app.buttons["File"].tap()
        let save = app.buttons["Save"]
        XCTAssertTrue(save.waitForExistence(timeout: 60))
        save.tap()
        XCTAssertTrue(element("unsaved").waitForNonExistence(timeout: 60))
        app.terminate()
        let bytes = try Data(contentsOf: file)
        let saved = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(saved["requires"] as? [String], ["sketch", "rims"])
        XCTAssertEqual(saved["root"] as? String, "pocket1")
        launch("-open", file.path)
        waitFor("volume", toSay: "10,891.7 mm³")
        XCTAssertFalse(element("unsaved").exists)
        select("bevel1")
        XCTAssertTrue(element("rim-place").label.contains("Pocket opening"), element("rim-place").label)
        keepScreenshot("77-opened-again")
    }

    /// Taps near an edge of the box of a new document. `x` and `y` are millimetres on the screen from its middle, for the
    /// direction from which the app shows a new part.
    private func tapBox(_ x: Double, _ y: Double) {
        let view = element("viewport")
        XCTAssertTrue(view.waitForExistence(timeout: 60))
        let size = view.frame.size
        // The view shows the diagonal of the part and a tenth more.
        let scale = Double(min(size.width, size.height)) / (20 * 3.0.squareRoot() * 1.1)
        view.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .withOffset(CGVector(dx: x * scale, dy: -y * scale)).tap()
    }

    func testEdgesAreTappedAndRestored() {
        launch("-new", "YES")
        waitFor("volume", toSay: "8,000 mm³")
        // The upper edge at the front.
        tapBox(-5, 4.16)
        waitFor("tapped", toSay: "Tapped: Top")
        waitFor("selected", toSay: "box1")
        keepScreenshot("80-edge-tapped")
        tap("round-edges")
        waitFor("volume", toSay: "7,932.9 mm³")
        choose("Single sides", from: "rim-choice")
        tap("rim-side-0")
        waitFor("volume", toSay: "7,948.9 mm³")
        XCTAssertFalse(isChosen("rim-side-0"))
        XCTAssertTrue(isChosen("rim-side-1"))
        keepScreenshot("81-single-sides")
        // The lower edge at the front.
        tapBox(-5, -12.82)
        waitFor("rim-place", toSay: "Bottom")
        waitFor("volume", toSay: "7,948.9 mm³")
        keepScreenshot("82-bottom")

        // The app is ended without saving.
        sleep(3)
        app.terminate()
        launch(fresh: false)
        waitFor("volume", toSay: "7,948.9 mm³")
        XCTAssertTrue(element("unsaved").exists)
        select("round1")
        waitFor("rim-place", toSay: "Bottom")
        keepScreenshot("83-restored")
    }

    func testASphereCannotBeRounded() {
        launch("-new", "YES")
        waitFor("volume", toSay: "8,000 mm³")
        tap("add")
        app.buttons["Sphere"].firstMatch.tap()
        waitFor("selected", toSay: "sphere1")
        tap("round-edges")
        waitForProblem("A sphere has no edge that could be rounded or bevelled.")
        keepScreenshot("84-sphere")
    }
}
