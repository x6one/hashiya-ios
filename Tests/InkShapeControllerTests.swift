import XCTest
import PencilKit
import SwiftUI
@testable import Hashiya

final class InkShapeControllerTests: XCTestCase {
    private func points() -> [CGPoint] {
        (0...96).map { index in
            let angle = CGFloat(index) * .pi * 2 / 96
            let radius = 60 + sin(angle * 5) * 2
            return CGPoint(x: 140 + cos(angle) * radius, y: 180 + sin(angle) * radius)
        }
    }
    private func drawing(_ points: [CGPoint]) -> PKDrawing {
        let samples = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) / 100, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: samples, creationDate: Date(timeIntervalSince1970: 20)))])
    }
    @MainActor func testHoldOnlyProposesAndExplicitConfirmationUndoRestoresFreehandOnBothCanvasOwners() throws {
        let canvases: [PKCanvasView] = [LassoCanvas(frame: CGRect(x: 0, y: 0, width: 600, height: 800)),
                                       MarginCanvas(frame: CGRect(x: 0, y: 0, width: 600, height: 800))]
        for canvas in canvases {
            let owner = PrecisionInkController(canvas: canvas)
            owner.configure(mode: .freehand, selection: false, ruler: false, brush: .pen, color: .blue, width: 4, enabled: true, assistShapes: true)
            XCTAssertTrue(canvas.drawingGestureRecognizer.isEnabled, "Shape observation must leave native handwriting active")
            owner.nativeToolBegan()
            canvas.drawing = drawing(points())
            let freehand = canvas.drawing.dataRepresentation()
            owner.shapeGesture.paused?(points())
            owner.nativeToolEnded()
            XCTAssertTrue(owner.hasShapeSuggestion)
            XCTAssertEqual(canvas.drawing.dataRepresentation(), freehand, "Holding alone never replaces handwriting")
            let history = try XCTUnwrap(canvas.undoManager)
            history.groupsByEvent = false; history.removeAllActions()
            XCTAssertTrue(owner.confirmShape())
            let fitted = canvas.drawing.dataRepresentation()
            XCTAssertNotEqual(fitted, freehand)
            history.undo()
            XCTAssertEqual(canvas.drawing.dataRepresentation(), freehand)
            history.redo()
            XCTAssertEqual(canvas.drawing.dataRepresentation(), fitted)
            history.removeAllActions()
        }
    }
    @MainActor func testResumingOrNewerDrawingMakesAProposalInapplicable() {
        let canvas = LassoCanvas(frame: CGRect(x: 0, y: 0, width: 600, height: 800))
        let owner = canvas.precisionInk
        owner.configure(mode: .freehand, selection: false, ruler: false, brush: .pen, color: .blue, width: 4, enabled: true, assistShapes: true)
        owner.nativeToolBegan(); canvas.drawing = drawing(points())
        owner.shapeGesture.paused?(points())
        owner.shapeGesture.moved?()
        owner.nativeToolEnded()
        XCTAssertFalse(owner.hasShapeSuggestion)
        XCTAssertFalse(owner.confirmShape())
        canvas.drawing = PKDrawing()
        owner.nativeToolBegan(); canvas.drawing = drawing(points())
        owner.shapeGesture.paused?(points()); owner.nativeToolEnded()
        XCTAssertTrue(owner.hasShapeSuggestion)
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes + drawing(points()).strokes)
        let newer = canvas.drawing.dataRepresentation()
        owner.nativeDrawingChanged()
        XCTAssertFalse(owner.hasShapeSuggestion)
        XCTAssertFalse(owner.confirmShape())
        XCTAssertEqual(canvas.drawing.dataRepresentation(), newer)
    }
    @MainActor func testChangingPreferencesReconfiguresTheRetainedNativePDFWithoutChangingInk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = "MountedShapePreferences-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { try? FileManager.default.removeItem(at: root); defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(root: root, seedDemo: false)
        library.create("Reactive shape preference")
        let workspace = PDFWorkspace(note: try XCTUnwrap(library.notebooks.first), root: root)
        workspace.tool = .ink
        let preferences = InkShapePreferences(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: NativePDF(shapePreferences: preferences, workspace: workspace))
        window.rootViewController = host; window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKeyAndVisible() }
        host.view.frame = CGRect(x: 0, y: 0, width: 600, height: 800); host.view.layoutIfNeeded()
        let pdf = try XCTUnwrap(workspace.view)
        let coordinator = try XCTUnwrap(pdf.pageOverlayViewProvider as? NativePDF.Coordinator)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !coordinator.canvases.isEmpty }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        let canvas = try XCTUnwrap(coordinator.canvases.values.first)
        let original = canvas.drawing.dataRepresentation()
        XCTAssertFalse(canvas.precisionInk.shapeGesture.isEnabled)
        preferences.enabled = true
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in canvas.precisionInk.shapeGesture.isEnabled }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        XCTAssertTrue(canvas.drawingGestureRecognizer.isEnabled)
        preferences.enabled = false
        let disabled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !canvas.precisionInk.shapeGesture.isEnabled }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 5), .completed)
        XCTAssertEqual(canvas.drawing.dataRepresentation(), original)
        XCTAssertEqual(workspace.page, 1)
    }

    @MainActor func testOptInPersistsWithoutEnablingTheOriginalDefaultOrOtherSuites() throws {
        let name = "ShapePreferences-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let preferences = InkShapePreferences(defaults: defaults)
        XCTAssertFalse(preferences.enabled)
        preferences.enabled = true
        XCTAssertTrue(InkShapePreferences(defaults: defaults).enabled)
        XCTAssertFalse(InkShapePreferences(defaults: try XCTUnwrap(UserDefaults(suiteName: name + "-other"))).enabled)
    }
}
