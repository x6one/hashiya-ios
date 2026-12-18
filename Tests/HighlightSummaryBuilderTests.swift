import XCTest
import PDFKit
import PencilKit
import UIKit
@testable import Hashiya

final class HighlightSummaryBuilderTests: XCTestCase {
    @MainActor private func fixture() throws -> (PDFDocument, PDFPage, PKStroke) {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).pdfData { context in
            context.beginPage()
            ("Definition" as NSString).draw(at: CGPoint(x: 30, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
        let document = try XCTUnwrap(PDFDocument(data: data)), page = try XCTUnwrap(document.page(at: 0))
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 30, y: 50), to: CGPoint(x: 130, y: 50),
            ink: PKInk(.marker, color: .yellow), width: 12, creationDate: Date(timeIntervalSince1970: 10)))
        return (document, page, stroke)
    }
    @MainActor func testIndexUsesActualMarkerKindAndNeverWritesTheOriginalDrawingOrPDF() throws {
        let (document, page, marker) = try fixture()
        var pen = marker; pen.ink = PKInk(.pen, color: .yellow)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.pdf")
        try XCTUnwrap(document.dataRepresentation()).write(to: source)
        let pdf = try Data(contentsOf: source), text = page.string
        let bytes = PKDrawing(strokes: [pen, marker]).dataRepresentation()
        let result = try HighlightSummaryBuilder.build(pageID: UUID(), page: page, drawingData: bytes,
            canvasBounds: CGRect(x: 0, y: 0, width: 600, height: 800), sourceVisualKey: "original-source", cache: nil)
        XCTAssertEqual(result.rows.count, 1); XCTAssertEqual(result.rows.first?.indices, [1])
        XCTAssertEqual(result.rows.first?.visualKey.utf8.count, 64, "The actual native cache keeps a bounded SHA256 key")
        XCTAssertNil(result.rows.first?.snippet); XCTAssertFalse(result.trustedSourceLinks)
        XCTAssertEqual(try Data(contentsOf: source), pdf)
        XCTAssertEqual(page.string, text); XCTAssertTrue(document.page(at: 0) === page); XCTAssertEqual(document.pageCount, 1)
        XCTAssertEqual(try PKDrawing(data: bytes).strokes.count, 2)
        XCTAssertEqual(result.drawingDigest, PDFTextHighlighter.digest(bytes))
    }
    @MainActor func testSourceWordsRequireMatchingPageDrawingAndNativeSourceFingerprints() throws {
        let (document, page, marker) = try fixture()
        let pageID = UUID(), bytes = PKDrawing(strokes: [marker]).dataRepresentation()
        let link = TextHighlightLink(groupID: UUID(), strokeIndex: 0, snippet: "Definition",
            sourceRange: TextHighlightSourceRange(NSRange(location: 0, length: 10)),
            sourceBox: TextHighlightSourceBox(CGRect(x: 30, y: 40, width: 100, height: 24)))
        let valid = TextHighlightPageCache(pageID: pageID, drawingDigest: PDFTextHighlighter.digest(bytes),
            sourceDigest: try PDFTextHighlighter.sourceDigest(page), links: [link])
        func build(_ cache: TextHighlightPageCache) throws -> HighlightSummaryBuilder.Snapshot {
            try HighlightSummaryBuilder.build(pageID: pageID, page: page, drawingData: bytes,
                canvasBounds: CGRect(x: 0, y: 0, width: 600, height: 800), sourceVisualKey: "source", cache: cache)
        }
        let trusted = try build(valid)
        XCTAssertTrue(trusted.trustedSourceLinks); XCTAssertEqual(trusted.rows.first?.snippet, "Definition")
        var variants: [TextHighlightPageCache] = []
        var invalid = valid; invalid.pageID = UUID(); variants.append(invalid)
        invalid = valid; invalid.drawingDigest = String(repeating: "0", count: 64); variants.append(invalid)
        invalid = valid; invalid.sourceDigest = String(repeating: "1", count: 64); variants.append(invalid)
        invalid = valid; invalid.links[0].strokeIndex = 20; variants.append(invalid)
        for cache in variants {
            let result = try build(cache)
            XCTAssertEqual(result.rows.count, 1); XCTAssertNil(result.rows.first?.snippet)
            XCTAssertFalse(result.trustedSourceLinks, "Stale metadata must fall back to a visual excerpt, never a different word")
        }
        XCTAssertTrue(document.page(at: 0) === page)
    }
    @MainActor func testNativeMoveAndUndoKeepSeparateUnchangedExcerptKeys() throws {
        let (document, page, first) = try fixture()
        var second = first; second.transform = CGAffineTransform(translationX: 300, y: 300)
        let pageID = UUID()
        func keys(_ strokes: [PKStroke]) throws -> [String] {
            try HighlightSummaryBuilder.build(pageID: pageID, page: page, drawingData: PKDrawing(strokes: strokes).dataRepresentation(),
                canvasBounds: CGRect(x: 0, y: 0, width: 600, height: 800), sourceVisualKey: "source", cache: nil).rows.map(\.visualKey)
        }
        let initial = try keys([first, second])
        var moved = first; moved.transform = CGAffineTransform(translationX: 10, y: 0)
        let changed = try keys([moved, second])
        XCTAssertNotEqual(changed.first, initial.first); XCTAssertEqual(changed.last, initial.last)
        XCTAssertEqual(try keys([second]).first, initial.last)
        XCTAssertEqual(try keys([first, second]), initial)
        XCTAssertTrue(document.page(at: 0) === page)
    }
}
