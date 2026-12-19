import XCTest

final class StudyToolbarUITests: XCTestCase {
    private func open() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--test-review-entry", "--test-native-menu"]
        app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 15))
        return app
    }
    private func openStudyMenu(_ app: XCUIApplication) {
        app.buttons["workspaceActions"].tap()
        let submenu = app.buttons["studyToolsMenu"]
        XCTAssertTrue(submenu.waitForExistence(timeout: 5)); XCTAssertTrue(submenu.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(submenu.frame))
        submenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["studyToolbarSettings"].waitForExistence(timeout: 5),
                      "Opening a submenu must reveal its actions; it is not a completed leaf action")
    }
    private func settings(_ app: XCUIApplication) {
        openStudyMenu(app)
        tapCompletedNativeMenuItem(app.buttons["studyToolbarSettings"])
        XCTAssertTrue(app.buttons["closeStudySettings"].waitForExistence(timeout: 5))
    }
    private func selectPlacement(_ title: String, in app: XCUIApplication) {
        app.buttons["studyToolbarPlacement"].tap()
        // A standard Picker option has a visible native label, not the custom
        // action identifier required by tapCompletedNativeMenuItem.
        let option = app.buttons[title]
        XCTAssertTrue(option.waitForExistence(timeout: 5)); XCTAssertTrue(option.isEnabled); XCTAssertTrue(option.isHittable)
        XCTAssertEqual(option.label, title); XCTAssertTrue(app.windows.firstMatch.frame.contains(option.frame))
        option.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(option.waitForNonExistence(timeout: 5))
    }
    private func setNativeSwitch(_ identifier: String, to enabled: Bool, in app: XCUIApplication) {
        let control = app.switches[identifier]
        XCTAssertTrue(control.exists); XCTAssertTrue(control.isEnabled); XCTAssertTrue(control.isHittable)
        XCTAssertEqual(control.value as? String, enabled ? "0" : "1")
        let frame = control.frame
        XCTAssertTrue(app.windows.firstMatch.frame.contains(frame)); XCTAssertGreaterThanOrEqual(frame.width, 44)
        // This fixture uses the system's LTR native Form, including when the
        // app's text is Arabic. Its AX Switch spans the label AND the pill.
        // Recorded tap(372,580.5) hit blank label space; the actual iPad pill
        // was at the trailing edge. Touch that real control, not the row center.
        control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -22, dy: 0)).tap()
        XCTAssertEqual(control.value as? String, enabled ? "1" : "0", "The actual native preference must change before dismissing settings")
    }
    private func expose(_ item: XCUIElement, in app: XCUIApplication, upwards: Bool = true) {
        for _ in 0..<4 {
            if item.exists && item.isHittable { return }
            if upwards { app.swipeUp() } else { app.swipeDown() }
        }
        XCTAssertTrue(item.isHittable)
    }
    private func revealInk(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let item = app.buttons[identifier]
        for _ in 0..<4 {
            if item.exists && item.isHittable && app.windows.firstMatch.frame.contains(item.frame) { return item }
            let rail = app.scrollViews["inkToolbar"]
            if item.exists && item.frame.minX < rail.frame.minX { rail.swipeRight() } else { rail.swipeLeft() }
        }
        XCTAssertTrue(item.isHittable); return item
    }
    private func count(_ element: XCUIElement, equals value: Int) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(value)), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }
    func testRealLaserCannotCreateInkOrConsumeUndoAndRestoresOriginalPen() {
        let app = open(); app.buttons["inkTool"].tap()
        let canvas = app.otherElements["pdfCanvas"], frame = canvas.frame
        let page = app.textFields["pageNumber"].value as? String
        let originalCount = Int(app.buttons["inkTool"].value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(originalCount, 0)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.76)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.76)))
        count(app.buttons["inkTool"], equals: originalCount + 1)
        let brush = app.buttons["inkBrush"].value as? String
        let width = app.buttons["inkWidth"].value as? String
        let inkCount = app.buttons["inkTool"].value as? String
        let undoEnabled = app.buttons["inkUndo"].isEnabled
        XCTAssertTrue(undoEnabled, "The pointer must preserve an actual existing ink undo, not only an empty history")
        let redoEnabled = app.buttons["inkRedo"].isEnabled
        openStudyMenu(app); tapCompletedNativeMenuItem(app.buttons["studyLaserToggle"])
        let pointer = app.otherElements["studyLaserSurface"]
        XCTAssertTrue(pointer.waitForExistence(timeout: 5))
        pointer.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).press(forDuration: 0.1,
            thenDragTo: pointer.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        XCTAssertEqual(app.buttons["inkTool"].value as? String, inkCount)
        XCTAssertEqual(app.buttons["inkUndo"].isEnabled, undoEnabled)
        XCTAssertEqual(app.buttons["inkRedo"].isEnabled, redoEnabled)
        XCTAssertEqual(canvas.frame, frame); XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        openStudyMenu(app); tapCompletedNativeMenuItem(app.buttons["studyLaserToggle"])
        XCTAssertFalse(pointer.exists)
        XCTAssertEqual(app.buttons["inkBrush"].value as? String, brush)
        XCTAssertEqual(app.buttons["inkWidth"].value as? String, width)
        revealInk("inkUndo", in: app).tap(); count(app.buttons["inkTool"], equals: originalCount)
        revealInk("inkRedo", in: app).tap(); count(app.buttons["inkTool"], equals: originalCount + 1)
        // A live contact after leaving the pointer proves native input was
        // restored as well as its toolbar state and existing undo history.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.63)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.63)))
        count(app.buttons["inkTool"], equals: originalCount + 2)
        revealInk("inkUndo", in: app).tap(); count(app.buttons["inkTool"], equals: originalCount + 1)
    }
    func testSubjectSelectionSurvivesRelaunchAndDefaultPensRemainAvailable() {
        let app = open(); settings(app)
        let add = app.buttons["addStudyPenGroup"]; expose(add, in: app); add.tap()
        let alert = app.alerts["اسم مجموعة الأقلام"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5)); XCTAssertEqual(alert.textFields.count, 1)
        let name = alert.textFields.firstMatch
        XCTAssertEqual(name.placeholderValue, "اسم المادة")
        name.tap(); name.typeText("Physics review")
        app.alerts.buttons["حفظ"].tap()
        app.buttons["closeStudySettings"].tap(); app.buttons["inkTool"].tap()
        XCTAssertEqual(app.buttons["favoritePens"].value as? String, "Physics review")
        app.terminate(); app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 15)); app.buttons["inkTool"].tap()
        XCTAssertEqual(app.buttons["favoritePens"].value as? String, "Physics review")
        settings(app)
        let original = app.buttons["studyPenGroup-default"]; expose(original, in: app); original.tap()
        app.buttons["closeStudySettings"].tap()
        XCTAssertEqual(app.buttons["favoritePens"].value as? String, "الافتراضية")
        app.buttons["favoritePens"].tap()
        for slot in 0..<3 { XCTAssertTrue(app.buttons["usePenPreset-\(slot)"].waitForExistence(timeout: 5)) }
    }
    func testTopPlacementAndHandednessKeepActualDocumentSizePageAndLiveUndo() {
        let app = open(); app.buttons["inkTool"].tap()
        let canvas = app.otherElements["pdfCanvas"], original = canvas.frame
        let page = app.textFields["pageNumber"].value as? String
        let baseline = Int(app.buttons["inkTool"].value as? String ?? "") ?? -1
        XCTAssertGreaterThanOrEqual(baseline, 0)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.76)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.76)))
        count(app.buttons["inkTool"], equals: baseline + 1)
        settings(app); selectPlacement("أعلى", in: app)
        let left = app.switches["studyLeftHanded"]
        XCTAssertEqual(left.value as? String, "0"); setNativeSwitch("studyLeftHanded", to: true, in: app)
        app.buttons["closeStudySettings"].tap()
        XCTAssertEqual(canvas.frame.size, original.size)
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        XCTAssertLessThanOrEqual(app.buttons["inkTool"].frame.maxY, canvas.frame.minY)
        XCTAssertLessThan(app.buttons["inkTool"].frame.midX, app.buttons["documentPages"].frame.midX)
        count(app.buttons["inkTool"], equals: baseline + 1)
        revealInk("inkUndo", in: app).tap(); count(app.buttons["inkTool"], equals: baseline)
        revealInk("inkRedo", in: app).tap(); count(app.buttons["inkTool"], equals: baseline + 1)
        settings(app); selectPlacement("أسفل", in: app)
        setNativeSwitch("studyLeftHanded", to: false, in: app); app.buttons["closeStudySettings"].tap()
        XCTAssertEqual(canvas.frame, original)
        settings(app); setNativeSwitch("studyHideWhileReading", to: true, in: app); app.buttons["closeStudySettings"].tap()
        app.buttons["inkTool"].tap()
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "focused"), object: app.buttons["focusToggle"])
        XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 10), .completed)
        XCTAssertFalse(app.buttons["inkTool"].exists, "Reading preference must actually hide the secondary chrome")
        app.buttons["focusToggle"].tap()
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 5), "The existing visible restore control must bring every core tool back")
        count(app.buttons["inkTool"], equals: baseline + 1)
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        settings(app); setNativeSwitch("studyHideWhileReading", to: false, in: app); app.buttons["closeStudySettings"].tap()
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "F06-Actual-Preserved-Editor-After-Toolbar-Move"; attachment.lifetime = .keepAlways; add(attachment)
    }

}
