import PDFKit
import PencilKit
import UIKit

/// Source PDF and native ink share an observed coordinate transform. Render a
/// bounded excerpt without moving the live reader or writing either source.
@MainActor enum HighlightSnippetRenderer {
    enum Failure: Error { case invalidRegion, missingSource, untrustedMapping }
    static func image(page: PDFPage, drawing: PKDrawing, region: CGRect, mapping: PDFInkMapping) throws -> UIImage {
        guard !region.isNull, region.width > 0, region.height > 0,
              region.width <= 100_000, region.height <= 100_000,
              [region.minX, region.minY, region.width, region.height].allSatisfy({ $0.isFinite }) else { throw Failure.invalidRegion }
        guard mapping.inverse != nil else { throw Failure.untrustedMapping }
        guard let source = page.pageRef else { throw Failure.missingSource }
        let format = UIGraphicsImageRendererFormat(); format.opaque = true
        format.scale = min(2, 1600 / max(region.width, region.height))
        guard region.width * format.scale >= 1, region.height * format.scale >= 1 else { throw Failure.invalidRegion }
        let destination = CGRect(origin: .zero, size: region.size)
        return UIGraphicsImageRenderer(size: region.size, format: format).image { context in
            UIColor.white.setFill(); context.fill(destination)
            let cg = context.cgContext
            cg.saveGState()
            cg.translateBy(x: -region.minX, y: -region.minY)
            cg.concatenate(mapping.cgAffine)
            cg.setFillColor(UIColor.black.cgColor); cg.setStrokeColor(UIColor.black.cgColor)
            cg.drawPDFPage(source)
            for annotation in page.annotations { annotation.draw(with: .mediaBox, in: cg) }
            cg.restoreGState()
            // The original PKDrawing renderer owns masks, pressure, seed and
            // compositing. Never paint substitute rectangles over source text.
            drawing.image(from: region, scale: format.scale).draw(in: destination)
        }
    }
}
