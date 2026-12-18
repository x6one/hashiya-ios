import PDFKit
import PencilKit
import SwiftUI
import UIKit

/// A visible, read-only source preview, also used to obtain native geometry for
/// legacy pages without navigating or mounting anything in the live reader.
struct HighlightSourcePreview: UIViewRepresentable {
    let source: PDFPage
    let drawing: PKDrawing
    let identity: String
    let calibrated: (PDFInkMapping) -> Void
    let failed: (Error) -> Void
    func makeUIView(context: Context) -> HighlightCalibrationView { HighlightCalibrationView() }
    func updateUIView(_ view: HighlightCalibrationView, context: Context) {
        view.onCalibrated = calibrated; view.onFailure = failed
        view.load(source: source, drawing: drawing, identity: identity)
    }
    static func dismantleUIView(_ view: HighlightCalibrationView, coordinator: ()) { view.tearDown() }
}
final class HighlightReadOnlyCanvas: PKCanvasView {
    var ready: (() -> Void)?
    override var undoManager: UndoManager? { nil }
    override var canBecomeFirstResponder: Bool { false }
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { ready?() } }
    override func layoutSubviews() { super.layoutSubviews(); ready?() }
}
final class HighlightCalibrationView: PDFView, PDFPageOverlayViewProvider {
    enum Failure: Error { case unreadableSource }
    var onCalibrated: ((PDFInkMapping) -> Void)?
    var onFailure: ((Error) -> Void)?
    private(set) var canvas: HighlightReadOnlyCanvas?
    private var identity: String?
    private var ink = PKDrawing()
    private var generation = 0
    private var queued = false
    private var delivered = false
    init() {
        super.init(frame: .zero)
        displayMode = .singlePage; displayDirection = .vertical; displayBox = .cropBox
        displaysPageBreaks = false; autoScales = true; isInMarkupMode = true; isUserInteractionEnabled = false
        backgroundColor = .white; accessibilityElementsHidden = true
        pageOverlayViewProvider = self
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    func load(source: PDFPage, drawing: PKDrawing, identity: String) {
        guard self.identity != identity else { return }
        self.identity = identity; generation += 1; queued = false; delivered = false; canvas = nil; ink = drawing
        guard let copy = source.copy() as? PDFPage else {
            document = nil
            let request = generation
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == request else { return }
                self.onFailure?(Failure.unreadableSource)
            }
            return
        }
        let snapshot = PDFDocument(); snapshot.insert(copy, at: 0)
        document = snapshot; autoScales = true; setNeedsLayout(); scheduleCalibration()
    }
    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        let canvas = HighlightReadOnlyCanvas(frame: page.bounds(for: .mediaBox))
        canvas.tag = 0; canvas.contentSize = canvas.bounds.size; canvas.drawing = ink
        canvas.isOpaque = false; canvas.backgroundColor = .clear; canvas.isScrollEnabled = false
        canvas.drawingPolicy = .anyInput; canvas.isUserInteractionEnabled = false
        canvas.drawingGestureRecognizer.isEnabled = false; canvas.accessibilityElementsHidden = true
        canvas.ready = { [weak self] in self?.scheduleCalibration() }
        self.canvas = canvas
        return canvas
    }
    override func layoutSubviews() { super.layoutSubviews(); scheduleCalibration() }
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { scheduleCalibration() } }
    private func scheduleCalibration() {
        guard window != nil, !queued, !delivered else { return }
        queued = true; let request = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == request else { return }
            self.queued = false
            guard !self.delivered, let page = self.document?.page(at: 0), let canvas = self.canvas,
                  let mapping = HighlightSourceCalibration.capture(page: page, in: self, canvas: canvas) else { return }
            self.delivered = true; self.onCalibrated?(mapping)
        }
    }
    func tearDown() {
        generation += 1; onCalibrated = nil; onFailure = nil
        canvas?.ready = nil; canvas = nil; ink = PKDrawing()
        pageOverlayViewProvider = nil; document = nil
    }
}
