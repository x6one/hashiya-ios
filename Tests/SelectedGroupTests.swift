import XCTest
import PencilKit
import PDFKit
import SwiftUI
@testable import Hashiya

private struct SelectedGroupSplitHost: View {
    @ObservedObject var workspace: PDFWorkspace
    @ObservedObject var notes: MarginPages
    let control: MarginCanvasControl
    var body: some View {
        HStack(spacing: 0) {
            NativePDF(workspace: workspace).frame(maxWidth: .infinity)
            MarginPane(store: notes, editor: notes.editor, sourcePage: workspace.page,
                       expanded: false, toggleExpanded: {}, jump: { _ in },
                       inkSaved: { _, _ in }, textSaved: { _, _ in },
                       externalCanvasControl: control, showsInkToolbar: false).frame(maxWidth: .infinity)
        }
    }
}

final class SelectedGroupTests: XCTestCase {
    // A freshly constructed PKDrawing has its own serialized envelope. Compare
    // every public stroke field when rebuilding a subset or decoding a file.
    private func maskElements(_ path: UIBezierPath?) -> [CGFloat]? {
        guard let path else { return nil }
        var values: [CGFloat] = [path.usesEvenOddFillRule ? 1 : 0]
        path.cgPath.applyWithBlock { pointer in
            let item = pointer.pointee
            values.append(CGFloat(item.type.rawValue))
            let count: Int
            switch item.type {
            case .moveToPoint, .addLineToPoint: count = 1
            case .addQuadCurveToPoint: count = 2
            case .addCurveToPoint: count = 3
            case .closeSubpath: count = 0
            @unknown default: XCTFail("Unsupported mask element"); return
            }
            for index in 0..<count { values += [item.points[index].x, item.points[index].y] }
        }
        return values
    }
    private func storedRGBA(_ color: UIColor, file: StaticString, line: UInt) -> [Float] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha), file: file, line: line)
        // PencilKit archives color components as Float32, not UIColor identity.
        return [red, green, blue, alpha].map(Float.init)
    }
    private func assertSameInk(_ actual: [PKStroke], _ expected: [PKStroke], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (a, b) in zip(actual, expected) {
            XCTAssertEqual(a.ink.inkType, b.ink.inkType, file: file, line: line)
            XCTAssertEqual(storedRGBA(a.ink.color, file: file, line: line), storedRGBA(b.ink.color, file: file, line: line), file: file, line: line)
            XCTAssertEqual(a.randomSeed, b.randomSeed, file: file, line: line)
            XCTAssertEqual(a.transform, b.transform, file: file, line: line)
            XCTAssertEqual(maskElements(a.mask), maskElements(b.mask), file: file, line: line)
            XCTAssertEqual(a.path.creationDate, b.path.creationDate, file: file, line: line)
            XCTAssertEqual(a.path.count, b.path.count, file: file, line: line)
            for index in 0..<min(a.path.count, b.path.count) {
                let x = a.path[index], y = b.path[index]
                XCTAssertEqual(x.location, y.location, file: file, line: line)
                XCTAssertEqual(x.size, y.size, file: file, line: line)
                XCTAssertEqual(x.timeOffset, y.timeOffset, file: file, line: line)
                XCTAssertEqual(x.opacity, y.opacity, file: file, line: line)
                XCTAssertEqual(x.force, y.force, file: file, line: line)
                XCTAssertEqual(x.azimuth, y.azimuth, file: file, line: line)
                XCTAssertEqual(x.altitude, y.altitude, file: file, line: line)
            }
        }
    }
    private func drawing() throws -> PKDrawing {
        var first = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 20, y: 60), to: CGPoint(x: 180, y: 60), ink: PKInk(.pen, color: .red), width: 4, creationDate: Date(timeIntervalSince1970: 1)))
        let middle = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 20, y: 300), to: CGPoint(x: 180, y: 300), ink: PKInk(.marker, color: .yellow.withAlphaComponent(0.4)), width: 16, creationDate: Date(timeIntervalSince1970: 2)))
        let last = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 220, y: 60), to: CGPoint(x: 380, y: 60), ink: PKInk(.pencil, color: .red), width: 4, creationDate: Date(timeIntervalSince1970: 3)))
        let count = first.path.count
        let samples = first.path.enumerated().map { index, point in
            let fraction = CGFloat(index) / CGFloat(max(1, count - 1))
            return PKStrokePoint(location: point.location, timeOffset: point.timeOffset, size: point.size,
                                 opacity: 0.5 + fraction * 0.5, force: 0.25 + fraction * 0.6,
                                 azimuth: point.azimuth, altitude: point.altitude)
        }
        first.path = PKStrokePath(controlPoints: samples, creationDate: first.path.creationDate)
        return PKDrawing(strokes: [first, middle, last])
    }
    func testNativeRoundTripRetainsAllPublicStrokeContent() throws {
        let original = try drawing()
        let decoded = try PKDrawing(data: original.dataRepresentation())
        assertSameInk(decoded.strokes, original.strokes)
    }
    @MainActor func testGroupRotationUsesSharedCenterAndLeavesOtherInkUntouchedWithOneUndo() throws {
        let canvases: [PKCanvasView] = [LassoCanvas(frame: .zero), MarginCanvas(frame: .zero)]
        for canvas in canvases {
            canvas.drawing = try drawing()
            let original = canvas.drawing.dataRepresentation()
            let untouched = canvas.drawing.strokes[1]
            let owner = PrecisionInkController(canvas: canvas)
            owner.configure(mode: .freehand, selection: true, ruler: false, brush: .pen, color: .red, width: 4, enabled: true)
            let history = try XCTUnwrap(canvas.undoManager)
            history.groupsByEvent = false; history.removeAllActions()
            owner.select([0, 2])
            XCTAssertTrue(owner.perform("rotate-right"), "The selected group must rotate through its actual production action")
            let moved = canvas.drawing.strokes[0].path[0].location.applying(canvas.drawing.strokes[0].transform)
            XCTAssertEqual(moved.x, 26.13335, accuracy: 1)
            XCTAssertEqual(moved.y, 13.41257, accuracy: 1)
            assertSameInk([canvas.drawing.strokes[1]], [untouched])
            XCTAssertEqual(owner.selectedIndices, [0, 2])
            let rotated = canvas.drawing.dataRepresentation()
            history.undo(); XCTAssertEqual(canvas.drawing.dataRepresentation(), original)
            history.redo(); XCTAssertEqual(canvas.drawing.dataRepresentation(), rotated)
            history.removeAllActions()
        }
    }
    @MainActor func testCopiedGroupPastesWithVisibleOffsetAndSelectsOnlyNewStrokes() throws {
        let canvas = LassoCanvas(frame: .zero)
        canvas.drawing = try drawing()
        let original = canvas.drawing.dataRepresentation()
        let owner = canvas.precisionInk
        owner.select([0, 2])
        XCTAssertTrue(owner.perform("copy"))
        let selectedBounds = PKDrawing(strokes: [canvas.drawing.strokes[0], canvas.drawing.strokes[2]]).bounds
        let history = try XCTUnwrap(canvas.undoManager)
        history.groupsByEvent = false; history.removeAllActions()
        XCTAssertTrue(owner.perform("paste"))
        XCTAssertEqual(canvas.drawing.strokes.count, 5)
        XCTAssertEqual(owner.selectedIndices, [3, 4])
        let pastedBounds = PKDrawing(strokes: Array(canvas.drawing.strokes.suffix(2))).bounds
        XCTAssertEqual(pastedBounds.minX - selectedBounds.minX, 16, accuracy: 0.1)
        XCTAssertEqual(pastedBounds.minY - selectedBounds.minY, 16, accuracy: 0.1)
        assertSameInk(Array(canvas.drawing.strokes.prefix(3)), try PKDrawing(data: original).strokes)
        history.undo(); XCTAssertEqual(canvas.drawing.dataRepresentation(), original)
        history.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 5)
        history.removeAllActions()
    }
    @MainActor func testSelectedGroupStylePreservesUnselectedMarkerAndPressure() throws {
        let canvas = MarginCanvas(frame: .zero)
        canvas.drawing = try drawing()
        let original = canvas.drawing
        let untouched = original.strokes[1]
        let owner = canvas.precisionInk
        owner.select([0, 2])
        XCTAssertTrue(owner.perform("color-blue"))
        XCTAssertTrue(owner.perform("width-6"))
        for index in [0, 2] {
            let changed = canvas.drawing.strokes[index]
            XCTAssertEqual(changed.ink.inkType, original.strokes[index].ink.inkType)
            XCTAssertEqual(changed.ink.color.cgColor.alpha, original.strokes[index].ink.color.cgColor.alpha)
            XCTAssertEqual(changed.path[0].size.width, 6, accuracy: 0.01)
            for sample in 0..<changed.path.count {
                XCTAssertEqual(changed.path[sample].force, original.strokes[index].path[sample].force)
                XCTAssertEqual(changed.path[sample].opacity, original.strokes[index].path[sample].opacity)
                XCTAssertEqual(changed.path[sample].timeOffset, original.strokes[index].path[sample].timeOffset)
            }
        }
        assertSameInk([canvas.drawing.strokes[1]], [untouched])
    }
    @MainActor func testGroupRotationKeepsMaskedTransformedInkAndPressureAndUndoRestoresExactly() throws {
        let canvas = MarginCanvas(frame: .zero)
        var strokes = try drawing().strokes
        strokes[0].transform = CGAffineTransform(rotationAngle: .pi / 3).translatedBy(x: 70, y: 90)
        strokes[0].mask = UIBezierPath(rect: CGRect(x: 30, y: 50, width: 120, height: 20))
        let original = PKDrawing(strokes: strokes)
        canvas.drawing = original
        let bytes = canvas.drawing.dataRepresentation()
        let history = try XCTUnwrap(canvas.undoManager)
        history.groupsByEvent = false; history.removeAllActions()
        let owner = canvas.precisionInk
        owner.select([0, 2])
        XCTAssertTrue(owner.perform("rotate-left"))
        let edited = canvas.drawing.strokes[0]
        XCTAssertNotNil(edited.mask, "Rotation must retain the existing partial-erase mask")
        XCTAssertEqual(edited.path.count, original.strokes[0].path.count)
        XCTAssertEqual(edited.path.creationDate, original.strokes[0].path.creationDate)
        for index in 0..<edited.path.count {
            XCTAssertEqual(edited.path[index].location, original.strokes[0].path[index].location)
            XCTAssertEqual(edited.path[index].force, original.strokes[0].path[index].force)
            XCTAssertEqual(edited.path[index].opacity, original.strokes[0].path[index].opacity)
        }
        XCTAssertEqual(edited.ink.inkType, original.strokes[0].ink.inkType)
        XCTAssertNotEqual(edited.transform, original.strokes[0].transform)
        history.undo()
        XCTAssertEqual(canvas.drawing.dataRepresentation(), bytes)
        history.removeAllActions()
    }
    @MainActor func testDocumentCoordinatorRotatedGroupAndOffsetPasteAreDurableWithUndoAndExport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        library.create("Selected group persistence")
        let note = try XCTUnwrap(library.notebooks.first)
        let workspace = PDFWorkspace(note: note, root: root)
        let coordinator = NativePDF.Coordinator(workspace: workspace)
        let canvas = try XCTUnwrap(coordinator.pdfView(PDFView(), overlayViewFor: try XCTUnwrap(workspace.document.page(at: 0))) as? LassoCanvas)
        coordinator.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = try drawing()
        coordinator.canvasViewDrawingDidChange(canvas)
        coordinator.canvasViewDidEndUsingTool(canvas)
        let initial = canvas.drawing.dataRepresentation()
        let history = try XCTUnwrap(canvas.undoManager)
        history.groupsByEvent = false; history.removeAllActions()
        workspace.tool = .lasso; coordinator.setDrawing(true); canvas.selected = [0, 2]
        coordinator.applyInkAction("rotate-right")
        XCTAssertNotEqual(canvas.drawing.dataRepresentation(), initial)
        let rotated = canvas.drawing.dataRepresentation()
        coordinator.applyInkAction("copy"); coordinator.applyInkAction("paste")
        XCTAssertEqual(canvas.drawing.strokes.count, 5)
        XCTAssertEqual(canvas.selected, [3, 4])
        let file = workspace.storage.appendingPathComponent("0.drawing")
        XCTAssertEqual(try Data(contentsOf: file), canvas.drawing.dataRepresentation())
        coordinator.applyInkAction("undo")
        XCTAssertEqual(try Data(contentsOf: file), rotated)
        coordinator.applyInkAction("undo")
        XCTAssertEqual(try Data(contentsOf: file), initial)
        coordinator.applyInkAction("redo"); coordinator.applyInkAction("redo")
        let final = canvas.drawing.dataRepresentation()
        XCTAssertEqual(try Data(contentsOf: file), final)
        assertSameInk(try PDFWorkspace(note: note, root: root).loadDrawing(on: 0).strokes, try PKDrawing(data: final).strokes)
        workspace.export()
        let exported = try XCTUnwrap(workspace.exported)
        defer { try? FileManager.default.removeItem(at: exported) }
        let pdf = try XCTUnwrap(PDFDocument(url: exported))
        XCTAssertEqual(pdf.pageCount, workspace.document.pageCount)
        XCTAssertNotNil(pdf.page(at: 0)?.thumbnail(of: CGSize(width: 600, height: 800), for: .mediaBox).pngData())
        XCTAssertEqual(workspace.page, 1)
    }

    @MainActor func testRotatedDocumentAndSplitNotesGroupEditsKeepIndependentHistoryAndViewport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        let note = try library.installDemonstration()
        let workspace = PDFWorkspace(note: note, root: root)
        let sourcePage = try XCTUnwrap(workspace.document.page(at: 0))
        sourcePage.rotation = 90
        workspace.tool = .lasso
        let notes = MarginPages(root: root, notebook: note.id)
        notes.editor.handwriting = true; notes.editor.brush = .selection
        let control = MarginCanvasControl()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        let host = UIHostingController(rootView: SelectedGroupSplitHost(workspace: workspace, notes: notes, control: control))
        window.rootViewController = host; window.makeKeyAndVisible(); host.view.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        let mounted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let pdf = workspace.view, let owner = pdf.pageOverlayViewProvider as? NativePDF.Coordinator else { return false }
            return owner.canvases[0]?.window === window && control.canvas?.window === window
                && (control.canvas?.delegate as? MarginNotebook.Coordinator)?.pageID == notes.currentID
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [mounted], timeout: 3), .completed)
        let pdf = try XCTUnwrap(workspace.view)
        let owner = try XCTUnwrap(pdf.pageOverlayViewProvider as? NativePDF.Coordinator)
        let documentCanvas = try XCTUnwrap(owner.canvases[0]), notesCanvas = try XCTUnwrap(control.canvas)
        let notesOwner = try XCTUnwrap(notesCanvas.delegate as? MarginNotebook.Coordinator)
        owner.canvasViewDidBeginUsingTool(documentCanvas); documentCanvas.drawing = try drawing()
        owner.canvasViewDrawingDidChange(documentCanvas); owner.canvasViewDidEndUsingTool(documentCanvas)
        notesOwner.canvasViewDidBeginUsingTool(notesCanvas); notesCanvas.drawing = try drawing()
        notesOwner.canvasViewDrawingDidChange(notesCanvas); notesOwner.canvasViewDidEndUsingTool(notesCanvas)
        let committed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            notes.current?.ink == notesCanvas.drawing.dataRepresentation()
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [committed], timeout: 3), .completed)
        let documentBytes = documentCanvas.drawing.dataRepresentation(), notesBytes = notesCanvas.drawing.dataRepresentation()
        let documentHistory = try XCTUnwrap(documentCanvas.undoManager), notesHistory = try XCTUnwrap(notesCanvas.undoManager)
        documentHistory.groupsByEvent = false; notesHistory.groupsByEvent = false
        documentHistory.removeAllActions(); notesHistory.removeAllActions()
        let scale = pdf.scaleFactor, page = pdf.currentPage
        documentCanvas.selected = [0, 2]; owner.applyInkAction("rotate-right")
        XCTAssertNotEqual(documentCanvas.drawing.dataRepresentation(), documentBytes)
        XCTAssertEqual(notesCanvas.drawing.dataRepresentation(), notesBytes)
        notesCanvas.precisionInk.select([0, 2]); control.action("rotate-left")
        XCTAssertNotEqual(notesCanvas.drawing.dataRepresentation(), notesBytes)
        owner.applyInkAction("undo")
        XCTAssertEqual(documentCanvas.drawing.dataRepresentation(), documentBytes)
        XCTAssertNotEqual(notesCanvas.drawing.dataRepresentation(), notesBytes)
        control.action("undo")
        XCTAssertEqual(notesCanvas.drawing.dataRepresentation(), notesBytes)
        XCTAssertEqual(pdf.scaleFactor, scale)
        XCTAssertTrue(pdf.currentPage === page)
        XCTAssertEqual(workspace.page, 1)
        XCTAssertEqual(try Data(contentsOf: workspace.storage.appendingPathComponent("0.drawing")), documentBytes)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in notes.current?.ink == notesBytes }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 3), .completed)
        XCTAssertEqual(MarginPages(root: root, notebook: note.id).current?.ink, notesBytes)
        documentHistory.removeAllActions(); notesHistory.removeAllActions()
    }

}
