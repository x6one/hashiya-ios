import XCTest
import PDFKit
import PencilKit
import UIKit
@testable import Hashiya

final class HighlightSummaryPDFTests: XCTestCase {
    @MainActor private func fixture() throws -> (URL, URL, UIImage) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("original.pdf")
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).pdfData { context in
            context.beginPage()
            ("Definition تعريف مهم" as NSString).draw(at: CGPoint(x: 40, y: 90), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
        }
        try data.write(to: source)
        let document = try XCTUnwrap(PDFDocument(url: source)), page = try XCTUnwrap(document.page(at: 0))
        let marker = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 40, y: 106), to: CGPoint(x: 220, y: 106),
            ink: PKInk(.marker, color: .yellow.withAlphaComponent(0.4)), width: 25, creationDate: Date(timeIntervalSince1970: 10)))
        let drawing = try PKDrawing(data: PKDrawing(strokes: [marker]).dataRepresentation())
        let image = try HighlightSnippetRenderer.image(page: page, drawing: drawing, region: CGRect(x: 24, y: 76, width: 320, height: 76),
            mapping: PDFInkMapping(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 800))
        XCTAssertTrue(document.page(at: 0) === page)
        return (root, source, image)
    }
    private func item(_ index: Int, snippet: String?) -> HighlightSummaryPDF.Item {
        HighlightSummaryPDF.Item(id: String(index), color: HighlightRGB(red: 1, green: 1, blue: 0)!,
            colorName: "تعريفات", pageNumber: index + 1, snippet: snippet)
    }
    @MainActor func testRealArabicPDFOpensWithNativeSourceAndMarkerAndPreservesOriginalBytes() async throws {
        let (root, source, image) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let original = try Data(contentsOf: source), destination = root.appendingPathComponent("summary.pdf")
        let url = try await HighlightSummaryPDF.write(items: [item(0, snippet: "Definition تعريف مهم")], title: "ملخص التظليلات",
            documentTitle: "دفتر الاختبار", pagePrefix: "صفحة", rightToLeft: true, destination: destination, image: { _ in image })
        let pdf = try XCTUnwrap(PDFDocument(url: url)), page = try XCTUnwrap(pdf.page(at: 0))
        XCTAssertEqual(pdf.pageCount, 1)
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("Definition")); XCTAssertTrue(text.unicodeScalars.contains { (0x0600...0x06ff).contains($0.value) })
        let after = page.thumbnail(of: CGSize(width: 595, height: 842), for: .mediaBox)
        XCTAssertGreaterThan(try yellowPixels(after), 100, "The actual native source marker must survive real PDF export, not only a text report")
        XCTAssertEqual(try Data(contentsOf: source), original)
        for (name, bytes, type) in [("F07-Source-Excerpt-Before-Summary", try XCTUnwrap(image.pngData()), "public.png"),
                                   ("F07-Actual-Arabic-Summary", try Data(contentsOf: url), "com.adobe.pdf"),
                                   ("F07-Opened-Arabic-Summary-After", try XCTUnwrap(after.pngData()), "public.png")] {
            let attachment = XCTAttachment(data: bytes, uniformTypeIdentifier: type)
            attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        }
    }
    @MainActor func testLongArabicSnippetsFlowAcrossPagesWithoutDroppingTheLastItem() async throws {
        let (root, _, image) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let items = (0..<8).map { index in item(index, snippet: String(repeating: "تعريف مهم للمراجعة مرتبط بالمصدر Definition. ", count: 80) + " TAIL\(index)") }
        let url = try await HighlightSummaryPDF.write(items: items, title: "ملخص التظليلات", documentTitle: "مراجعة طويلة",
            pagePrefix: "صفحة", rightToLeft: true, destination: root.appendingPathComponent("long-summary.pdf"), image: { _ in image })
        let pdf = try XCTUnwrap(PDFDocument(url: url)); XCTAssertGreaterThan(pdf.pageCount, 1)
        let text = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
        for index in 0..<8 { XCTAssertTrue(text.contains("TAIL\(index)"), "Every selected snippet must survive pagination") }
        XCTAssertTrue((0..<pdf.pageCount).allSatisfy { !(pdf.page(at: $0)?.string ?? "").isEmpty })
        let attachment = XCTAttachment(data: try Data(contentsOf: url), uniformTypeIdentifier: "com.adobe.pdf")
        attachment.name = "F07-Actual-Paginated-Arabic-Summary"; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor func testExportRefusesAnExistingDestinationBeforeTouchingPrimaryData() async throws {
        let (root, source, image) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let original = try Data(contentsOf: source)
        do {
            _ = try await HighlightSummaryPDF.write(items: [item(0, snippet: nil)], title: "ملخص", documentTitle: "مصدر",
                pagePrefix: "صفحة", rightToLeft: true, destination: source, image: { _ in
                    XCTFail("An existing primary destination must be rejected before rendering"); return image
                })
            XCTFail("Never overwrite an existing source")
        } catch { XCTAssertEqual(error as? HighlightSummaryPDF.Failure, .destinationExists) }
        XCTAssertEqual(try Data(contentsOf: source), original)
    }
    @MainActor func testCancelledExportDeletesOnlyItsIncompleteDerivedFile() async throws {
        let (root, source, image) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let original = try Data(contentsOf: source), destination = root.appendingPathComponent("cancelled-summary.pdf")
        let started = expectation(description: "Actual PDF context awaits its next source excerpt")
        var continuation: CheckedContinuation<UIImage, Never>?
        let task = Task {
            try await HighlightSummaryPDF.write(items: [item(0, snippet: "Definition")], title: "ملخص", documentTitle: "مصدر",
                pagePrefix: "صفحة", rightToLeft: true, destination: destination) { _ in
                await withCheckedContinuation { continuation = $0; started.fulfill() }
            }
        }
        defer { task.cancel(); continuation?.resume(returning: image) }
        let ready = await XCTWaiter.fulfillment(of: [started], timeout: 3)
        XCTAssertEqual(ready, .completed)
        task.cancel()
        let resume = try XCTUnwrap(continuation); continuation = nil; resume.resume(returning: image)
        do { _ = try await task.value; XCTFail("A cancelled export cannot be reported as complete") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(try Data(contentsOf: source), original)
    }
    @MainActor private func yellowPixels(_ image: UIImage) throws -> Int {
        let cg = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        return try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            return stride(from: 0, to: raw.count, by: 4).filter {
                let y = CGFloat(($0 / 4) / cg.width) / CGFloat(cg.height) * 842
                // Exclude both header bands even if bitmap rows are flipped:
                // a colored legend dot is not proof of an exported excerpt.
                return y > 140 && y < 700 && raw[$0] > 180 && raw[$0 + 1] > 180 && raw[$0 + 2] < 200
            }.count
        }
    }
}
