import PDFKit
import UIKit

/// Maps the immutable PDF source crop to a separate UIView surface. This is
/// deliberately NOT a PencilKit drawing-coordinate transform: UIKit supplies
/// the surface's actual origin, bounds, zoom and ancestor transforms.
@MainActor enum AnswerMaskCalibration {
    static func sourceCrop(_ page: PDFPage) -> CGRect? {
        guard let native = page.pageRef else { return nil }
        let crop = native.getBoxRect(.cropBox).intersection(native.getBoxRect(.mediaBox))
        guard !crop.isNull, crop.size.width > 0, crop.size.height > 0,
              [crop.minX, crop.minY, crop.maxX, crop.maxY].allSatisfy({ $0.isFinite }) else { return nil }
        return crop
    }
    static func capture(page: PDFPage, in pdf: PDFView, surface: UIView) -> PDFInkMapping? {
        guard let document = pdf.document, page.document === document, document.index(for: page) != NSNotFound,
              let window = pdf.window, surface.window === window, surface.isDescendant(of: pdf),
              pdf.bounds.width > 0, pdf.bounds.height > 0, surface.bounds.width > 0, surface.bounds.height > 0,
              let crop = sourceCrop(page) else { return nil }
        let corners = [CGPoint(x: crop.minX, y: crop.minY), CGPoint(x: crop.maxX, y: crop.minY),
                       CGPoint(x: crop.maxX, y: crop.maxY), CGPoint(x: crop.minX, y: crop.maxY)]
            .map { surface.convert(pdf.convert($0, from: page), from: pdf) }
        return PDFInkMapping.calibrated(source: crop, inkCorners: corners)
    }
}
