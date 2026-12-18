import PDFKit
import PencilKit
import UIKit

/// Read-only calibration of the real retained PDF overlay. A zero-sized,
/// detached, stale or unrelated canvas cannot establish source geometry.
@MainActor enum HighlightSourceCalibration {
    /// F05's validated cache pairs a native source word with its four ordered
    /// marker-mask corners. This can calibrate an unmounted page without
    /// navigating the live reader. The caller must validate both cache hashes.
    static func fromTrustedWord(sourceBox: CGRect, stroke: PKStroke) -> PDFInkMapping? {
        guard stroke.ink.inkType == .marker, let mask = stroke.mask, !mask.usesEvenOddFillRule else { return nil }
        var points: [CGPoint] = [], valid = true, closed = false
        mask.cgPath.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                if !points.isEmpty { valid = false }
                points.append(element.points[0].applying(stroke.transform))
            case .addLineToPoint: points.append(element.points[0].applying(stroke.transform))
            case .closeSubpath: closed = true
            default: valid = false
            }
        }
        guard valid, closed, points.count == 4 else { return nil }
        return PDFInkMapping.calibrated(source: sourceBox, inkCorners: points)
    }
    static func capture(page: PDFPage, in view: PDFView, canvas: PKCanvasView) -> PDFInkMapping? {
        guard let document = view.document, page.document === document,
              document.index(for: page) == canvas.tag,
              let window = canvas.window, view.window === window, canvas.isDescendant(of: view),
              view.bounds.width > 0, view.bounds.height > 0,
              canvas.bounds.width > 0, canvas.bounds.height > 0 else { return nil }
        let source = page.bounds(for: view.displayBox)
        let corners = [CGPoint(x: source.minX, y: source.minY), CGPoint(x: source.maxX, y: source.minY),
                       CGPoint(x: source.maxX, y: source.maxY), CGPoint(x: source.minX, y: source.maxY)]
            .map { PDFTextHighlighter.drawingPoint($0, on: page, in: view, canvas: canvas) }
        return PDFInkMapping.calibrated(source: source, inkCorners: corners)
    }
}
extension PDFInkMapping {
    var cgAffine: CGAffineTransform {
        CGAffineTransform(a: CGFloat(a), b: CGFloat(b), c: CGFloat(c), d: CGFloat(d), tx: CGFloat(tx), ty: CGFloat(ty))
    }
}
