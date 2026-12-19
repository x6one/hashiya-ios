import XCTest
import UIKit

/// Real production reader and native overlay, with an isolated real five-page
/// PDF. No fake mask state, touch injection into models, or screenshot editing.
final class AnswerMaskUITests: XCTestCase {
    override func tearDown() { XCUIDevice.shared.orientation = .portrait; super.tearDown() }
    private func open(english: Bool, large: Bool = false) -> XCUIApplication {
        continueAfterFailure = false; XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["--test-review-entry", "--test-production-content", "--test-reduce-motion", "--test-native-menu",
            "--test-native-visibility", "--test-answer-masks", english ? "--test-appearance-light" : "--test-appearance-dark"]
        if english { app.launchArguments.append("--test-english") }
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let document = app.buttons["openNotebook-Tayya Study"]
        XCTAssertTrue(document.waitForExistence(timeout: 15)); document.tap()
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 10))
        app.buttons["fitDocumentPage"].tap()
        return app
    }
    private func count(_ item: XCUIElement, _ value: Int) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(value)), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }
    private func quiz(_ app: XCUIApplication) {
        app.buttons["workspaceActions"].tap()
        let submenu = app.buttons["studyToolsMenu"]
        XCTAssertTrue(submenu.waitForExistence(timeout: 5)); XCTAssertTrue(submenu.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(submenu.frame))
        submenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        tapCompletedNativeMenuItem(app.buttons["answerQuiz"])
        XCTAssertTrue(app.buttons["addAnswerMask"].waitForExistence(timeout: 5))
    }
    private func drag(_ canvas: XCUIElement, from: CGVector = CGVector(dx: 0.12, dy: 0.25), to: CGVector = CGVector(dx: 0.88, dy: 0.75)) {
        canvas.coordinate(withNormalizedOffset: from).press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: to))
    }
    private func create(_ app: XCUIApplication) {
        app.buttons["addAnswerMask"].tap(); drag(app.otherElements["pdfCanvas"])
        count(app.staticTexts["answerMaskCount"], 1)
        XCTAssertTrue(mask(app).waitForExistence(timeout: 5), "Require a calibrated real mask, not the unready opaque shield")
    }
    private func mask(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "answerMask-")).firstMatch
    }
    private func sourceIsSpoken(_ app: XCUIApplication) -> Bool {
        guard let root = try? app.windows.firstMatch.snapshot() else { XCTFail("Read real accessibility tree"); return false }
        var pending: [any XCUIElementSnapshot] = [root]
        while let node = pending.popLast() {
            if node.label.contains("MASKANSWER42") || (node.value as? String)?.contains("MASKANSWER42") == true { return true }
            pending.append(contentsOf: node.children)
        }
        return false
    }
    private func action(_ name: String, _ app: XCUIApplication) {
        app.buttons["answerMaskActions"].tap(); tapCompletedNativeMenuItem(app.buttons[name])
    }
    private func inkAction(_ name: String, _ app: XCUIApplication) {
        let item = app.buttons[name]
        for _ in 0..<4 {
            if item.exists && item.isHittable && app.windows.firstMatch.frame.contains(item.frame) { break }
            let rail = app.scrollViews["inkToolbar"]
            if item.exists && item.frame.minX < rail.frame.minX { rail.swipeRight() } else { rail.swipeLeft() }
        }
        XCTAssertTrue(item.isHittable); item.tap()
    }
    private func capture(_ name: String) {
        let pixels = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        pixels.name = name; pixels.lifetime = .keepAlways; add(pixels)
    }
    func testActualMaskHidesSourceUntilRevealedPersistsGradeAndKeepsLiveNativeInkHistory() {
        let app = open(english: true), canvas = app.otherElements["pdfCanvas"]
        let sourceReady = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.sourceIsSpoken(app) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [sourceReady], timeout: 10), .completed, "Ordinary PDF text must remain accessible outside quiz")
        app.buttons["inkTool"].tap()
        drag(canvas, from: CGVector(dx: 0.3, dy: 0.82), to: CGVector(dx: 0.7, dy: 0.82)); count(app.buttons["inkTool"], 1)
        let frame = canvas.frame, page = app.textFields["pageNumber"].value as? String
        quiz(app); create(app)
        XCTAssertEqual(canvas.frame, frame); XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        XCTAssertFalse(sourceIsSpoken(app), "Check ALL actual AX labels and values, not only visible static text")
        capture("F08-English-Real-PDF-Covered-Answer")
        let covered = mask(app); XCTAssertTrue(covered.isHittable); covered.tap()
        XCTAssertTrue((covered.value as? String)?.contains("MASKANSWER42") == true)
        capture("F08-English-Actual-Source-Revealed")
        action("gradeAnswerMask-known", app)
        XCTAssertFalse(sourceIsSpoken(app)); count(app.staticTexts["answerMaskCount"], 1)
        app.buttons["answerMaskResults"].tap()
        let history = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "answerMaskHistory-")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5)); history.tap()
        XCTAssertTrue(app.staticTexts["I know it: 1"].exists, "The actual persisted attempt must contribute to the displayed result")
        capture("F08-English-Real-Saved-Grading-History")
        app.buttons["closeAnswerMaskResults"].tap(); waitForNativeDismissal(of: app.buttons["closeAnswerMaskResults"])
        app.buttons["endAnswerQuiz"].tap()
        XCTAssertEqual(canvas.frame, frame); XCTAssertEqual(app.textFields["pageNumber"].value as? String, page)
        count(app.buttons["inkTool"], 1)
        inkAction("inkUndo", app); count(app.buttons["inkTool"], 0)
        inkAction("inkRedo", app); count(app.buttons["inkTool"], 1)
        drag(canvas, from: CGVector(dx: 0.3, dy: 0.68), to: CGVector(dx: 0.7, dy: 0.68)); count(app.buttons["inkTool"], 2)
        inkAction("inkUndo", app); count(app.buttons["inkTool"], 1)
        inkAction("inkRedo", app); count(app.buttons["inkTool"], 2)
        capture("F08-Actual-New-Contact-And-Original-Undo-After-Quiz")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let document = app.buttons["openNotebook-Tayya Study"]
        XCTAssertTrue(document.waitForExistence(timeout: 10)); document.tap()
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 10)); quiz(app)
        count(app.staticTexts["answerMaskCount"], 1); XCTAssertFalse(sourceIsSpoken(app))
        XCTAssertTrue(mask(app).exists)
        app.buttons["answerMaskResults"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5)); XCTAssertTrue(app.staticTexts["I know it: 1"].exists)
        capture("F08-Actual-Mask-And-Results-Reopened-From-Original-Store")
    }
    func testArabicLargeDarkMaskEditingDuplicateDeleteAndActualLandscapeSplit() {
        let app = open(english: false, large: true)
        quiz(app); create(app); XCTAssertFalse(sourceIsSpoken(app))
        capture("F08-Arabic-Largest-Text-Dark-Covered")
        mask(app).tap(); action("editAnswerMask", app)
        drag(app.otherElements["pdfCanvas"], from: CGVector(dx: 0.08, dy: 0.18), to: CGVector(dx: 0.92, dy: 0.8))
        count(app.staticTexts["answerMaskCount"], 1); XCTAssertTrue(mask(app).exists)
        action("duplicateAnswerMask", app); count(app.staticTexts["answerMaskCount"], 2)
        action("deleteAnswerMask", app)
        let confirm = app.buttons["confirmDeleteAnswerMask"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        count(app.staticTexts["answerMaskCount"], 1)
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = app.windows.firstMatch.frame; return frame.width > frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 10), .completed)
        XCTAssertTrue(mask(app).exists); XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1")
        XCTAssertFalse(sourceIsSpoken(app)); capture("F08-Arabic-Largest-Text-Dark-Actual-Landscape")
        // Largest Dynamic Type intentionally expands Notes. The separate
        // standard-size test below verifies an actual adjustable split.
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.buttons["workspaceActions"].tap(); tapCompletedNativeMenuItem(app.buttons["splitDocumentNotes"])
            XCTAssertTrue(app.textViews["splitNotes"].waitForExistence(timeout: 10))
            capture("F08-Arabic-Large-Text-Notes-Adaptation")
        }
    }
    func testActualMaskRecalibratesAfterZoomSplitResizeAndRotationWithoutMovingToAnotherPage() {
        let app = open(english: false)
        quiz(app); create(app)
        app.buttons["workspaceActions"].tap(); tapCompletedNativeMenuItem(app.buttons["splitDocumentNotes"])
        let divider = app.descendants(matching: .any)["splitDivider"].firstMatch
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        XCTAssertTrue(mask(app).exists); XCTAssertFalse(sourceIsSpoken(app))
        let before = app.otherElements["pdfCanvas"].frame
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -45, dy: -40)))
        XCTAssertNotEqual(app.otherElements["pdfCanvas"].frame.size, before.size, "The actual divider must change the reader viewport")
        capture("F08-Arabic-Dark-Actual-Resized-Notes-Split")
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = app.windows.firstMatch.frame; return frame.width > frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 10), .completed)
        XCTAssertTrue(mask(app).exists); XCTAssertFalse(sourceIsSpoken(app))
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1")
        app.otherElements["pdfCanvas"].pinch(withScale: 1.3, velocity: 1)
        XCTAssertTrue(mask(app).exists); XCTAssertFalse(sourceIsSpoken(app))
        capture("F08-Arabic-Dark-Actual-Landscape-Zoomed-Notes-Split")
        app.buttons["fitDocumentPage"].tap()
        let covered = mask(app); XCTAssertTrue(covered.isHittable); covered.tap()
        XCTAssertTrue((covered.value as? String)?.contains("MASKANSWER42") == true,
                      "The transformed mask must still reveal its actual original answer")
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1")
    }
}
