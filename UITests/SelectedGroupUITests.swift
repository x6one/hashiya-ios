import XCTest

final class SelectedGroupUITests: XCTestCase {
    private func reveal(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let element = app.buttons[identifier]
        for _ in 0..<4 {
            if element.exists && element.isHittable && app.windows.firstMatch.frame.contains(element.frame) { return element }
            let rail = identifier.hasPrefix("selection") || identifier == "selectedInkActions"
                ? app.scrollViews.containing(.button, identifier: "selectedInkActions").firstMatch : app.scrollViews["inkToolbar"]
            if element.exists && element.frame.minX < rail.frame.minX { rail.swipeRight() }
            else { rail.swipeLeft() }
        }
        XCTAssertTrue(element.isHittable)
        return element
    }
    private func waitCount(_ element: XCUIElement, _ count: Int) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(count)), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }
    private func action(_ name: String, in app: XCUIApplication) {
        reveal("selectedInkActions", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["selectionAction-" + name])
    }
    func testSelectedGroupRotationCopyPasteAndUndoUseRealDocumentControls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-review-entry", "--test-native-menu"]
        app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 15))
        app.buttons["inkTool"].tap()
        let count = app.buttons["inkTool"], initial = Int(count.value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(initial, 0)
        reveal("inkGeometry", in: app).tap()
        tapCompletedNativeMenuItem(app.buttons["inkGeometry-line"])
        let canvas = app.otherElements["pdfCanvas"], frame = canvas.frame
        let page = app.textFields["pageNumber"].value as? String
        let middle = CGVector(dx: 0.5, dy: 0.66)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.66)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.66)))
        waitCount(count, initial + 1)
        app.buttons["selectTool"].tap()
        canvas.coordinate(withNormalizedOffset: middle).tap()
        let selection = app.buttons["straightenSelectedInk"]
        XCTAssertTrue(selection.waitForExistence(timeout: 5)); XCTAssertTrue(selection.isEnabled)
        action("rotate-right", in: app)
        XCTAssertTrue(selection.isEnabled)
        action("copy", in: app); action("paste", in: app)
        waitCount(count, initial + 2)
        XCTAssertTrue(selection.isEnabled, "Pasted ink must remain selected for immediate repositioning")
        reveal("selectionUndo", in: app).tap(); waitCount(count, initial + 1)
        reveal("selectionUndo", in: app).tap(); waitCount(count, initial + 1)
        reveal("selectionUndo", in: app).tap(); waitCount(count, initial)
        reveal("selectionRedo", in: app).tap(); waitCount(count, initial + 1)
        reveal("selectionRedo", in: app).tap(); waitCount(count, initial + 1)
        reveal("selectionRedo", in: app).tap(); waitCount(count, initial + 2)
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        XCTAssertEqual(canvas.frame, frame)
        app.buttons["inkTool"].tap()
        let screenshot = XCUIScreen.main.screenshot()
        let ink = CGRect(x: frame.minX + frame.width * 0.3, y: frame.minY + frame.height * 0.6,
                         width: frame.width * 0.4, height: frame.height * 0.15)
        XCTAssertGreaterThan(nativeGreenInkPixels(in: screenshot.image, frame: ink), 20, "Edited ink must be visible after deselection")
        let attachment = XCTAttachment(data: screenshot.pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = "F04-Rotated-Group-Offset-Paste"; attachment.lifetime = .keepAlways; add(attachment)
    }
}
