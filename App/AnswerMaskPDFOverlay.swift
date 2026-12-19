import PDFKit
import PencilKit
import UIKit

extension NativePDF.Coordinator {
    func captureAnswerMaskCanvasPinch(_ canvas: LassoCanvas) {
        guard answerMaskCanvasPinches[canvas.tag] == nil, let pinch = canvas.pinchGestureRecognizer else { return }
        answerMaskCanvasPinches[canvas.tag] = pinch.isEnabled
    }
    private func restoreAnswerMaskCanvasPinches() {
        for (index, enabled) in answerMaskCanvasPinches { canvases[index]?.pinchGestureRecognizer?.isEnabled = enabled }
        answerMaskCanvasPinches.removeAll()
    }
    func clearAnswerMaskSurfaces() {
        restoreAnswerMaskCanvasPinches()
        for surface in answerMaskSurfaces.values {
            surface.onLayout = nil; surface.onActivate = nil; surface.onCommit = nil
            surface.configure(masks: [], revealed: [], crop: .zero, mapping: nil, mode: .inactive,
                coveredLabel: "", revealedLabel: "", waitingLabel: "")
            surface.removeFromSuperview()
        }
        answerMaskSurfaces.removeAll(); answerMaskSourceIDs = []; answerMaskSourceDocument = nil; answerMaskVisibleText.removeAll()
        (workspace.view as? ResizingPDFView)?.quizAccessibilityElements = nil
    }
    func refreshAnswerMaskSurfaces() {
        guard !refreshingAnswerMasks else { return }
        refreshingAnswerMasks = true; defer { refreshingAnswerMasks = false }
        guard workspace.answerQuiz.active else {
            restoreAnswerMaskCanvasPinches()
            for (index, surface) in answerMaskSurfaces {
                surface.configure(masks: [], revealed: [], crop: .zero, mapping: nil, mode: .inactive,
                    coveredLabel: "", revealedLabel: "", waitingLabel: "")
                surface.removeFromSuperview()
                if let canvas = canvases[index] { canvas.isUserInteractionEnabled = enabled && workspace.canWriteInk(on: index) }
            }
            answerMaskSourceIDs = []; answerMaskSourceDocument = nil; answerMaskVisibleText.removeAll()
            (workspace.view as? ResizingPDFView)?.quizAccessibilityElements = nil
            return
        }
        (workspace.view as? ResizingPDFView)?.quizAccessibilityElements = []
        answerMaskSourceDocument = ObjectIdentifier(workspace.document)
        answerMaskSourceIDs = (try? AudioPageIdentityStore(folder: workspace.audioFolder).identities(pageCount: workspace.document.pageCount)) ?? []
        for canvas in canvases.values where canvas.window != nil { configureAnswerMaskSurface(on: canvas) }
        projectAnswerMaskAccessibility()
    }
    /// Also called at native overlay creation/window/layout time, before the
    /// first valid conversion. Unready pages receive an opaque shield.
    func configureAnswerMaskSurface(on canvas: LassoCanvas) {
        guard workspace.answerQuiz.active, let pdf = workspace.view,
              let page = workspace.document.page(at: canvas.tag) else { return }
        captureAnswerMaskCanvasPinch(canvas)
        let surface: AnswerMaskSurface
        if let existing = answerMaskSurfaces[canvas.tag] { surface = existing }
        else {
            surface = AnswerMaskSurface(frame: canvas.bounds); surface.layer.zPosition = 200
            answerMaskSurfaces[canvas.tag] = surface
            surface.onLayout = { [weak self, weak canvas] in
                guard let self, let canvas, !self.refreshingAnswerMasks else { return }
                self.refreshingAnswerMasks = true
                self.configureAnswerMaskSurface(on: canvas); self.projectAnswerMaskAccessibility()
                self.refreshingAnswerMasks = false
            }
        }
        // PDFKit can request an overlay before attaching it to its scrolling
        // hierarchy. Install each weakly tracked dependency after attachment,
        // as well as at creation; disabled mask gestures fail immediately.
        var ancestor: UIView? = canvas
        while let node = ancestor, node !== pdf.superview {
            if let scroll = node as? UIScrollView { surface.coordinateScrolling(with: scroll) }
            ancestor = node.superview
        }
        let validIDs = answerMaskSourceDocument == ObjectIdentifier(workspace.document) && answerMaskSourceIDs.count == workspace.document.pageCount
        let id = validIDs && answerMaskSourceIDs.indices.contains(canvas.tag) ? answerMaskSourceIDs[canvas.tag] : nil
        let masks = id.map { pageID in workspace.answerQuiz.masks.filter { $0.pageID == pageID } } ?? []
        surface.frame = canvas.bounds
        let crop = AnswerMaskCalibration.sourceCrop(page) ?? .zero
        // Prepare the shield before inserting a new surface into the live page.
        if surface.superview !== canvas {
            surface.configure(masks: masks, revealed: [], crop: crop, mapping: nil, mode: workspace.answerQuiz.mode,
                coveredLabel: TayyaLocalized("إجابة مغطاة"), revealedLabel: TayyaLocalized("إجابة مكشوفة"), waitingLabel: TayyaLocalized("تجهيز منطقة الاختبار…"))
            canvas.addSubview(surface)
        }
        let mapping = id == nil ? nil : AnswerMaskCalibration.capture(page: page, in: pdf, surface: surface)
        surface.onActivate = { [weak workspace] maskID in _ = workspace?.activateAnswerMask(maskID) }
        surface.onCommit = { [weak self, weak canvas] region, replacing in
            guard let self, let canvas, canvas.tag == self.workspace.page - 1, let id else { return }
            _ = self.workspace.commitAnswerMask(region, pageID: id, replacing: replacing)
        }
        surface.configure(masks: masks, revealed: workspace.answerQuiz.revealed, crop: crop, mapping: mapping, mode: workspace.answerQuiz.mode,
            coveredLabel: TayyaLocalized("إجابة مغطاة"), revealedLabel: TayyaLocalized("إجابة مكشوفة"), waitingLabel: TayyaLocalized("تجهيز منطقة الاختبار…")) { [weak workspace, weak page] maskID in
                guard let workspace, let page, workspace.answerQuiz.revealed.contains(maskID),
                      let mask = workspace.answerQuiz.masks.first(where: { $0.id == maskID && $0.pageID == id }),
                      let rect = AnswerMaskGeometry.sourceRect(mask.region, crop: crop) else { return nil }
                let covered = workspace.answerQuiz.masks.compactMap { other -> CGRect? in
                    guard other.pageID == mask.pageID, !workspace.answerQuiz.revealed.contains(other.id) else { return nil }
                    return AnswerMaskGeometry.sourceRect(other.region, crop: crop)
                }
                return AnswerMaskAccessibleText.text(on: page, revealed: rect, covered: covered)
            }
        canvas.isUserInteractionEnabled = true
        canvas.isRulerActive = false
        canvas.drawingGestureRecognizer.isEnabled = false // last: UIKit tool/ruler setters can re-enable it
        // The canvas is interactive only to host the independent mask child.
        // Keep its own scroll-view zoom out of the parent's PDF pinch route.
        canvas.pinchGestureRecognizer?.isEnabled = false
    }
    func projectAnswerMaskAccessibility() {
        guard let pdf = workspace.view as? ResizingPDFView else { return }
        guard workspace.answerQuiz.active else { pdf.quizAccessibilityElements = nil; return }
        var elements: [Any] = []
        for index in answerMaskSurfaces.keys.sorted() {
            guard let surface = answerMaskSurfaces[index], surface.window != nil, surface.isDescendant(of: pdf),
                  pdf.convert(surface.bounds, from: surface).intersects(pdf.bounds) else { continue }
            elements.append(surface)
            guard !surface.blocksUncalibratedSource, answerMaskSourceIDs.indices.contains(index),
                  let page = workspace.document.page(at: index), let crop = AnswerMaskCalibration.sourceCrop(page) else { continue }
            // Keep ordinary unmasked page text available to VoiceOver, without
            // exposing any mask's answer through PDFKit's underlying tree.
            let regions = workspace.answerQuiz.masks.filter { $0.pageID == answerMaskSourceIDs[index] }.map(\.region)
            guard let bytes = try? JSONEncoder().encode(regions) else { continue }
            let signature = String(describing: ObjectIdentifier(page)) + PDFTextHighlighter.digest(bytes)
            let text: String?
            if let cached = answerMaskVisibleText[index], cached.signature == signature { text = cached.text }
            else {
                text = AnswerMaskAccessibleText.text(on: page, revealed: crop,
                    covered: regions.compactMap { AnswerMaskGeometry.sourceRect($0, crop: crop) })
                answerMaskVisibleText[index] = (signature, text)
            }
            guard let text, !text.isEmpty else { continue }
            let reading = UIAccessibilityElement(accessibilityContainer: pdf)
            reading.accessibilityLabel = TayyaLocalized("نص الصفحة المتاح"); reading.accessibilityValue = text
            reading.accessibilityTraits = .staticText
            reading.accessibilityFrameInContainerSpace = pdf.convert(surface.bounds, from: surface).intersection(pdf.bounds)
            elements.append(reading)
        }
        pdf.quizAccessibilityElements = elements
    }
}
