import XCTest

final class TextFollowingHighlightUITests: XCTestCase {
    private func reveal(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.buttons[identifier]
        for _ in 0..<4 {
            if element.exists && element.isHittable && app.windows.firstMatch.frame.contains(element.frame) { return element }
            let rail = app.scrollViews["inkToolbar"]
            if element.exists && element.frame.minX < rail.frame.minX { rail.swipeRight() }
            else { rail.swipeLeft() }
        }
        XCTAssertTrue(element.isHittable)
        return element
    }
    private func count(_ element: XCUIElement, equals value: Int) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(value)), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }
    func testActualFollowingToolAndFreehandFallbackKeepNativeHistoryAndViewport() {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--test-review-entry", "--test-native-menu"]
        app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 15)); app.buttons["inkTool"].tap()
        let ink = app.buttons["inkTool"], initial = Int(ink.value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(initial, 0)
        let canvas = app.otherElements["pdfCanvas"], frame = canvas.frame
        let page = app.textFields["pageNumber"].value as? String
        reveal("inkGeometry", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["inkGeometry-textHighlighter"])
        XCTAssertEqual(app.buttons["inkGeometry"].value as? String, "textHighlighter")
        XCTAssertFalse(app.buttons["inkWidth"].exists, "Following text adapts to glyph height instead of exposing an ineffective width control")
        // Clear paper below the guide text deliberately proves no-text
        // fallback through the real gesture recognizer, not a simulated tool.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.76)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.76)))
        count(ink, equals: initial + 1)
        reveal("inkUndo", in: app).tap(); count(ink, equals: initial)
        reveal("inkRedo", in: app).tap(); count(ink, equals: initial + 1)
        XCTAssertEqual(canvas.frame, frame); XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        let screenshot = XCUIScreen.main.screenshot()
        let region = CGRect(x: frame.minX + frame.width * 0.3, y: frame.minY + frame.height * 0.72,
                            width: frame.width * 0.4, height: frame.height * 0.08)
        XCTAssertGreaterThan(nativeGreenInkPixels(in: screenshot.image, frame: region), 20)
        let attachment = XCTAttachment(data: screenshot.pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = "F05-Following-Tool-Real-NoText-Fallback"; attachment.lifetime = .keepAlways; add(attachment)
        reveal("inkGeometry", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["inkGeometry-freehand"])
        XCTAssertEqual(app.buttons["inkGeometry"].value as? String, "freehand")
        XCTAssertTrue(app.buttons["inkWidth"].exists, "Original native freehand width must remain available")
    }
}
