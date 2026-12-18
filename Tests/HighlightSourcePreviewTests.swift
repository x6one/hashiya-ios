import XCTest
import SwiftUI
import PDFKit
import PencilKit
@testable import Hashiya

final class HighlightSourcePreviewTests: XCTestCase {
    @MainActor private func workspace() throws -> (URL, PDFWorkspace) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = LibraryStore(root: root, seedDemo: false)
        return (root, PDFWorkspace(note: try library.installDemonstration(), root: root))
    }
    @MainActor private func window() throws -> (UIWindow, UIWindow?) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        return (window, previous)
    }
    @MainActor private func calibrate(_ preview: HighlightCalibrationView, in window: UIWindow) throws -> PDFInkMapping {
        let ready = expectation(description: "Actual visible copied PDF overlay calibration")
        var result: PDFInkMapping?
        preview.onCalibrated = { result = $0; ready.fulfill() }
        preview.onFailure = { XCTFail("Actual PDF copy failed: \($0)"); ready.fulfill() }
        window.addSubview(preview); preview.setNeedsLayout(); preview.layoutIfNeeded()
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed)
        return try XCTUnwrap(result)
    }
    @MainActor func testActualCopiedOverlayUsesTheSameLogicalInkCoordinatesAcrossPreviewSizesAndRotations() throws {
        let (root, workspace) = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        let original = try Data(contentsOf: workspace.fileURL), source = try XCTUnwrap(workspace.document.page(at: 0))
        let (window, previous) = try window(); window.rootViewController = UIViewController(); window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        for rotation in [0, 90, 180, 270] {
            source.rotation = rotation
            var reference: PDFInkMapping?
            for size in [CGSize(width: 150, height: 200), CGSize(width: window.bounds.width, height: window.bounds.height)] {
                let preview = HighlightCalibrationView(); preview.frame = CGRect(origin: .zero, size: size)
                preview.load(source: source, drawing: PKDrawing(), identity: "\(rotation)-\(size)")
                let mapping = try calibrate(preview, in: window)
                if let reference {
                    let point = CGPoint(x: source.bounds(for: .cropBox).midX, y: source.bounds(for: .cropBox).midY)
                    XCTAssertEqual(mapping.point(point).x, reference.point(point).x, accuracy: 0.01)
                    XCTAssertEqual(mapping.point(point).y, reference.point(point).y, accuracy: 0.01)
                } else { reference = mapping }
                let canvas = try XCTUnwrap(preview.canvas)
                XCTAssertNil(canvas.undoManager); XCTAssertFalse(canvas.canBecomeFirstResponder)
                XCTAssertFalse(canvas.isUserInteractionEnabled); XCTAssertFalse(canvas.drawingGestureRecognizer.isEnabled)
                XCTAssertTrue(source.document === workspace.document)
                preview.tearDown(); preview.removeFromSuperview()
            }
        }
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), original)
    }
    @MainActor func testVisiblePreviewDoesNotMoveTheActualReaderOrConsumeItsRealUndo() throws {
        let (root, workspace) = try workspace(); defer { try? FileManager.default.removeItem(at: root) }
        workspace.tool = .ink
        let (window, previous) = try window()
        let host = UIHostingController(rootView: NativePDF(workspace: workspace))
        window.rootViewController = host; window.makeKeyAndVisible(); window.layoutIfNeeded(); host.view.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        func canvases(_ view: UIView) -> [LassoCanvas] {
            (view as? LassoCanvas).map { [$0] } ?? view.subviews.flatMap { canvases($0) }
        }
        let mounted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let pdf = workspace.view else { return false }
            return canvases(pdf).contains { $0.tag == 0 && $0.window === window }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [mounted], timeout: 3), .completed)
        let pdf = try XCTUnwrap(workspace.view), canvas = try XCTUnwrap(canvases(pdf).first { $0.tag == 0 })
        XCTAssertTrue(canvas.becomeFirstResponder())
        let manager = try XCTUnwrap(canvas.undoManager); manager.removeAllActions()
        let groups = manager.groupsByEvent; manager.groupsByEvent = false
        defer { manager.removeAllActions(); manager.groupsByEvent = groups }
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 30, y: 100), to: CGPoint(x: 130, y: 100),
            ink: PKInk(.marker, color: .yellow), width: 12, creationDate: Date(timeIntervalSince1970: 10)))
        canvas.precisionInk.pasteDrawing(PKDrawing(strokes: [stroke]))
        XCTAssertTrue(manager.canUndo); XCTAssertEqual(canvas.drawing.strokes.count, 1)
        let inkURL = workspace.storage.appendingPathComponent("0.drawing")
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let data = try? Data(contentsOf: inkURL), let drawing = try? PKDrawing(data: data) else { return false }
            return drawing.strokes.count == 1 && workspace.saveState == .saved
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 3), .completed)
        let page = try XCTUnwrap(workspace.document.page(at: 0)), selected = try XCTUnwrap(pdf.currentPage)
        let scale = pdf.scaleFactor, native = try XCTUnwrap(HighlightSourceCalibration.capture(page: page, in: pdf, canvas: canvas))
        let original = try Data(contentsOf: inkURL)
        let preview = HighlightCalibrationView(); preview.frame = CGRect(x: 0, y: 0, width: 150, height: 200)
        preview.load(source: page, drawing: canvas.drawing, identity: "actual-retained-owner")
        let mapping = try calibrate(preview, in: window)
        let point = CGPoint(x: page.bounds(for: .cropBox).midX, y: page.bounds(for: .cropBox).midY)
        XCTAssertEqual(mapping.point(point).x, native.point(point).x, accuracy: 0.01)
        XCTAssertEqual(mapping.point(point).y, native.point(point).y, accuracy: 0.01)
        XCTAssertTrue(pdf.currentPage === selected); XCTAssertEqual(workspace.page, 1); XCTAssertEqual(pdf.scaleFactor, scale)
        XCTAssertTrue(canvas.undoManager === manager); XCTAssertTrue(manager.canUndo); XCTAssertFalse(manager.canRedo)
        XCTAssertEqual(try Data(contentsOf: inkURL), original)
        preview.tearDown(); preview.removeFromSuperview()
        manager.undo(); XCTAssertEqual(canvas.drawing.strokes.count, 0)
        manager.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 1)
    }
}
