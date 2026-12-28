import XCTest

/// What tests need that draw sketches with a finger. It has no tests of its own.
@MainActor
class DrawingTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    // MARK: Helpers

    func launch(fresh: Bool = true, _ arguments: String...) {
        // No test may reach the real feedback service.
        app.launchArguments = (fresh ? ["-fresh", "YES"] : []) + ["-feedbackPort", "1"] + arguments
        app.launch()
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func keepScreenshot(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func waitFor(_ identifier: String, toSay text: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", text), object: element(identifier))
        let result = XCTWaiter().wait(for: [found], timeout: 90)
        let said = element(identifier).exists ? element(identifier).label : "nothing"
        XCTAssertEqual(result, .completed, "\(identifier) says \(said), not \(text)", file: file, line: line)
    }

    func tap(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = element(identifier)
        XCTAssertTrue(found.waitForExistence(timeout: 60), identifier, file: file, line: line)
        // Buttons further down in the panel.
        for _ in 0..<4 where !found.isHittable { app.scrollViews.firstMatch.swipeUp() }
        found.tap()
    }

    func newSketch() {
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
    func place(_ x: Double, _ y: Double) -> XCUICoordinate {
        let view = element("sketch")
        let numbers = (view.value as? String ?? "").matches(of: /-?[0-9.]+(e-?[0-9]+)?/).compactMap { Double($0.output.0) }
        XCTAssertEqual(numbers.count, 3, "\(view.value ?? "")")
        let size = view.frame.size
        return view.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(
                dx: Double(size.width) / 2 + (x - numbers[0]) * numbers[2],
                dy: Double(size.height) / 2 - (y - numbers[1]) * numbers[2]))
    }

    func enter(_ text: String, into field: String) {
        let input = element(field)
        XCTAssertTrue(input.waitForExistence(timeout: 60), field)
        for _ in 0..<4 where !input.isHittable { app.scrollViews.firstMatch.swipeUp() }
        input.tap()
        input.typeText(text + "\n")
        sleep(1)
    }

    func select(_ feature: String) {
        let back = app.buttons["Features"]
        if back.exists { back.tap() }
        // The list only makes the rows that are on screen, and on an iPhone it fits only a few.
        let row = element("feature-\(feature)")
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 60))
        for _ in 0..<6 where !(row.exists && row.isHittable) { list.swipeUp(velocity: .slow) }
        for _ in 0..<12 where !(row.exists && row.isHittable) { list.swipeDown(velocity: .slow) }
        row.tap()
        waitFor("selected", toSay: feature)
    }
}
