import XCTest
@testable import Hashiya

final class PDFInkMappingTests: XCTestCase {
    private let paper = CGRect(x: 20, y: 30, width: 570, height: 740)
    private func corners(_ rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }
    func testCropOriginAndOppositeVerticalAxisAreCalibratedWithoutLosingOffsets() throws {
        let mapping = try XCTUnwrap(PDFInkMapping.calibrated(source: paper, inkCorners: [CGPoint(x: 0, y: 740), CGPoint(x: 570, y: 740), CGPoint(x: 570, y: 0), .zero]))
        XCTAssertEqual(mapping.point(CGPoint(x: 20, y: 30)), CGPoint(x: 0, y: 740))
        XCTAssertEqual(mapping.point(CGPoint(x: 305, y: 400)), CGPoint(x: 285, y: 370))
        XCTAssertEqual(mapping.tx, -20); XCTAssertEqual(mapping.ty, 770)
    }
    func testFourRotationsAndZoomedShearRoundTripUseObservedCorners() throws {
        let transforms = [PDFInkMapping(a: 1, b: 0, c: 0, d: -1, tx: -20, ty: 770),
                          PDFInkMapping(a: 0, b: 1, c: 1, d: 0, tx: -30, ty: -20),
                          PDFInkMapping(a: -1, b: 0, c: 0, d: 1, tx: 590, ty: -30),
                          PDFInkMapping(a: 0, b: -1, c: -1, d: 0, tx: 770, ty: 590),
                          PDFInkMapping(a: 0.7, b: 0.1, c: 0.2, d: -0.7, tx: 15, ty: 820)]
        for expected in transforms {
            let observed = corners(paper).map { CGPoint(x: expected.a * Double($0.x) + expected.c * Double($0.y) + expected.tx,
                                                        y: expected.b * Double($0.x) + expected.d * Double($0.y) + expected.ty) }
            let mapping = try XCTUnwrap(PDFInkMapping.calibrated(source: paper, inkCorners: observed))
            let inverse = try XCTUnwrap(mapping.inverse)
            let source = CGPoint(x: 123, y: 456), ink = mapping.point(source), restored = inverse.point(ink)
            XCTAssertEqual(ink.x, expected.a * source.x + expected.c * source.y + expected.tx, accuracy: 0.001)
            XCTAssertEqual(ink.y, expected.b * source.x + expected.d * source.y + expected.ty, accuracy: 0.001)
            XCTAssertEqual(restored.x, source.x, accuracy: 0.001); XCTAssertEqual(restored.y, source.y, accuracy: 0.001)
        }
    }
    func testUnsettledOrNonAffineCornersCannotProduceAGuessedMapping() {
        XCTAssertNil(PDFInkMapping.calibrated(source: paper, inkCorners: [.zero]))
        XCTAssertNil(PDFInkMapping.calibrated(source: .zero, inkCorners: corners(paper)))
        XCTAssertNil(PDFInkMapping.calibrated(source: paper, inkCorners: [CGPoint(x: CGFloat.nan, y: 0), .zero, .zero, .zero]))
        XCTAssertNil(PDFInkMapping.calibrated(source: paper, inkCorners: [.zero, CGPoint(x: 570, y: 0), CGPoint(x: 500, y: 700), CGPoint(x: 0, y: 740)]))
    }
    func testCollapsedOverlayHasNoInverseAndCannotPretendToMatchSource() {
        XCTAssertNil(PDFInkMapping.calibrated(source: paper, inkCorners: Array(repeating: CGPoint(x: 1, y: 1), count: 4)))
        XCTAssertNil(PDFInkMapping(a: 0, b: 0, c: 0, d: 0, tx: 5, ty: 5).inverse)
    }
}
