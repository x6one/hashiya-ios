import XCTest
import PencilKit
import UIKit
@testable import Hashiya

final class InkShapeTests: XCTestCase {
    private func ellipse(width: CGFloat, height: CGFloat, angle: CGFloat = 0) -> [CGPoint] {
        (0...96).map { index in
            let phase = CGFloat(index) * .pi * 2 / 96
            return CGPoint(x: cos(phase) * width / 2, y: sin(phase) * height / 2)
                .applying(CGAffineTransform(rotationAngle: angle)).applying(CGAffineTransform(translationX: 140, y: 180))
        }
    }
    private func rectangle(width: CGFloat, height: CGFloat, angle: CGFloat = 0) -> [CGPoint] {
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: width, y: 0), CGPoint(x: width, y: height), CGPoint(x: 0, y: height), .zero]
        var points: [CGPoint] = []
        for (start, end) in zip(corners, corners.dropFirst()) {
            for i in 0..<16 {
                let fraction = CGFloat(i) / 16
                points.append(CGPoint(x: start.x + (end.x - start.x) * fraction, y: start.y + (end.y - start.y) * fraction)
                    .applying(CGAffineTransform(rotationAngle: angle)))
            }
        }
        points.append(points[0]); return points
    }
    func testCircleEllipseAndRectangleRecognizeBothDrawingDirectionsAndRotations() throws {
        for reversed in [false, true] {
            let angles: [CGFloat] = [0, .pi / 6, .pi / 2]
            for angle in angles {
                for (points, expected) in [(ellipse(width: 100, height: 100, angle: angle), InkShapeKind.circle),
                                           (ellipse(width: 180, height: 80, angle: angle), .ellipse),
                                           (rectangle(width: 100, height: 100, angle: angle), .square),
                                           (rectangle(width: 180, height: 80, angle: angle), .rectangle)] {
                    let path = reversed ? Array(points.reversed()) : points
                    let shape = try XCTUnwrap(InkShapeRecognition.detect(path))
                    XCTAssertEqual(shape.kind, expected)
                    let elongated = expected == .ellipse || expected == .rectangle
                    XCTAssertEqual(max(shape.width, shape.height), elongated ? 180 : 100, accuracy: 4)
                    XCTAssertEqual(min(shape.width, shape.height), elongated ? 80 : 100, accuracy: 4)
                    let last = try XCTUnwrap(shape.outline.last)
                    XCTAssertLessThan(hypot(shape.outline[0].x - last.x, shape.outline[0].y - last.y), 0.01)
                    XCTAssertGreaterThanOrEqual(shape.width, 36)
                    XCTAssertGreaterThanOrEqual(shape.height, 36)
                }
            }
        }
    }
    func testOpenTextDotInvalidAndUncertainPathsNeverBecomeShapes() {
        XCTAssertNil(InkShapeRecognition.detect([.zero, CGPoint(x: 100, y: 0)]))
        XCTAssertNil(InkShapeRecognition.detect(ellipse(width: 4, height: 4)))
        XCTAssertNil(InkShapeRecognition.detect(Array(ellipse(width: 100, height: 100).prefix(60))))
        XCTAssertNil(InkShapeRecognition.detect([CGPoint(x: CGFloat.nan, y: 10)]))
        let writing = (0...80).map { CGPoint(x: CGFloat($0) * 3, y: sin(CGFloat($0) / 4) * 30) }
        XCTAssertNil(InkShapeRecognition.detect(writing))
    }
    func testRecognizedShapePreservesOriginalInkTransformAndRejectsPartialEraseMask() throws {
        let points = ellipse(width: 120, height: 120)
        let samples = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.01, size: CGSize(width: 5, height: 5), opacity: 0.8, force: 0.7, azimuth: 0, altitude: 1)
        }
        var stroke = PKStroke(ink: PKInk(.pencil, color: .blue), path: PKStrokePath(controlPoints: samples, creationDate: Date(timeIntervalSince1970: 10)))
        stroke.transform = CGAffineTransform(translationX: 40, y: 50)
        let edited = try XCTUnwrap(InkShapeRecognition.fittedStroke(stroke))
        XCTAssertEqual(edited.ink.inkType, .pencil)
        XCTAssertEqual(edited.ink.color, .blue)
        XCTAssertEqual(edited.transform, stroke.transform)
        XCTAssertEqual(edited.path.creationDate, stroke.path.creationDate)
        XCTAssertEqual(edited.path.first?.size.width, 5)
        stroke.mask = UIBezierPath(rect: CGRect(x: 140, y: 180, width: 100, height: 100))
        XCTAssertNil(InkShapeRecognition.fittedStroke(stroke))
    }
}
