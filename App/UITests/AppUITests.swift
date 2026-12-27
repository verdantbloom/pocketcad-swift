import XCTest

/// Uses the app as a person would. The screenshots are kept for somebody to look at.
@MainActor
final class AppUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ arguments: String...) {
        // No test may reach the real feedback service.
        app.launchArguments = ["-fresh", "YES", "-feedbackPort", "1"] + arguments
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func keepScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private var camera: String { element("viewport").value as? String ?? "" }

    func testTouchesMoveTheView() {
        launch("-sample", "2-bearing-plate")
        XCTAssertTrue(element("volume").waitForExistence(timeout: 30))
        XCTAssertTrue(element("volume").label.contains("28,743.3 mm³"), element("volume").label)
        XCTAssertTrue(app.navigationBars["Bearing plate"].exists)
        keepScreenshot("1-opened")

        let viewport = element("viewport")
        let start = camera
        XCTAssertTrue(start.hasPrefix("Seen from 300 degrees around, 30 degrees up"), start)
        viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)))
        let turned = camera
        XCTAssertFalse(turned.hasPrefix("Seen from 300 degrees around, 30 degrees up"), turned)
        XCTAssertEqual(turned.split(separator: ",").last, start.split(separator: ",").last, "turning must not zoom")
        keepScreenshot("2-turned")

        viewport.pinch(withScale: 2.5, velocity: 2)
        let zoomed = camera
        XCTAssertNotEqual(zoomed.split(separator: ",").last, turned.split(separator: ",").last)
        keepScreenshot("3-zoomed")

        viewport.doubleTap()
        XCTAssertEqual(camera.split(separator: ",").last, start.split(separator: ",").last)
        keepScreenshot("4-fitted")
    }

    func testOpensAnotherSample() {
        launch()
        XCTAssertTrue(app.navigationBars["Wall bracket"].waitForExistence(timeout: 30))
        app.buttons["File"].tap()
        app.buttons["Samples"].tap()
        XCTAssertTrue(app.buttons["Rounded cube"].waitForExistence(timeout: 10))
        app.buttons["Rounded cube"].tap()
        XCTAssertTrue(app.navigationBars["Rounded cube with cross holes"].waitForExistence(timeout: 30))
        keepScreenshot("5-cube")
    }

    func testABrokenFileExplainsItself() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("broken.pcad")
        try Data(#"{"format":"pocketcad","version":1,"features":[{"id":"plate","type":"box","x":0,"y":1,"z":1}],"root":"plate"}"#.utf8)
            .write(to: file)
        launch("-open", file.path)
        XCTAssertTrue(element("error").waitForExistence(timeout: 30))
        XCTAssertTrue(element("error").label.contains("Feature \"plate\" needs \"x\" to be greater than 0"), element("error").label)
        keepScreenshot("6-error")
        app.buttons["Dismiss"].tap()
        XCTAssertTrue(element("error").waitForNonExistence(timeout: 5))
    }

    func testSharesAnSTLFile() {
        launch("-sample", "4-toothed-wheel")
        let share = app.buttons["Export STL"]
        XCTAssertTrue(share.waitForExistence(timeout: 30))
        share.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 30))
        // Time for the sheet to finish sliding in.
        sleep(2)
        keepScreenshot("7-share")
    }
}
