import UIKit
import PencilKit

enum InkShapeKind { case circle, ellipse, square, rectangle }

struct InkRecognizedShape {
    let kind: InkShapeKind
    let center: CGPoint
    let width: CGFloat
    let height: CGFloat
    let angle: CGFloat
    var outline: [CGPoint] {
        let points: [CGPoint]
        switch kind {
        case .circle, .ellipse:
            points = (0...96).map { index in
                let phase = CGFloat(index) * .pi * 2 / 96
                return CGPoint(x: cos(phase) * width / 2, y: sin(phase) * height / 2)
            }
        case .square, .rectangle:
            let corners = [CGPoint(x: -width / 2, y: -height / 2), CGPoint(x: width / 2, y: -height / 2),
                           CGPoint(x: width / 2, y: height / 2), CGPoint(x: -width / 2, y: height / 2),
                           CGPoint(x: -width / 2, y: -height / 2)]
            var edges: [CGPoint] = []
            for (start, end) in zip(corners, corners.dropFirst()) {
                let count = Int(min(512, max(2, ceil(hypot(end.x - start.x, end.y - start.y) / 4))))
                for index in 0..<count {
                    let fraction = CGFloat(index) / CGFloat(count)
                    edges.append(CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction))
                }
            }
            edges.append(corners[0]); points = edges
        }
        let transform = CGAffineTransform(rotationAngle: angle).concatenating(CGAffineTransform(translationX: center.x, y: center.y))
        return points.map { $0.applying(transform) }
    }
}

/// Conservative geometric proposals never replace handwriting automatically.
/// Only an explicit confirmation edits a completed, still-current native stroke.
enum InkShapeRecognition {
    private struct Bounds {
        let angle: CGFloat
        let minimum: CGPoint
        let maximum: CGPoint
        var width: CGFloat { maximum.x - minimum.x }
        var height: CGFloat { maximum.y - minimum.y }
        var center: CGPoint {
            CGPoint(x: (minimum.x + maximum.x) / 2, y: (minimum.y + maximum.y) / 2)
                .applying(CGAffineTransform(rotationAngle: angle))
        }
    }
    static func detect(_ input: [CGPoint]) -> InkRecognizedShape? {
        guard input.count >= 12, input.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let original = bounds(input, angle: 0)
        let diagonal = hypot(original.width, original.height)
        guard original.width >= 36, original.height >= 36, diagonal.isFinite,
              let first = input.first, let last = input.last, distance(first, last) <= diagonal * 0.18 else { return nil }
        let lengths = zip(input, input.dropFirst()).map { distance($0, $1) }
        let length = lengths.reduce(0, +)
        guard length.isFinite, length >= diagonal * 1.8, length <= diagonal * 4.5 else { return nil }
        let points = resample(input, lengths: lengths, length: length)
        let count = CGFloat(points.count)
        let mean = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / count, y: $0.y + $1.y / count) }
        var xx: CGFloat = 0, yy: CGFloat = 0, xy: CGFloat = 0
        for point in points {
            let x = point.x - mean.x, y = point.y - mean.y
            xx += x * x; yy += y * y; xy += x * y
        }
        guard xx.isFinite, yy.isFinite, xy.isFinite else { return nil }
        let ellipse = bounds(points, angle: atan2(2 * xy, xx - yy) / 2)
        let hull = convexHull(points)
        let area = polygonArea(hull)
        // Symmetric squares have no stable PCA axis. Fit their four real
        // edges first; an arbitrary PCA axis must not turn them into circles.
        if let rectangle = rectangularShape(points, hull: hull, area: area) { return rectangle }
        if ellipse.width >= 36, ellipse.height >= 36 {
            let local = points.map { $0.applying(CGAffineTransform(rotationAngle: -ellipse.angle)) }
            let cx = (ellipse.minimum.x + ellipse.maximum.x) / 2
            let cy = (ellipse.minimum.y + ellipse.maximum.y) / 2
            let error = local.reduce(CGFloat.zero) {
                $0 + abs(hypot(($1.x - cx) / (ellipse.width / 2), ($1.y - cy) / (ellipse.height / 2)) - 1) / count
            }
            let coverage = area / (ellipse.width * ellipse.height)
            if error <= 0.12, coverage >= 0.62, coverage <= 0.88 {
                let circular = abs(ellipse.width - ellipse.height) / max(ellipse.width, ellipse.height) <= 0.12
                let diameter = (ellipse.width + ellipse.height) / 2
                return InkRecognizedShape(kind: circular ? .circle : .ellipse, center: ellipse.center,
                                          width: circular ? diameter : ellipse.width,
                                          height: circular ? diameter : ellipse.height, angle: ellipse.angle)
            }
        }
        return nil
    }

    private static func rectangularShape(_ points: [CGPoint], hull: [CGPoint], area: CGFloat) -> InkRecognizedShape? {
        let count = CGFloat(points.count)
        guard hull.count >= 4 else { return nil }
        var rectangle = bounds(points, angle: 0)
        for (start, end) in zip(hull, hull.dropFirst() + [hull[0]]) {
            let proposed = bounds(points, angle: atan2(end.y - start.y, end.x - start.x))
            if proposed.width * proposed.height < rectangle.width * rectangle.height { rectangle = proposed }
        }
        guard rectangle.width >= 36, rectangle.height >= 36,
              area / (rectangle.width * rectangle.height) >= 0.86 else { return nil }
        let local = points.map { point -> CGPoint in
            let rotated = point.applying(CGAffineTransform(rotationAngle: -rectangle.angle))
            return CGPoint(x: (rotated.x - rectangle.minimum.x) / rectangle.width,
                           y: (rotated.y - rectangle.minimum.y) / rectangle.height)
        }
        let error = local.reduce(CGFloat.zero) { result, point in
            result + min(min(abs(point.x), abs(1 - point.x)), min(abs(point.y), abs(1 - point.y))) / count
        }
        let corners = [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        guard error <= 0.10, corners.allSatisfy({ corner in local.contains { distance($0, corner) <= 0.18 } }) else { return nil }
        let square = abs(rectangle.width - rectangle.height) / max(rectangle.width, rectangle.height) <= 0.12
        let side = (rectangle.width + rectangle.height) / 2
        return InkRecognizedShape(kind: square ? .square : .rectangle, center: rectangle.center,
                                  width: square ? side : rectangle.width, height: square ? side : rectangle.height, angle: rectangle.angle)
    }

    static func fittedStroke(_ stroke: PKStroke) -> PKStroke? {
        guard stroke.mask == nil,
              stroke.path.allSatisfy({ $0.size.width.isFinite && $0.size.width > 0 && $0.size.height.isFinite && $0.size.height > 0
                  && $0.timeOffset.isFinite && $0.timeOffset >= 0 && $0.force.isFinite && $0.opacity.isFinite }),
              let shape = detect(stroke.path.map(\.location)), let first = stroke.path.first, let last = stroke.path.last else { return nil }
        let original = Array(stroke.path), outline = shape.outline
        let duration = max(0.01, last.timeOffset - first.timeOffset)
        let samples = outline.enumerated().map { index, point -> PKStrokePoint in
            let fraction = Double(index) / Double(outline.count - 1)
            let sample = original[min(original.count - 1, Int(fraction * Double(original.count - 1)))]
            return PKStrokePoint(location: point, timeOffset: fraction * duration, size: sample.size,
                                 opacity: sample.opacity, force: sample.force, azimuth: sample.azimuth, altitude: sample.altitude)
        }
        var result = stroke
        result.path = PKStrokePath(controlPoints: samples, creationDate: stroke.path.creationDate)
        return result
    }

    private static func bounds(_ points: [CGPoint], angle: CGFloat) -> Bounds {
        let transform = CGAffineTransform(rotationAngle: -angle)
        let local = points.map { $0.applying(transform) }
        return Bounds(angle: angle, minimum: CGPoint(x: local.map(\.x).min() ?? 0, y: local.map(\.y).min() ?? 0),
                      maximum: CGPoint(x: local.map(\.x).max() ?? 0, y: local.map(\.y).max() ?? 0))
    }
    private static func resample(_ points: [CGPoint], lengths: [CGFloat], length: CGFloat) -> [CGPoint] {
        var result: [CGPoint] = [], segment = 0, traversed: CGFloat = 0
        for index in 0..<128 {
            let target = (CGFloat(index) / 128) * length
            while segment < lengths.count - 1 && traversed + lengths[segment] < target {
                traversed += lengths[segment]; segment += 1
            }
            let fraction = lengths[segment] > 0 ? min(1, max(0, (target - traversed) / lengths[segment])) : 0
            result.append(CGPoint(x: points[segment].x + (points[segment + 1].x - points[segment].x) * fraction,
                                  y: points[segment].y + (points[segment + 1].y - points[segment].y) * fraction))
        }
        return result
    }
    private static func convexHull(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func half(_ input: [CGPoint]) -> [CGPoint] {
            var result: [CGPoint] = []
            for point in input {
                while result.count >= 2 {
                    let a = result[result.count - 2], b = result[result.count - 1]
                    if (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) > 0.000001 { break }
                    result.removeLast()
                }
                result.append(point)
            }
            return result
        }
        return Array(half(sorted).dropLast()) + Array(half(Array(sorted.reversed())).dropLast())
    }
    private static func polygonArea(_ points: [CGPoint]) -> CGFloat {
        guard let first = points.first else { return 0 }
        return abs(zip(points, points.dropFirst() + [first]).reduce(CGFloat.zero) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
    }
    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
