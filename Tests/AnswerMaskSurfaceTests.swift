import XCTest
import UIKit
import PencilKit
@testable import Hashiya

final class AnswerMaskSurfaceTests: XCTestCase {
    private let crop = CGRect(x: 0, y: 0, width: 600, height: 800)
    private let mapping = PDFInkMapping(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)
    private func mask() -> AnswerMask { AnswerMask(pageID: UUID(), region: .init(x: 0.2, y: 0.3, width: 0.4, height: 0.2)) }
    @MainActor private func configure(_ view: AnswerMaskSurface, mask: AnswerMask, revealed: Bool = false,
                                     mode: AnswerMaskSurface.Mode = .study, calibrated: Bool = true,
                                     text: ((UUID) -> String?)? = nil) {
        view.configure(masks: [mask], revealed: revealed ? [mask.id] : [], crop: crop, mapping: calibrated ? mapping : nil,
            mode: mode, coveredLabel: "Covered answer", revealedLabel: "Revealed answer", waitingLabel: "Preparing quiz", sourceText: text)
    }
    @MainActor func testHiddenMaskAccessibilityCannotReadSourceAndActivationOnlyRequestsTheCorrectMask() throws {
        let view = AnswerMaskSurface(frame: crop), mask = mask()
        var reads = 0, activated: UUID?
        view.onActivate = { activated = $0 }
        configure(view, mask: mask, text: { _ in reads += 1; return "SECRET ANSWER" })
        let element = try XCTUnwrap((view.accessibilityElements as? [UIAccessibilityElement])?.first)
        XCTAssertEqual(reads, 0); XCTAssertEqual(element.accessibilityLabel, "Covered answer"); XCTAssertNil(element.accessibilityValue)
        XCTAssertTrue(element.accessibilityActivate()); XCTAssertEqual(activated, mask.id)
        XCTAssertEqual(reads, 0, "The controller must explicitly reveal before source text can be queried")
        configure(view, mask: mask, revealed: true, text: { _ in reads += 1; return "SECRET ANSWER" })
        XCTAssertEqual(reads, 1); XCTAssertEqual(element.accessibilityValue, "SECRET ANSWER")
        configure(view, mask: mask)
        XCTAssertNil(element.accessibilityValue, "Hiding again clears the retained native accessibility element")
    }
    @MainActor func testUncalibratedQuizCoversTheWholeSurfaceInsteadOfLeakingTheSource() throws {
        let view = AnswerMaskSurface(frame: crop), mask = mask()
        var reads = 0
        configure(view, mask: mask, revealed: true, calibrated: false, text: { _ in reads += 1; return "SECRET" })
        XCTAssertTrue(view.blocksUncalibratedSource); XCTAssertEqual(reads, 0)
        XCTAssertTrue(view.point(inside: CGPoint(x: 5, y: 5), with: nil))
        let visible = (view.layer.sublayers ?? []).compactMap { $0 as? CAShapeLayer }.filter { !$0.isHidden }
        XCTAssertTrue(visible.contains { ($0.path?.contains(CGPoint(x: 5, y: 5)) ?? false) && $0.fillColor?.alpha == 1 && $0.opacity == 1 })
        let element = try XCTUnwrap((view.accessibilityElements as? [UIAccessibilityElement])?.first)
        XCTAssertEqual(element.accessibilityLabel, "Preparing quiz"); XCTAssertNil(element.accessibilityValue)
    }
    @MainActor func testStudyOnlyHitsItsMasksCreateCanDrawAndInactiveNeverCapturesTouches() {
        let view = AnswerMaskSurface(frame: crop), mask = mask()
        configure(view, mask: mask)
        XCTAssertFalse(view.blocksUncalibratedSource)
        XCTAssertTrue(view.point(inside: CGPoint(x: 200, y: 300), with: nil)); XCTAssertFalse(view.point(inside: CGPoint(x: 10, y: 10), with: nil))
        let visible = (view.layer.sublayers ?? []).compactMap { $0 as? CAShapeLayer }.filter { !$0.isHidden }
        XCTAssertTrue(visible.contains { ($0.path?.contains(CGPoint(x: 121, y: 241)) ?? false) && $0.fillColor?.alpha == 1 }, "Opaque square corners must not expose the covered source")
        configure(view, mask: mask, mode: .create)
        XCTAssertTrue(view.point(inside: CGPoint(x: 10, y: 10), with: nil))
        configure(view, mask: mask, mode: .inactive)
        XCTAssertFalse(view.point(inside: CGPoint(x: 200, y: 300), with: nil))
        XCTAssertTrue((view.accessibilityElements ?? []).isEmpty)
    }
    @MainActor func testMaskRedrawAndRevealCannotModifyRealPencilKitDrawingOrItsExistingUndo() throws {
        let canvas = LassoCanvas(frame: crop), view = AnswerMaskSurface(frame: crop), mask = mask()
        let manager = try XCTUnwrap(canvas.undoManager), groups = manager.groupsByEvent
        manager.removeAllActions(); manager.groupsByEvent = false
        defer { manager.removeAllActions(); manager.groupsByEvent = groups }
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 40, y: 100), to: CGPoint(x: 160, y: 100),
            ink: PKInk(.pen, color: .black), width: 3, creationDate: Date(timeIntervalSince1970: 10)))
        XCTAssertTrue(canvas.precisionInk.pasteDrawing(PKDrawing(strokes: [stroke])))
        let before = try canvas.drawing.strokes.map { try InkVisualFingerprint.value($0) }; XCTAssertTrue(manager.canUndo)
        canvas.addSubview(view)
        for mode: AnswerMaskSurface.Mode in [.study, .create, .replace(mask.id), .inactive] {
            configure(view, mask: mask, mode: mode); configure(view, mask: mask, revealed: true, mode: mode)
            XCTAssertEqual(try canvas.drawing.strokes.map { try InkVisualFingerprint.value($0) }, before)
            XCTAssertTrue(canvas.undoManager === manager)
            XCTAssertTrue(manager.canUndo); XCTAssertFalse(manager.canRedo)
        }
        view.removeFromSuperview(); manager.undo(); XCTAssertEqual(canvas.drawing.strokes.count, 0)
        manager.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 1)
    }
}
