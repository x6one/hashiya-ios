import XCTest
import PencilKit
import UIKit
import SwiftUI
import PDFKit
@testable import Hashiya

final class SelectiveEraserTests: XCTestCase {
    private func drawing() -> PKDrawing {
        let points = [CGPoint(x: 20, y: 60), CGPoint(x: 180, y: 60)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index), size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKInk.InkType.pen, .marker, .pencil].map { ink in
            PKStroke(ink: PKInk(ink, color: .yellow), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 20)))
        })
    }

    func testInkAndMarkerErasersDistinguishTypeRatherThanColor() throws {
        let original = drawing()
        let path = [CGPoint(x: 100, y: 10), CGPoint(x: 100, y: 100)]
        let withoutInk = try XCTUnwrap(InkSelectiveErasing.removing(in: original, along: path, target: .ink, radius: 8))
        XCTAssertEqual(withoutInk.strokes.map { $0.ink.inkType }, [.marker])
        let withoutHighlight = try XCTUnwrap(InkSelectiveErasing.removing(in: original, along: path, target: .highlight, radius: 8))
        XCTAssertEqual(withoutHighlight.strokes.map { $0.ink.inkType }, [.pen, .pencil])
        XCTAssertEqual(withoutHighlight.strokes[0].path.count, original.strokes[0].path.count)
        XCTAssertNil(InkSelectiveErasing.removing(in: original, along: [CGPoint(x: 800, y: 800)], target: .ink, radius: 8))
    }

    func testSelectiveEraserRejectsInvalidCoordinatesAndUsesTransformedStrokePositions() throws {
        let original = drawing()
        XCTAssertNil(InkSelectiveErasing.removing(in: original, along: [], target: .ink, radius: 8))
        XCTAssertNil(InkSelectiveErasing.removing(in: original, along: [CGPoint(x: CGFloat.nan, y: 0)], target: .ink, radius: 8))
        XCTAssertNil(InkSelectiveErasing.removing(in: original, along: [CGPoint(x: 100, y: 60)], target: .ink, radius: -1))
        let moved = PKDrawing(strokes: [original.strokes[0]]).transformed(using: CGAffineTransform(translationX: 200, y: 0))
        let combined = PKDrawing(strokes: moved.strokes + Array(original.strokes.dropFirst()))
        let erased = try XCTUnwrap(InkSelectiveErasing.removing(in: combined, along: [CGPoint(x: 250, y: 60)], target: .ink, radius: 8))
        XCTAssertEqual(erased.strokes.map { $0.ink.inkType }, [.marker, .pencil])
    }

    @MainActor func testTemporaryEraseRestoresExactPreviousStyleWithoutOverridingNewChoice() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        library.create("Temporary eraser")
        let workspace = PDFWorkspace(note: try XCTUnwrap(library.notebooks.first), root: root)
        workspace.inkColor = .blue; workspace.inkWidth = 5; workspace.brush = .pencil
        workspace.brush = .inkEraser
        workspace.finishErasing(temporary: true)
        XCTAssertEqual(workspace.brush, .pencil)
        XCTAssertEqual(workspace.inkColor, .blue)
        XCTAssertEqual(workspace.inkWidth, 5)
        workspace.brush = .highlightEraser
        workspace.finishErasing(temporary: false)
        XCTAssertEqual(workspace.brush, .highlightEraser)
        workspace.brush = .pen
        workspace.finishErasing(temporary: true)
        XCTAssertEqual(workspace.brush, .pen, "A newer explicit pen choice wins over an eraser callback")
        let notes = MarginEditorState()
        notes.color = .red; notes.width = 8; notes.brush = .marker
        notes.brush = .eraser
        notes.finishErasing(temporary: true)
        XCTAssertEqual(notes.brush, .marker)
        XCTAssertEqual(notes.color, .red)
        XCTAssertEqual(notes.width, 8)
    }

    @MainActor func testProductionCanvasCommitsSelectiveEraseAndHistoryToOriginalDrawingFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        library.create("Persist selective ink")
        let note = try XCTUnwrap(library.notebooks.first)
        let workspace = PDFWorkspace(note: note, root: root)
        try drawing().dataRepresentation().write(to: workspace.storage.appendingPathComponent("0.drawing"))
        workspace.brush = .highlightEraser; workspace.tool = .ink
        let coordinator = NativePDF.Coordinator(workspace: workspace)
        let page = try XCTUnwrap(workspace.document.page(at: 0))
        let canvas = try XCTUnwrap(coordinator.pdfView(PDFView(), overlayViewFor: page) as? LassoCanvas)
        coordinator.setDrawing(true)
        let history = try XCTUnwrap(canvas.undoManager)
        history.groupsByEvent = false
        canvas.precisionInk.beginSelectiveErase(at: CGPoint(x: 100, y: 10))
        XCTAssertTrue(canvas.precisionInk.finishSelectiveErase(at: CGPoint(x: 100, y: 100)))
        XCTAssertEqual(try workspace.loadDrawing(on: 0).strokes.map { $0.ink.inkType }, [.pen, .pencil])
        history.undo()
        XCTAssertEqual(try workspace.loadDrawing(on: 0).strokes.map { $0.ink.inkType }, [.pen, .marker, .pencil])
        history.redo()
        let reopened = PDFWorkspace(note: note, root: root)
        XCTAssertEqual(try reopened.loadDrawing(on: 0).strokes.map { $0.ink.inkType }, [.pen, .pencil])
        reopened.export()
        let export = try XCTUnwrap(reopened.exported)
        defer { try? FileManager.default.removeItem(at: export) }
        XCTAssertEqual(try XCTUnwrap(PDFDocument(url: export)).pageCount, 1)
    }

    @MainActor func testSelectiveGestureCancellationAndOneUndoRedoOnBothCanvasClasses() throws {
        let canvases: [PKCanvasView] = [LassoCanvas(frame: .zero), MarginCanvas(frame: .zero)]
        for canvas in canvases {
            canvas.drawing = drawing()
            let original = canvas.drawing.dataRepresentation()
            let manager = try XCTUnwrap(canvas.undoManager)
            manager.groupsByEvent = false; manager.removeAllActions()
            let owner = PrecisionInkController(canvas: canvas)
            owner.configure(mode: .freehand, selection: false, ruler: false, brush: .highlightEraser, color: .black, width: 4, enabled: true)
            XCTAssertFalse(canvas.drawingGestureRecognizer.isEnabled)
            owner.beginSelectiveErase(at: CGPoint(x: 100, y: 10))
            owner.updateSelectiveErase(to: CGPoint(x: 100, y: 100))
            owner.cancelInteraction()
            XCTAssertEqual(canvas.drawing.dataRepresentation(), original)
            XCTAssertFalse(manager.canUndo)
            owner.beginSelectiveErase(at: CGPoint(x: 100, y: 10))
            XCTAssertTrue(owner.finishSelectiveErase(at: CGPoint(x: 100, y: 100)))
            XCTAssertEqual(canvas.drawing.strokes.map { $0.ink.inkType }, [.pen, .pencil])
            manager.undo()
            XCTAssertEqual(canvas.drawing.dataRepresentation(), original)
            manager.redo()
            XCTAssertEqual(canvas.drawing.strokes.map { $0.ink.inkType }, [.pen, .pencil])
            manager.removeAllActions()
        }
    }
}
