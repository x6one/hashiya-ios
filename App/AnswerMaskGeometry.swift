import Foundation

/// Source crop coordinates stay independent of PDF rotation, zoom and split
/// size. The caller supplies the actually calibrated native overlay mapping.
enum AnswerMaskGeometry {
    static func sourceRect(_ region: AnswerMaskRegion, crop: CGRect) -> CGRect? {
        guard region.isValid, valid(crop) else { return nil }
        let result = CGRect(x: crop.minX + CGFloat(region.x) * crop.width, y: crop.minY + CGFloat(region.y) * crop.height,
            width: CGFloat(region.width) * crop.width, height: CGFloat(region.height) * crop.height)
        return valid(result) ? result : nil
    }
    static func corners(_ region: AnswerMaskRegion, crop: CGRect, mapping: PDFInkMapping) -> [CGPoint]? {
        guard mapping.inverse != nil, let rect = sourceRect(region, crop: crop) else { return nil }
        let points = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                      CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)].map(mapping.point)
        return points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) ? points : nil
    }
    static func region(from start: CGPoint, to end: CGPoint, crop: CGRect, mapping: PDFInkMapping) -> AnswerMaskRegion? {
        guard valid(crop), let inverse = mapping.inverse,
              [start.x, start.y, end.x, end.y].allSatisfy({ $0.isFinite }) else { return nil }
        let a = inverse.point(start), b = inverse.point(end)
        guard [a.x, a.y, b.x, b.y].allSatisfy({ $0.isFinite }) else { return nil }
        func unit(_ point: CGPoint) -> CGPoint {
            CGPoint(x: min(1, max(0, (point.x - crop.minX) / crop.width)),
                    y: min(1, max(0, (point.y - crop.minY) / crop.height)))
        }
        let first = unit(a), last = unit(b)
        let result = AnswerMaskRegion(x: Double(min(first.x, last.x)), y: Double(min(first.y, last.y)),
            width: Double(abs(last.x - first.x)), height: Double(abs(last.y - first.y)))
        return result.isValid ? result : nil
    }
    private static func valid(_ rect: CGRect) -> Bool {
        !rect.isNull && rect.size.width > 0 && rect.size.height > 0
            && [rect.minX, rect.minY, rect.maxX, rect.maxY, rect.width, rect.height].allSatisfy({ $0.isFinite })
    }
}
