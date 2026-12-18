import Foundation

/// Calibrated from real PDFView/overlay conversions, not assumed screen axes.
struct PDFInkMapping: Equatable {
    var a: Double; var b: Double; var c: Double; var d: Double; var tx: Double; var ty: Double
    static func calibrated(source: CGRect, inkCorners: [CGPoint]) -> PDFInkMapping? {
        guard inkCorners.count == 4, !source.isNull, source.width > 0, source.height > 0,
              [source.minX, source.minY, source.width, source.height].allSatisfy({ $0.isFinite }),
              inkCorners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let p = inkCorners[0], x = inkCorners[1], y = inkCorners[3]
        let a = Double((x.x - p.x) / source.width), b = Double((x.y - p.y) / source.width)
        let c = Double((y.x - p.x) / source.height), d = Double((y.y - p.y) / source.height)
        let result = PDFInkMapping(a: a, b: b, c: c, d: d,
            tx: Double(p.x) - a * Double(source.minX) - c * Double(source.minY),
            ty: Double(p.y) - b * Double(source.minX) - d * Double(source.minY))
        guard result.inverse != nil else { return nil }
        let check = result.point(CGPoint(x: source.maxX, y: source.maxY))
        guard hypot(check.x - inkCorners[2].x, check.y - inkCorners[2].y) <= 0.01 else { return nil }
        return result
    }
    func point(_ source: CGPoint) -> CGPoint {
        CGPoint(x: a * Double(source.x) + c * Double(source.y) + tx,
                y: b * Double(source.x) + d * Double(source.y) + ty)
    }
    var inverse: PDFInkMapping? {
        let determinant = a * d - b * c
        guard [a, b, c, d, tx, ty, determinant].allSatisfy({ $0.isFinite }), abs(determinant) > 0.000000001 else { return nil }
        let result = PDFInkMapping(a: d / determinant, b: -b / determinant, c: -c / determinant, d: a / determinant,
            tx: (c * ty - d * tx) / determinant, ty: (b * tx - a * ty) / determinant)
        return [result.a, result.b, result.c, result.d, result.tx, result.ty].allSatisfy({ $0.isFinite }) ? result : nil
    }
}
