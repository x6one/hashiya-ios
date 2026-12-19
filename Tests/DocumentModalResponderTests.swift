import XCTest
import SwiftUI
import PDFKit
import PencilKit
@testable import Hashiya

final class DocumentModalResponderTests: XCTestCase {
    @MainActor private final class AppearedHost: UIHostingController<NativePDF> {
        var appeared: (() -> Void)?
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            let ready = appeared; appeared = nil; ready?()
        }
    }
    @MainActor func testReaderPageNotificationsCannotStealPresentedTextInputOrDiscardItsInkUndo() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        let workspace = PDFWorkspace(note: try library.installDemonstration(), root: root)
        workspace.tool = .ink
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        let host = AppearedHost(rootView: NativePDF(workspace: workspace))
        let appearance = expectation(description: "Native document presenter finished appearing")
        host.appeared = { appearance.fulfill() }
        window.rootViewController = host; window.makeKeyAndVisible(); window.layoutIfNeeded(); host.view.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        let didAppear = await XCTWaiter.fulfillment(of: [appearance], timeout: 3)
        XCTAssertEqual(didAppear, .completed)
        let mounted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let owner = workspace.view?.pageOverlayViewProvider as? NativePDF.Coordinator else { return false }
            return owner.canvases[0]?.window === window
        }, object: nil)
        let didMount = await XCTWaiter.fulfillment(of: [mounted], timeout: 3)
        XCTAssertEqual(didMount, .completed)
        let pdf = try XCTUnwrap(workspace.view), owner = try XCTUnwrap(pdf.pageOverlayViewProvider as? NativePDF.Coordinator)
        XCTAssertTrue(owner.enabled)
        let canvas = try XCTUnwrap(owner.canvases[0])
        XCTAssertTrue(canvas.becomeFirstResponder())
        let undo = try XCTUnwrap(canvas.undoManager), groups = undo.groupsByEvent
        undo.removeAllActions(); undo.groupsByEvent = false
        defer { undo.removeAllActions(); undo.groupsByEvent = groups }
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 30, y: 100), to: CGPoint(x: 150, y: 100),
            ink: PKInk(.pen, color: .black), width: 3, creationDate: Date(timeIntervalSince1970: 10)))
        canvas.precisionInk.pasteDrawing(PKDrawing(strokes: [stroke]))
        XCTAssertEqual(canvas.drawing.strokes.count, 1); XCTAssertTrue(undo.canUndo)
        let selected = pdf.currentPage, scale = pdf.scaleFactor
        for useAlert in [true, false] {
            let controller: UIViewController, input: UIView
            if useAlert {
                let alert = UIAlertController(title: "Rename", message: nil, preferredStyle: .alert)
                alert.addTextField(); alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                controller = alert; input = try XCTUnwrap(alert.textFields?.first)
            } else {
                controller = UIViewController(); controller.view.backgroundColor = .white
                let text = UITextView(frame: CGRect(x: 20, y: 80, width: 240, height: 140))
                controller.view.addSubview(text); input = text
            }
            let presented = expectation(description: "Actual presented native text editor")
            host.present(controller, animated: false) { presented.fulfill() }
            // Yield the main actor while UIKit completes its presentation.
            // Blocking it with XCTWaiter.wait can delay the completion itself.
            let didPresent = await XCTWaiter.fulfillment(of: [presented], timeout: 3)
            XCTAssertEqual(didPresent, .completed)
            XCTAssertTrue(input.becomeFirstResponder()); XCTAssertTrue(input.isFirstResponder)
            // The production observer can run during the underlying PDF's
            // sheet-induced layout. Text input must retain responder ownership.
            NotificationCenter.default.post(name: .PDFViewVisiblePagesChanged, object: pdf)
            XCTAssertTrue(input.isFirstResponder, "A visible editor, not the covered document canvas, owns text input")
            XCTAssertFalse(canvas.isFirstResponder)
            XCTAssertTrue(canvas.undoManager === undo); XCTAssertTrue(undo.canUndo)
            XCTAssertTrue(pdf.currentPage === selected); XCTAssertEqual(pdf.scaleFactor, scale)
            let dismissed = expectation(description: "Native editor dismissal")
            controller.dismiss(animated: false) { dismissed.fulfill() }
            let didDismiss = await XCTWaiter.fulfillment(of: [dismissed], timeout: 3)
            XCTAssertEqual(didDismiss, .completed)
        }
        NotificationCenter.default.post(name: .PDFViewVisiblePagesChanged, object: pdf)
        XCTAssertTrue(canvas.isFirstResponder)
        undo.undo(); XCTAssertEqual(canvas.drawing.strokes.count, 0)
        undo.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 1)
    }
}
