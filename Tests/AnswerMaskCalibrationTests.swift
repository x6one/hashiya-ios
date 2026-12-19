import XCTest
import PDFKit
import PencilKit
import UIKit
@testable import Hashiya

final class AnswerMaskCalibrationTests: XCTestCase {
    @MainActor private func document() throws -> PDFDocument {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).pdfData { context in
            context.beginPage()
            ("MASK ANSWER" as NSString).draw(at: CGPoint(x: 130, y: 220), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
        }
        let document = try XCTUnwrap(PDFDocument(data: data)), page = try XCTUnwrap(document.page(at: 0))
        page.setBounds(CGRect(x: 40, y: 60, width: 500, height: 680), for: .cropBox)
        let persisted = try XCTUnwrap(document.dataRepresentation())
        return try XCTUnwrap(PDFDocument(data: persisted))
    }
    @MainActor func testActualNativeSurfacePreservesCanonicalCropAndInteriorTextAlignmentAcrossRotationsAndSizes() throws {
        let document = try document(), source = try XCTUnwrap(document.page(at: 0)), expectedCrop = CGRect(x: 40, y: 60, width: 500, height: 680)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds; window.rootViewController = UIViewController(); window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        for rotation in [0, 90, 180, 270] {
            source.rotation = rotation
            XCTAssertEqual(AnswerMaskCalibration.sourceCrop(source), expectedCrop, "Saved normalized crop coordinates cannot rotate with the display")
            for size in [CGSize(width: 170, height: 230), window.bounds.size] {
                let preview = HighlightCalibrationView(); preview.frame = CGRect(origin: .zero, size: size)
                let ready = expectation(description: "Actual copied PDF overlay mounted for mask calibration")
                preview.onCalibrated = { _ in ready.fulfill() }
                preview.onFailure = { XCTFail("Native source unavailable: \($0)"); ready.fulfill() }
                preview.load(source: source, drawing: PKDrawing(), identity: "mask-\(rotation)-\(size)")
                window.addSubview(preview); preview.setNeedsLayout(); preview.layoutIfNeeded()
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed)
                let page = try XCTUnwrap(preview.document?.page(at: 0)), canvas = try XCTUnwrap(preview.canvas)
                let surface = UIView(frame: CGRect(x: 13, y: 19, width: canvas.bounds.width - 26, height: canvas.bounds.height - 38))
                surface.transform = CGAffineTransform(scaleX: 0.85, y: 0.9); canvas.addSubview(surface)
                let mapping = try XCTUnwrap(AnswerMaskCalibration.capture(page: page, in: preview, surface: surface))
                let text = try XCTUnwrap(page.string) as NSString
                let word = try XCTUnwrap(page.selection(for: text.range(of: "MASK ANSWER"))).bounds(for: page)
                let interior = CGPoint(x: word.midX, y: word.midY)
                let native = surface.convert(preview.convert(interior, from: page), from: preview)
                XCTAssertEqual(mapping.point(interior).x, native.x, accuracy: 0.01)
                XCTAssertEqual(mapping.point(interior).y, native.y, accuracy: 0.01)
                let a = CGPoint(x: expectedCrop.minX + expectedCrop.width * 0.2, y: expectedCrop.minY + expectedCrop.height * 0.3)
                let b = CGPoint(x: expectedCrop.minX + expectedCrop.width * 0.6, y: expectedCrop.minY + expectedCrop.height * 0.5)
                let result = try XCTUnwrap(AnswerMaskGeometry.region(
                    from: surface.convert(preview.convert(a, from: page), from: preview),
                    to: surface.convert(preview.convert(b, from: page), from: preview), crop: expectedCrop, mapping: mapping))
                XCTAssertEqual(result.x, 0.2, accuracy: 0.0001); XCTAssertEqual(result.y, 0.3, accuracy: 0.0001)
                XCTAssertEqual(result.width, 0.4, accuracy: 0.0001); XCTAssertEqual(result.height, 0.2, accuracy: 0.0001)
                preview.tearDown(); preview.removeFromSuperview()
            }
        }
    }
    @MainActor func testDetachedOrUnrelatedSurfacesCannotInventCalibration() throws {
        let document = try document(), page = try XCTUnwrap(document.page(at: 0)), pdf = PDFView(), surface = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        pdf.document = document
        XCTAssertNil(AnswerMaskCalibration.capture(page: page, in: pdf, surface: surface))
        XCTAssertNil(AnswerMaskCalibration.sourceCrop(PDFPage()))
    }
}
