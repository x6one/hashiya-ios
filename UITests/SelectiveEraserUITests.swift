import XCTest

final class SelectiveEraserUITests: XCTestCase {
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
    private func waitCount(_ element: XCUIElement, _ count: Int) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(count)), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed)
    }
    func testActualMarkerOnlyEraserKeepsPenAndUndoRestoresMarker() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-review-entry", "--test-native-menu"]
        app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 15))
        app.buttons["inkTool"].tap()
        let count = app.buttons["inkTool"]
        let initial = Int(count.value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(initial, 0)
        let canvas = app.otherElements["pdfCanvas"]
        let page = app.textFields["pageNumber"].value as? String
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.66))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.66))
        reveal("inkGeometry", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["inkGeometry-line"])
        start.press(forDuration: 0.1, thenDragTo: end)
        waitCount(count, initial + 1)
        reveal("inkGeometry", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["inkGeometry-highlighter"])
        start.press(forDuration: 0.1, thenDragTo: end)
        waitCount(count, initial + 2)
        reveal("inkBrush", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["inkBrushOption-highlightEraser"])
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.58)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74)))
        waitCount(count, initial + 1)
        reveal("inkUndo", in: app).tap()
        waitCount(count, initial + 2)
        reveal("inkRedo", in: app).tap()
        waitCount(count, initial + 1)
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "F02-Production-Marker-Only-Eraser"; shot.lifetime = .keepAlways
        add(shot)
    }
}
