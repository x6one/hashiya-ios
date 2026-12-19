import XCTest
import SwiftUI
import PDFKit
import PencilKit
@testable import Hashiya

final class AnswerMaskNativeIntegrationTests: XCTestCase {
    @MainActor private final class Host: UIHostingController<NativePDF> {
        var appeared: (() -> Void)?
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated); let ready = appeared; appeared = nil; ready?()
        }
    }
    @MainActor private func wait(_ description: String, _ condition: @escaping () -> Bool) async {
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        let result = await XCTWaiter.fulfillment(of: [ready], timeout: 3)
        XCTAssertEqual(result, .completed, description)
    }
    @MainActor private func pixels(_ page: PDFPage) throws -> Data {
        let size = CGSize(width: 300, height: 400), box = page.bounds(for: .mediaBox)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { output in
            UIColor.white.setFill(); output.fill(CGRect(origin: .zero, size: size))
            output.cgContext.translateBy(x: 0, y: size.height)
            output.cgContext.scaleBy(x: size.width / box.width, y: -size.height / box.height)
            page.draw(with: .mediaBox, to: output.cgContext)
        }
        return try XCTUnwrap(image.cgImage?.dataProvider?.data) as Data
    }
    @MainActor func testActualQuizTakesOverlayTouchesWithoutInkAndOrdinaryExportKeepsUncoveredPDFAndHistory() async throws {
        continueAfterFailure = false
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false), note = try library.installDemonstration()
        let workspace = PDFWorkspace(note: note, root: root); workspace.tool = .ink
        let originalPDF = try Data(contentsOf: workspace.fileURL)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        let host = Host(rootView: NativePDF(workspace: workspace)), appearance = expectation(description: "Reader host appeared")
        host.appeared = { appearance.fulfill() }
        window.rootViewController = host; window.makeKeyAndVisible(); window.layoutIfNeeded(); host.view.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        let didAppear = await XCTWaiter.fulfillment(of: [appearance], timeout: 3); XCTAssertEqual(didAppear, .completed)
        await wait("Actual native writable source canvas mounted") {
            guard let owner = workspace.view?.pageOverlayViewProvider as? NativePDF.Coordinator else { return false }
            return owner.enabled && owner.canvases[0]?.window === window
        }
        let pdf = try XCTUnwrap(workspace.view), owner = try XCTUnwrap(pdf.pageOverlayViewProvider as? NativePDF.Coordinator)
        let canvas = try XCTUnwrap(owner.canvases[0]); XCTAssertTrue(canvas.becomeFirstResponder())
        let manager = try XCTUnwrap(canvas.undoManager), groups = manager.groupsByEvent
        manager.removeAllActions(); manager.groupsByEvent = false
        defer { manager.removeAllActions(); manager.groupsByEvent = groups }
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 50, y: 100), to: CGPoint(x: 200, y: 100),
            ink: PKInk(.pen, color: .black), width: 5, creationDate: Date(timeIntervalSince1970: 10)))
        XCTAssertTrue(canvas.precisionInk.pasteDrawing(PKDrawing(strokes: [stroke])))
        let inkURL = workspace.storage.appendingPathComponent("0.drawing")
        await wait("Real native ink committed before comparing primary file bytes") {
            guard let data = try? Data(contentsOf: inkURL), let ink = try? PKDrawing(data: data) else { return false }
            return ink.strokes.count == 1 && workspace.saveState == .saved
        }
        let inkBytes = try Data(contentsOf: inkURL)
        workspace.tool = .read
        await wait("Read mode before quiz has ordinary PDFKit navigation") { !owner.enabled && !pdf.isInMarkupMode }
        let page = try XCTUnwrap(pdf.currentPage), scale = pdf.scaleFactor
        let originalCanvasPinch = canvas.pinchGestureRecognizer?.isEnabled
        workspace.export()
        let beforeURL = try XCTUnwrap(workspace.exported), before = try XCTUnwrap(PDFDocument(url: beforeURL))
        defer { try? FileManager.default.removeItem(at: beforeURL) }
        let beforePixels = try pixels(try XCTUnwrap(before.page(at: 0)))
        XCTAssertTrue(workspace.beginAnswerQuiz()); workspace.beginAnswerMaskCreation()
        XCTAssertTrue(workspace.commitAnswerMask(.init(x: 0, y: 0, width: 1, height: 1),
            pageID: try workspace.answerMaskCurrentPageID(), replacing: nil))
        await wait("Actual calibrated opaque mask mounted on original PDF overlay") {
            guard let surface = owner.answerMaskSurfaces[0] else { return false }
            return surface.window === window && !surface.blocksUncalibratedSource && surface.isDescendant(of: pdf)
        }
        let surface = try XCTUnwrap(owner.answerMaskSurfaces[0])
        XCTAssertTrue(pdf.isInMarkupMode, "Custom overlay input must work even while PencilKit drawing is disabled")
        XCTAssertFalse(owner.enabled); XCTAssertFalse(canvas.drawingGestureRecognizer.isEnabled)
        XCTAssertNotEqual(canvas.pinchGestureRecognizer?.isEnabled, true,
                          "Quiz input must not leave a competing native PencilKit zoom recognizer enabled beneath the mask; the parent PDF owns zoom")
        let point = pdf.convert(CGPoint(x: surface.bounds.midX, y: surface.bounds.midY), from: surface)
        let hit = try XCTUnwrap(pdf.hitTest(point, with: nil))
        XCTAssertTrue(hit === surface || hit.isDescendant(of: surface), "The actual UIKit touch route must reach the mask")
        XCTAssertTrue(canvas.undoManager === manager); XCTAssertTrue(manager.canUndo); XCTAssertFalse(manager.canRedo)
        XCTAssertEqual(try Data(contentsOf: inkURL), inkBytes); XCTAssertEqual(try Data(contentsOf: workspace.fileURL), originalPDF)
        XCTAssertTrue(pdf.currentPage === page); XCTAssertEqual(pdf.scaleFactor, scale)
        workspace.export()
        let afterURL = try XCTUnwrap(workspace.exported), after = try XCTUnwrap(PDFDocument(url: afterURL))
        defer { try? FileManager.default.removeItem(at: afterURL) }
        XCTAssertEqual(after.pageCount, before.pageCount)
        XCTAssertEqual(try pixels(try XCTUnwrap(after.page(at: 0))), beforePixels,
                       "An opaque full-page study mask must not be flattened into ordinary PDF export")
        workspace.endAnswerQuiz()
        await wait("Mask input leaves and ordinary read mode returns") { surface.superview == nil && !pdf.isInMarkupMode }
        XCTAssertEqual(canvas.pinchGestureRecognizer?.isEnabled, originalCanvasPinch)
        XCTAssertEqual(pdf.scaleFactor, scale); XCTAssertTrue(pdf.currentPage === page)
        XCTAssertEqual(try Data(contentsOf: inkURL), inkBytes)
        manager.undo(); XCTAssertEqual(canvas.drawing.strokes.count, 0)
        manager.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 1)
    }
}
