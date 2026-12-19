import XCTest
import PDFKit
import UIKit
@testable import Hashiya

final class AnswerMaskAccessibleTextTests: XCTestCase {
    @MainActor private func fixture() throws -> (PDFDocument, PDFPage) {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).pdfData { context in
            context.beginPage()
            ("PUBLIC SECRET" as NSString).draw(at: CGPoint(x: 70, y: 300), withAttributes: [.font: UIFont.systemFont(ofSize: 28)])
        }
        let document = try XCTUnwrap(PDFDocument(data: data))
        return (document, try XCTUnwrap(document.page(at: 0)))
    }
    @MainActor func testARevealedRegionCannotSpeakAnotherCoveredWord() throws {
        let (document, page) = try fixture(); defer { _ = document }
        let text = try XCTUnwrap(page.string) as NSString
        XCTAssertEqual(page.numberOfCharacters, text.length, "Prove this native fixture has a usable character-coordinate mapping")
        let secret = try XCTUnwrap(page.selection(for: text.range(of: "SECRET"))).bounds(for: page).insetBy(dx: -1, dy: -1)
        let spoken = try XCTUnwrap(AnswerMaskAccessibleText.text(on: page, revealed: page.bounds(for: .mediaBox), covered: [secret]))
        XCTAssertTrue(spoken.contains("PUBLIC")); XCTAssertFalse(spoken.contains("SECRET"))
        XCTAssertTrue(try XCTUnwrap(AnswerMaskAccessibleText.text(on: page, revealed: page.bounds(for: .mediaBox), covered: [])).contains("SECRET"))
    }
    @MainActor func testPartiallyRevealedTextAnnotationsCannotLeakTheirWholeContents() throws {
        let (document, page) = try fixture(); defer { _ = document }
        let bounds = CGRect(x: 80, y: 100, width: 200, height: 60)
        let note = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        note.contents = "ANNOTATION SECRET"; page.addAnnotation(note)
        XCTAssertEqual(note.type, "FreeText", "Characterize the real native property rather than assuming enum raw values match it")
        XCTAssertEqual(PDFAnnotationSubtype.freeText.rawValue, "/FreeText")
        XCTAssertTrue(note.shouldDisplay)
        let partial = CGRect(x: 80, y: 100, width: 100, height: 60)
        XCTAssertFalse((AnswerMaskAccessibleText.text(on: page, revealed: partial, covered: []) ?? "").contains("ANNOTATION SECRET"))
        XCTAssertFalse((AnswerMaskAccessibleText.text(on: page, revealed: bounds, covered: [partial]) ?? "").contains("ANNOTATION SECRET"))
        XCTAssertTrue(try XCTUnwrap(AnswerMaskAccessibleText.text(on: page, revealed: bounds, covered: [])).contains("ANNOTATION SECRET"))
    }
    @MainActor func testFullyCoveredOrEmptyRegionsExposeNoAnswer() throws {
        let (document, page) = try fixture(); defer { _ = document }
        let full = page.bounds(for: .mediaBox)
        XCTAssertNil(AnswerMaskAccessibleText.text(on: page, revealed: full, covered: [full]))
        XCTAssertNil(AnswerMaskAccessibleText.text(on: page, revealed: .zero, covered: []))
    }
}
