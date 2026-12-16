import XCTest

final class PageFoldUITests: XCTestCase {
    func testFoldingPageKeepsReadingPositionAndOffersCategories() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--test-review-entry"]
        app.launch()
        openProductionDemonstration(in: app)
        let next = app.buttons["nextDocumentPage"]
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        next.tap()
        let page = app.textFields["pageNumber"]
        XCTAssertEqual(page.value as? String, "2")
        let fold = app.buttons["pageFoldMenu"]
        XCTAssertTrue(fold.isHittable)
        XCTAssertGreaterThanOrEqual(fold.frame.height, 44)
        fold.tap()
        XCTAssertEqual(fold.value as? String, "مطوية")
        fold.tap()
        XCTAssertEqual(fold.value as? String, "مطوية", "Repeated primary action is idempotent")
        fold.press(forDuration: 1)
        let important = app.buttons["pageFoldCategory-important"]
        XCTAssertTrue(important.waitForExistence(timeout: 5))
        XCTAssertTrue(important.isHittable)
        important.tap()
        XCTAssertEqual(page.value as? String, "2", "Folding does not navigate or recreate the PDF")
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = "F01-Production-Folded-Page"
        image.lifetime = .keepAlways
        add(image)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["createNotebook"].waitForExistence(timeout: 10))
        let browser = app.buttons["openPageFolds"]
        let filters = app.scrollViews.containing(.button, identifier: "openPageFolds").firstMatch
        for _ in 0..<3 {
            if browser.isHittable { break }
            filters.swipeLeft()
        }
        XCTAssertTrue(browser.isHittable)
        browser.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pageFold-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("مهمة"))
        row.tap()
        XCTAssertTrue(app.buttons["nextDocumentPage"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["pageNumber"].value as? String, "2")
        XCTAssertEqual(app.buttons["pageFoldMenu"].value as? String, "مطوية")
    }
}
