import XCTest

final class HighlightSummaryUITests: XCTestCase {
    private func revealInk(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        let item = app.buttons[identifier]
        for _ in 0..<4 {
            if item.exists && item.isHittable && app.windows.firstMatch.frame.contains(item.frame) { return item }
            let rail = app.scrollViews["inkToolbar"]
            if item.exists && item.frame.minX < rail.frame.minX { rail.swipeRight() } else { rail.swipeLeft() }
        }
        XCTAssertTrue(item.isHittable); return item
    }
    private func count(_ item: XCUIElement, equals value: Int) {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", String(value)), object: item)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
    }
    private func highlightedDocument(english: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--test-review-entry", "--test-native-menu"] + (english ? ["--test-english"] : [])
        app.launch(); openProductionDemonstration(in: app)
        XCTAssertTrue(app.buttons["nextDocumentPage"].waitForExistence(timeout: 15)); app.buttons["nextDocumentPage"].tap()
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "2")
        app.buttons["inkTool"].tap()
        revealInk("inkBrush", in: app).tap(); tapCompletedNativeMenuItem(app.buttons["inkBrushOption-highlighter"])
        revealInk("inkGeometry", in: app).tap(); tapCompletedNativeMenuItem(app.buttons["inkGeometry-freehand"])
        let ink = app.buttons["inkTool"], initial = Int(ink.value as? String ?? "") ?? -1
        XCTAssertEqual(initial, 0, "The existing review-entry fixture creates a fresh real document on each launch")
        let canvas = app.otherElements["pdfCanvas"]
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.76)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.76)))
        count(ink, equals: 1)
        return app
    }
    private func summary(_ app: XCUIApplication) {
        app.buttons["workspaceActions"].tap()
        let submenu = app.buttons["studyToolsMenu"]
        XCTAssertTrue(submenu.waitForExistence(timeout: 5)); XCTAssertTrue(submenu.isHittable)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(submenu.frame))
        submenu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["highlightSummary"].waitForExistence(timeout: 5))
        tapCompletedNativeMenuItem(app.buttons["highlightSummary"])
        XCTAssertTrue(app.buttons["closeHighlightSummary"].waitForExistence(timeout: 10))
        let total = app.staticTexts["highlightSummaryCount"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            total.exists && total.label.compactMap(\.wholeNumberValue).reduce(0, { $0 * 10 + $1 }) == 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        let source = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "highlightSourceExcerpt-")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10), "Render actual source plus native ink before accepting the summary")
        XCTAssertFalse(app.staticTexts["highlightSummaryError"].exists)
    }
    private func capture(_ name: String) {
        let attachment = XCTAttachment(data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
    func testActualSourceJumpKeepsStrokeAndColorNameWhenTheSummaryReopens() {
        let app = highlightedDocument(), frame = app.otherElements["pdfCanvas"].frame
        app.buttons["previousDocumentPage"].tap(); XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1")
        summary(app)
        let rename = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "renameHighlightColor-")).firstMatch
        XCTAssertTrue(rename.isHittable); XCTAssertGreaterThanOrEqual(rename.frame.height, 44); rename.tap()
        let alert = app.alerts["اسم تصنيف اللون"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5)); XCTAssertEqual(alert.textFields.count, 1)
        let input = alert.textFields.firstMatch; XCTAssertEqual(input.placeholderValue, "الاسم")
        input.tap(); input.typeText("Definitions"); alert.buttons["حفظ"].tap()
        XCTAssertTrue(app.staticTexts["Definitions"].waitForExistence(timeout: 5))
        app.buttons["closeHighlightSummary"].tap()
        waitForNativeDismissal(of: app.buttons["closeHighlightSummary"])
        XCTAssertTrue(app.buttons["inkTool"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "1", "Reading or renaming summaries must not move the source reader")
        summary(app); XCTAssertTrue(app.staticTexts["Definitions"].exists)
        capture("F07-Actual-Arabic-Color-Grouped-Source-Excerpt")
        let jump = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "jumpToHighlight-")).firstMatch
        XCTAssertTrue(jump.isHittable); XCTAssertGreaterThanOrEqual(jump.frame.height, 44); jump.tap()
        count(app.textFields["pageNumber"], equals: 2)
        XCTAssertEqual(app.otherElements["pdfCanvas"].frame, frame)
        XCTAssertFalse(app.buttons["inkTarget"].exists, "A source jump must not open independent Notes")
        count(app.buttons["inkTool"], equals: 1)
        revealInk("inkUndo", in: app).tap(); count(app.buttons["inkTool"], equals: 0)
        revealInk("inkRedo", in: app).tap(); count(app.buttons["inkTool"], equals: 1)
        // The presentation focus fix must restore NEW native contact as well
        // as retain the existing Undo entries after the real summary closes.
        let canvas = app.otherElements["pdfCanvas"]
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.63)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.63)))
        count(app.buttons["inkTool"], equals: 2)
        revealInk("inkUndo", in: app).tap(); count(app.buttons["inkTool"], equals: 1)
        revealInk("inkRedo", in: app).tap(); count(app.buttons["inkTool"], equals: 2)
        capture("F07-Actual-Source-Jump-Preserves-Native-History")
    }
    func testEnglishSummaryCreatesAStoredOriginalFlashcardAndPresentsTheRealPDFShareSheet() {
        let app = highlightedDocument(english: true)
        summary(app)
        let create = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "createHighlightCard-")).firstMatch
        XCTAssertTrue(create.isHittable); create.tap()
        let answer = app.textViews["cardAnswer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        let question = "What is the key idea?"
        XCTAssertEqual(app.textViews["cardQuestion"].value as? String, question)
        answer.tap(); answer.typeText("Real source answer")
        XCTAssertTrue(app.buttons["saveFlashcard"].isEnabled); app.buttons["saveFlashcard"].tap()
        XCTAssertTrue(answer.waitForNonExistence(timeout: 5))
        app.buttons["closeHighlightSummary"].tap()
        waitForNativeDismissal(of: app.buttons["closeHighlightSummary"])
        app.buttons["workspaceActions"].tap(); tapCompletedNativeMenuItem(app.buttons["openFlashcards"])
        let reveal = app.buttons["revealFlashcard-" + question]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5)); reveal.tap()
        XCTAssertTrue(app.staticTexts["Real source answer"].waitForExistence(timeout: 5), "The existing FlashcardStore must reopen the saved card")
        capture("F07-English-Card-Reopened-From-Existing-Store")
        app.navigationBars.buttons["Done"].tap(); XCTAssertTrue(reveal.waitForNonExistence(timeout: 5))
        summary(app); capture("F07-Actual-English-Source-Summary")
        let export = app.buttons["exportHighlightSummary"]
        XCTAssertTrue(export.isEnabled); export.tap()
        // UIActivityViewController hosts its actual actions in a system remote
        // view. Its own root identifier is not exported to that AX hierarchy.
        let share = app.otherElements["ActivityListView"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertFalse(share.frame.isEmpty); XCTAssertTrue(app.windows.firstMatch.frame.intersects(share.frame))
        let caption = share.descendants(matching: .any).matching(identifier: "LP.CaptionBar.TopCaption").firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 10)); XCTAssertTrue(caption.label.hasPrefix("Tayya-Highlights-"))
        XCTAssertTrue(share.navigationBars["UIActivityContentView"].exists)
        let actions = share.collectionViews["activityCollectionView"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            actions.exists && actions.cells.matching(identifier: "actionGroupCell").count > 0
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, "Require actual native activity actions, not a placeholder export view")
        XCTAssertTrue(actions.cells.matching(NSPredicate(format: "identifier == %@ AND label == %@", "actionGroupCell", "Save to Files")).firstMatch.exists)
        capture("F07-Actual-English-Native-PDF-Sharing")
    }
}
