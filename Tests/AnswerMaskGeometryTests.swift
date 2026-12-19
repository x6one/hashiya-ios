import Foundation
import XCTest
@testable import Hashiya

final class AnswerMaskGeometryTests: XCTestCase {
    private let crop = CGRect(x: -30, y: 45, width: 600, height: 800)
    private let selected = AnswerMaskRegion(x: 0.2, y: 0.3, width: 0.4, height: 0.2)
    private var mappings: [PDFInkMapping] {
        [PDFInkMapping(a: 2, b: 0, c: 0, d: -3, tx: 50, ty: 2700),
         PDFInkMapping(a: 0, b: 2, c: 3, d: 0, tx: 30, ty: 100),
         PDFInkMapping(a: -2, b: 0, c: 0, d: 3, tx: 1500, ty: -40),
         PDFInkMapping(a: 0, b: -2, c: -3, d: 0, tx: 2800, ty: 1400)]
    }
    func testSourceRectangleRetainsNonzeroAndNegativeCropOrigins() throws {
        let actual = try XCTUnwrap(AnswerMaskGeometry.sourceRect(selected, crop: crop))
        XCTAssertEqual(actual, CGRect(x: 90, y: 285, width: 240, height: 160))
    }
    func testAllFourCornersUseTheSuppliedTransformInsteadOfAssumingViewAxes() throws {
        let expected = [CGPoint(x: 90, y: 285), CGPoint(x: 330, y: 285), CGPoint(x: 330, y: 445), CGPoint(x: 90, y: 445)]
        for mapping in mappings {
            let corners = try XCTUnwrap(AnswerMaskGeometry.corners(selected, crop: crop, mapping: mapping))
            XCTAssertEqual(corners.count, 4)
            for (actual, source) in zip(corners, expected) {
                XCTAssertEqual(actual.x, mapping.point(source).x, accuracy: 0.000001)
                XCTAssertEqual(actual.y, mapping.point(source).y, accuracy: 0.000001)
            }
        }
    }
    func testForwardAndReversedDragsRoundTripUnderRotationsAndUnequalScales() throws {
        let a = CGPoint(x: 90, y: 285), b = CGPoint(x: 330, y: 445)
        for mapping in mappings {
            for (start, end) in [(a, b), (b, a)] {
                let result = try XCTUnwrap(AnswerMaskGeometry.region(from: mapping.point(start), to: mapping.point(end), crop: crop, mapping: mapping))
                XCTAssertEqual(result.x, selected.x, accuracy: 0.000001); XCTAssertEqual(result.y, selected.y, accuracy: 0.000001)
                XCTAssertEqual(result.width, selected.width, accuracy: 0.000001); XCTAssertEqual(result.height, selected.height, accuracy: 0.000001)
            }
        }
    }
    func testDraggingBeyondThePaperClampsToItsActualCropAndZeroAreaCannotCreateAMask() throws {
        for mapping in mappings {
            let start = mapping.point(CGPoint(x: -500, y: -900)), end = mapping.point(CGPoint(x: 2000, y: 3000))
            XCTAssertEqual(AnswerMaskGeometry.region(from: start, to: end, crop: crop, mapping: mapping), AnswerMaskRegion(x: 0, y: 0, width: 1, height: 1))
            XCTAssertNil(AnswerMaskGeometry.region(from: start, to: start, crop: crop, mapping: mapping))
        }
    }
    func testInvalidCropSingularTransformAndNonfiniteContactsAreRejected() {
        let valid = mappings[0], singular = PDFInkMapping(a: 0, b: 0, c: 0, d: 0, tx: 0, ty: 0)
        for invalid in [CGRect.zero, CGRect(x: 0, y: 0, width: -10, height: 10), CGRect(x: CGFloat.infinity, y: 0, width: 10, height: 10)] {
            XCTAssertNil(AnswerMaskGeometry.sourceRect(selected, crop: invalid))
            XCTAssertNil(AnswerMaskGeometry.region(from: .zero, to: CGPoint(x: 20, y: 20), crop: invalid, mapping: valid))
        }
        XCTAssertNil(AnswerMaskGeometry.corners(selected, crop: crop, mapping: singular))
        XCTAssertNil(AnswerMaskGeometry.region(from: .zero, to: CGPoint(x: 20, y: 20), crop: crop, mapping: singular))
        XCTAssertNil(AnswerMaskGeometry.region(from: CGPoint(x: CGFloat.nan, y: 0), to: .zero, crop: crop, mapping: valid))
    }
    func testChangingViewScaleCannotChangeSavedNormalizedRegions() throws {
        let start = CGPoint(x: 90, y: 285), end = CGPoint(x: 330, y: 445)
        var results: [AnswerMaskRegion] = []
        for scale in [0.2, 0.5, 1, 4] {
            let mapping = PDFInkMapping(a: scale, b: 0, c: 0, d: -scale, tx: 400, ty: 2000)
            results.append(try XCTUnwrap(AnswerMaskGeometry.region(from: mapping.point(start), to: mapping.point(end), crop: crop, mapping: mapping)))
        }
        for result in results {
            XCTAssertEqual(result.x, selected.x, accuracy: 0.000001); XCTAssertEqual(result.y, selected.y, accuracy: 0.000001)
            XCTAssertEqual(result.width, selected.width, accuracy: 0.000001); XCTAssertEqual(result.height, selected.height, accuracy: 0.000001)
        }
    }
}
