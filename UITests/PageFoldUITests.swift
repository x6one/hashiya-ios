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
    }
}
