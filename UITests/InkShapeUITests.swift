import XCTest

final class InkShapeUITests: XCTestCase {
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
    func testOptInShapeAssistKeepsOpenNativeHandwritingAndUndoWorking() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-review-entry", "--test-native-menu"]
        app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 15))
        app.buttons["inkTool"].tap()
        let count = app.buttons["inkTool"], initial = Int(count.value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(initial, 0)
        reveal("inkGeometry", in: app).tap()
        let toggle = app.descendants(matching: .any).matching(identifier: "shapeAssistToggle").firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5)); XCTAssertTrue(toggle.isHittable)
        toggle.tap()
        if !app.buttons["inkGeometry-freehand"].exists { reveal("inkGeometry", in: app).tap() }
        let enabled = app.descendants(matching: .any).matching(identifier: "shapeAssistToggle").firstMatch
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        XCTAssertTrue(enabled.isSelected, "The native menu toggle must expose its checked state after enabling shape assist")
        tapCompletedNativeMenuItem(app.buttons["inkGeometry-freehand"])
        let canvas = app.otherElements["pdfCanvas"]
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.66)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.66)), withVelocity: .slow, thenHoldForDuration: 0.8)
        let stroke = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(initial + 1)), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [stroke], timeout: 10), .completed)
        XCTAssertFalse(app.buttons["confirmInkShape"].exists, "An open line must not become a closed-shape proposal")
        reveal("inkUndo", in: app).tap()
        let undone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(initial)), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [undone], timeout: 10), .completed)
        reveal("inkGeometry", in: app).tap()
        let off = app.descendants(matching: .any).matching(identifier: "shapeAssistToggle").firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5)); off.tap()
        if app.buttons["inkGeometry-freehand"].exists { tapCompletedNativeMenuItem(app.buttons["inkGeometry-freehand"]) }
    }
}
