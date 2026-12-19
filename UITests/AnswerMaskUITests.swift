import XCTest
import UIKit

/// Real production reader and native overlay, with an isolated real five-page
/// PDF. No fake mask state, touch injection into models, or screenshot editing.
final class AnswerMaskUITests: XCTestCase {
    private var answerFrame = CGRect.zero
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
        if large {
            let answer = app.staticTexts["MASKANSWER42"].firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 10))
            answerFrame = answer.frame
            XCTAssertTrue(app.otherElements["pdfCanvas"].frame.contains(answerFrame), "The real native source word must be visible before covering it")
        }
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
        revealMenuItem("answerQuiz", in: app, siblings: ["studyToolbarSettings", "studyLaserToggle", "highlightSummary"])
        tapNativeAction(app.buttons["answerQuiz"])
        XCTAssertTrue(app.buttons["addAnswerMask"].waitForExistence(timeout: 5))
    }
    private func drag(_ canvas: XCUIElement, from: CGVector = CGVector(dx: 0.12, dy: 0.25), to: CGVector = CGVector(dx: 0.88, dy: 0.75)) {
        canvas.coordinate(withNormalizedOffset: from).press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: to))
    }
    private func create(_ app: XCUIApplication, exactAnswer: Bool = false) {
        app.buttons["addAnswerMask"].tap()
        if exactAnswer { coverActualAnswer(in: app, padding: 12) }
        else { drag(app.otherElements["pdfCanvas"]) }
        count(app.staticTexts["answerMaskCount"], 1)
        XCTAssertTrue(mask(app).waitForExistence(timeout: 5), "Require a calibrated real mask, not the unready opaque shield")
    }
    private func coverActualAnswer(in app: XCUIApplication, padding: CGFloat) {
        // UIKit chrome grows with Dynamic Type, but PDF glyphs keep native
        // source coordinates. The old viewport fractions covered blank paper
        // ABOVE the word at largest text (original failure video proves this).
        let rectangle = answerFrame.insetBy(dx: -padding, dy: -padding)
            .intersection(app.otherElements["pdfCanvas"].frame.insetBy(dx: 2, dy: 2))
        XCTAssertTrue(rectangle.contains(answerFrame)); XCTAssertFalse(rectangle.isEmpty)
        let window = app.windows.firstMatch, origin = window.frame.origin
        let start = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: rectangle.minX - origin.x, dy: rectangle.minY - origin.y))
        let end = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: rectangle.maxX - origin.x, dy: rectangle.maxY - origin.y))
        start.press(forDuration: 0.1, thenDragTo: end)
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
        app.buttons["answerMaskActions"].tap()
        revealMenuItem(name, in: app, siblings: ["gradeAnswerMask-known", "gradeAnswerMask-review", "gradeAnswerMask-unknown", "editAnswerMask", "duplicateAnswerMask", "deleteAnswerMask"])
        tapNativeAction(app.buttons[name])
    }
    private func tapNativeAction(_ item: XCUIElement) {
        // isHittable means SOME point is reachable, not that the center of an
        // unclipped AX rectangle lies inside the popover. Use XCTest's actual
        // visible hit point; the old forced center only dismissed iPad menus.
        XCTAssertTrue(item.exists); XCTAssertTrue(item.isEnabled); XCTAssertTrue(item.isHittable)
        item.tap()
        let result = observeNativeMenuAbsence(of: item)
        XCTAssertTrue(result.absent, "Keep the same native five-second dismissal contract")
        XCTAssertTrue(result.foreground)
    }
    private func revealMenuItem(_ identifier: String, in app: XCUIApplication, siblings: [String]) {
        // At largest Dynamic Type the fourth submenu row is below the native
        // list's clipping rectangle even on iPad. A window-contained AX frame
        // alone allowed a tap BELOW the popover, dismissing it without action.
        let identifiers = siblings + [identifier]
        let nativeLists = app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex + app.scrollViews.allElementsBoundByIndex
        let viewport = nativeLists.first { list in
            list.buttons.matching(NSPredicate(format: "identifier IN %@", identifiers)).count > 0
        }
        let item = app.buttons[identifier]
        for _ in 0..<4 {
            if let row = try? item.snapshot(), row.isEnabled, !row.frame.isEmpty,
               app.windows.firstMatch.frame.contains(row.frame), item.isHittable,
               viewport.map({ $0.frame.contains(row.frame) }) ?? true {
                return
            }
            // The collection's AX frame can describe its full scroll content,
            // not the shorter popover clip. Start a real scroll on a currently
            // hittable sibling instead of the off-popover content center.
            let anchor = identifiers.map { app.buttons[$0] }.first { node in
                node.exists && node.isHittable && app.windows.firstMatch.frame.contains(node.frame)
            }
            guard let scrollTarget = anchor ?? viewport else {
                XCTFail("Require the actual native menu scroll viewport before touching a clipped row"); return
            }
            if let viewport, item.exists && item.frame.minY < viewport.frame.minY { scrollTarget.swipeDown() }
            else { scrollTarget.swipeUp() }
        }
        XCTFail("The complete native menu action must be inside its own viewport")
    }
    private func reopenDocument(_ app: XCUIApplication) {
        // The real Continue card explicitly names the same last-opened book.
        // Its verified visible target avoids full-screen swipes oscillating
        // over the grid card. Reopen/source/mask/grade assertions stay intact.
        let document = app.buttons["continueNotebook"]
        XCTAssertTrue(document.waitForExistence(timeout: 10)); XCTAssertTrue(document.label.contains("Tayya Study"))
        XCTAssertTrue(document.isHittable); XCTAssertTrue(app.windows.firstMatch.frame.contains(document.frame))
        document.tap()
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
        app.buttons["nextDocumentPage"].tap(); count(app.textFields["pageNumber"], 2)
        app.buttons["answerMaskResults"].tap()
        let history = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "answerMaskHistory-")).firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5)); history.tap()
        XCTAssertTrue(app.staticTexts["I know it: 1"].exists, "The actual persisted attempt must contribute to the displayed result")
        capture("F08-English-Real-Saved-Grading-History")
        let source = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "openAnswerMaskSource-")).firstMatch
        XCTAssertTrue(source.isHittable); source.tap()
        waitForNativeDismissal(of: app.buttons["closeAnswerMaskResults"])
        count(app.textFields["pageNumber"], 1); XCTAssertFalse(sourceIsSpoken(app), "A source jump must not automatically reveal the answer")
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
        reopenDocument(app)
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 10)); quiz(app)
        count(app.staticTexts["answerMaskCount"], 1); XCTAssertFalse(sourceIsSpoken(app))
        XCTAssertTrue(mask(app).exists)
        app.buttons["answerMaskResults"].tap()
        XCTAssertTrue(history.waitForExistence(timeout: 5)); XCTAssertTrue(app.staticTexts["I know it: 1"].exists)
        capture("F08-Actual-Mask-And-Results-Reopened-From-Original-Store")
    }
    func testArabicLargeDarkMaskEditingDuplicateDeleteAndActualLandscapeSplit() {
        let app = open(english: false, large: true)
        quiz(app); create(app, exactAnswer: true); XCTAssertFalse(sourceIsSpoken(app))
        capture("F08-Arabic-Largest-Text-Dark-Covered")
        mask(app).tap(); action("editAnswerMask", app)
        coverActualAnswer(in: app, padding: 20)
        count(app.staticTexts["answerMaskCount"], 1); XCTAssertTrue(mask(app).exists)
        action("duplicateAnswerMask", app); count(app.staticTexts["answerMaskCount"], 2)
        action("deleteAnswerMask", app)
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let confirmations = sheet.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "confirmDeleteAnswerMask", "حذف القناع"))
            .allElementsBoundByIndex.filter { $0.buttons.matching(identifier: "confirmDeleteAnswerMask").count == 0 }
        XCTAssertEqual(confirmations.count, 1, "SwiftUI exports both a wrapper and its actual child button with the same ID; require one native leaf in the real sheet")
        guard let confirm = confirmations.first else { return }
        XCTAssertTrue(confirm.isHittable); confirm.tap()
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
        let sidebar = app.buttons["togglePageSidebar"].exists
        if sidebar { XCTAssertTrue(app.images["pagePreview-1"].waitForExistence(timeout: 10)) }
        quiz(app); create(app)
        if !sidebar { app.buttons["documentPages"].tap() }
        XCTAssertTrue(app.images["concealedPagePreview-1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.images["pagePreview-1"].exists, "A covered answer must not remain visible in an original page preview")
        if !sidebar {
            app.buttons["openDocumentPage-1"].tap(); waitForNativeDismissal(of: app.buttons["openDocumentPage-1"])
        }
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
        let beforeZoom = mask(app).frame.width
        app.otherElements["pdfCanvas"].pinch(withScale: 1.3, velocity: 1)
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.mask(app).frame.width > beforeZoom * 1.05 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 10), .completed,
                       "The actual mask geometry must prove the native PDF really zoomed, not merely accept a gesture command")
        XCTAssertTrue(mask(app).exists); XCTAssertFalse(sourceIsSpoken(app))
        capture("F08-Arabic-Dark-Actual-Landscape-Zoomed-Notes-Split")
        app.buttons["fitDocumentPage"].tap()
        let covered = mask(app); XCTAssertTrue(covered.isHittable); covered.tap()
        XCTAssertTrue((covered.value as? String)?.contains("MASKANSWER42") == true,
                      "The transformed mask must still reveal its actual original answer")
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1")
        app.buttons["endAnswerQuiz"].tap()
        if !sidebar { app.buttons["documentPages"].tap() }
        XCTAssertTrue(app.images["pagePreview-1"].waitForExistence(timeout: 10), "Ordinary previews must return without modifying their cache or original PDF")
        XCTAssertFalse(app.images["concealedPagePreview-1"].exists)
    }
    func testOrdinaryReaderReallyZoomsAfterTheSameSplitResizeAndRotationWithoutQuiz() {
        // Positive control for the actual PDF zoom requirement, not a mock
        // scale value. Distinguish reader-wide behavior from mask interception.
        let app = open(english: false)
        app.buttons["workspaceActions"].tap(); tapCompletedNativeMenuItem(app.buttons["splitDocumentNotes"])
        let divider = app.descendants(matching: .any)["splitDivider"].firstMatch
        XCTAssertTrue(divider.waitForExistence(timeout: 5))
        let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: -45, dy: -40)))
        XCUIDevice.shared.orientation = .landscapeLeft
        let rotated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = app.windows.firstMatch.frame; return frame.width > frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: 10), .completed)
        let word = app.staticTexts["MASKANSWER42"].firstMatch
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        let before = word.frame.width; XCTAssertGreaterThan(before, 0)
        capture("F08-Actual-Read-Only-PDF-Before-Control-Pinch")
        app.otherElements["pdfCanvas"].pinch(withScale: 1.3, velocity: 1)
        let zoomed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in word.frame.width > before * 1.05 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [zoomed], timeout: 10), .completed,
                       "The real native source glyphs must enlarge in the ordinary reader under the same gesture and split layout")
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1")
        capture("F08-Actual-Read-Only-PDF-After-Control-Pinch")
    }
}
