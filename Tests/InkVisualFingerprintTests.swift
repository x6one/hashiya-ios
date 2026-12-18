import XCTest
import PencilKit
import UIKit
@testable import Hashiya

final class InkVisualFingerprintTests: XCTestCase {
    @MainActor private func stroke() -> PKStroke {
        let points = [CGPoint(x: 20, y: 40), CGPoint(x: 100, y: 60)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.2, size: CGSize(width: 12, height: 12),
                          opacity: 0.8, force: 0.7, azimuth: 0.4, altitude: 1.2)
        }
        var value = PKStroke(ink: PKInk(.marker, color: UIColor(red: 0.7, green: 0.2, blue: 0.1, alpha: 0.4)),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 10)),
            transform: CGAffineTransform(rotationAngle: .pi / 12), mask: UIBezierPath(rect: CGRect(x: 10, y: 30, width: 110, height: 50)))
        value.randomSeed = 1234; return value
    }
    @MainActor func testNativeArchiveQuantizationDoesNotInventAVisualChange() throws {
        let original = stroke(), data = PKDrawing(strokes: [original]).dataRepresentation()
        let decoded = try XCTUnwrap(PKDrawing(data: data).strokes.first)
        XCTAssertEqual(try InkVisualFingerprint.value(original), try InkVisualFingerprint.value(decoded))
        XCTAssertEqual(try InkVisualFingerprint.color(original.ink.color).key, try InkVisualFingerprint.color(decoded.ink.color).key)
        XCTAssertEqual(decoded.randomSeed, original.randomSeed)
    }
    @MainActor func testColorMaskTransformPressureAndRandomSeedEachInvalidateTheVisualKey() throws {
        let original = stroke(), key = try InkVisualFingerprint.value(original)
        var variants: [PKStroke] = []
        var value = original; value.ink = PKInk(.marker, color: .green); variants.append(value)
        value = original; value.mask = nil; variants.append(value)
        value = original; value.transform = value.transform.translatedBy(x: 20, y: 0); variants.append(value)
        value = original; value.randomSeed += 1; variants.append(value)
        value = original
        value.path = PKStrokePath(controlPoints: original.path.map {
            PKStrokePoint(location: $0.location, timeOffset: $0.timeOffset, size: $0.size, opacity: $0.opacity,
                          force: 0.2, azimuth: $0.azimuth, altitude: $0.altitude)
        }, creationDate: original.path.creationDate); variants.append(value)
        for variant in variants { XCTAssertNotEqual(try InkVisualFingerprint.value(variant), key) }
    }
    @MainActor func testFingerprintDistinguishesRealInkTypeWithoutMutatingAnyNativeStroke() throws {
        let marker = stroke(); var pen = marker; pen.ink = PKInk(.pen, color: marker.ink.color)
        let drawing = PKDrawing(strokes: [marker, pen]), bytes = drawing.dataRepresentation()
        XCTAssertNotEqual(try InkVisualFingerprint.value(marker), try InkVisualFingerprint.value(pen))
        XCTAssertEqual(drawing.dataRepresentation(), bytes)
    }
}
