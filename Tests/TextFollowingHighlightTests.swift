import XCTest
import Foundation
@testable import Hashiya

/// Input boxes must come from native PDF text, in PDF page coordinates.
/// Keep this geometry policy independent of UIKit and any OCR assumption.
final class TextFollowingHighlightTests: XCTestCase {
    private func word(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ offset: Int, line: Int? = 0) -> TextHighlightWord {
        TextHighlightWord(text: text, bounds: CGRect(x: x, y: y, width: width, height: 20), sourceRange: NSRange(location: offset, length: (text as NSString).length), lineIdentifier: line)
    }
    func testAdjacentWordsProduceOneLineSegmentWithoutDarkOverlap() {
        let words = [word("Study", 20, 100, 55, 0), word("notes", 85, 100, 55, 6)]
        let result = TextFollowingHighlight.segments(in: words, along: [CGPoint(x: 25, y: 110), CGPoint(x: 135, y: 110)], radius: 3)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.snippet, "Study notes")
        XCTAssertEqual(result.first?.bounds, CGRect(x: 20, y: 100, width: 120, height: 20))
        XCTAssertEqual(result.first?.wordRanges, words.map(\.sourceRange))
    }
    func testTwoColumnsNeverBecomeOneLargeHighlightAcrossWhitespace() {
        let words = [word("Left", 20, 100, 60, 0), word("Right", 300, 100, 70, 5)]
        let result = TextFollowingHighlight.segments(in: words, along: [CGPoint(x: 20, y: 110), CGPoint(x: 370, y: 110)], radius: 3)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.map(\.snippet), ["Left", "Right"])
        XCTAssertTrue(result.allSatisfy { $0.bounds.width <= 70 })
    }
    func testArabicReadingOrderUsesSourceRangesAndNotHorizontalDrawingDirection() {
        let words = [word("مهم", 20, 100, 40, 5), word("سؤال", 70, 100, 50, 0)]
        let path = [CGPoint(x: 25, y: 110), CGPoint(x: 115, y: 110)]
        let forward = TextFollowingHighlight.segments(in: words, along: path, radius: 3)
        let reverse = TextFollowingHighlight.segments(in: words, along: Array(path.reversed()), radius: 3)
        XCTAssertEqual(forward.first?.snippet, "سؤال مهم")
        XCTAssertEqual(reverse.first?.snippet, forward.first?.snippet)
        XCTAssertEqual(reverse.map(\.bounds), forward.map(\.bounds))
    }
    func testCrossingTwoRowsKeepsTheirBoxesSeparate() {
        let words = [word("First", 20, 100, 60, 0), word("Second", 20, 150, 70, 6)]
        let result = TextFollowingHighlight.segments(in: words, along: [CGPoint(x: 40, y: 110), CGPoint(x: 40, y: 160)], radius: 3)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(Set(result.map(\.snippet)), ["First", "Second"])
        XCTAssertTrue(result.allSatisfy { $0.bounds.height == 20 })
    }
    func testOnlyActuallyIntersectedWordsAreIncluded() {
        let words = [word("One", 20, 100, 35, 0), word("Two", 65, 100, 35, 4), word("Other", 110, 100, 60, 8)]
        let result = TextFollowingHighlight.segments(in: words, along: [CGPoint(x: 25, y: 110), CGPoint(x: 95, y: 110)], radius: 2)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.snippet, "One Two")
        XCTAssertEqual(result.first?.bounds.maxX, 100)
    }
    func testNoReliableTextOrContactPreservesFreehandFallback() {
        let path = [CGPoint(x: 20, y: 110), CGPoint(x: 100, y: 110)]
        XCTAssertTrue(TextFollowingHighlight.segments(in: [], along: path, radius: 3).isEmpty)
        XCTAssertTrue(TextFollowingHighlight.segments(in: [word("Far", 20, 200, 80, 0)], along: path, radius: 3).isEmpty)
        XCTAssertTrue(TextFollowingHighlight.segments(in: [word("Dot", 20, 100, 80, 0)], along: [CGPoint(x: 50, y: 110)], radius: 3).isEmpty)
    }
    func testInvalidGeometryNeverProducesAHighlight() {
        let words = [word("Text", 20, 100, 80, 0)]
        XCTAssertTrue(TextFollowingHighlight.segments(in: words, along: [CGPoint(x: CGFloat.nan, y: 110), CGPoint(x: 100, y: 110)], radius: 3).isEmpty)
        XCTAssertTrue(TextFollowingHighlight.segments(in: words, along: [.zero, CGPoint(x: 50, y: 100)], radius: -1).isEmpty)
    }
    func testNativeLineIdentitySeparatesEvenCloselySpacedColumns() {
        let words = [word("Left", 20, 100, 60, 0, line: 1), word("Right", 95, 100, 60, 5, line: 2)]
        let result = TextFollowingHighlight.segments(in: words, along: [CGPoint(x: 25, y: 110), CGPoint(x: 150, y: 110)], radius: 3)
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.allSatisfy { $0.bounds.width <= 60 })
    }
    func testUnknownLineIdentityKeepsWordFragmentsSeparateInsteadOfGuessingColumns() {
        let words = [word("Left", 20, 100, 50, 0, line: nil), word("Right", 80, 100, 50, 5, line: nil)]
        let result = TextFollowingHighlight.segments(in: words, along: [CGPoint(x: 25, y: 110), CGPoint(x: 125, y: 110)], radius: 3)
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.allSatisfy { $0.bounds.width <= 50 })
    }

    func testAvoidedMiddleWordCannotBeCoveredByAMergedLineBox() {
        let words = [word("One", 20, 100, 40, 0), word("Skip", 68, 100, 14, 4), word("Three", 90, 100, 35, 9)]
        let path = [CGPoint(x: 30, y: 110), CGPoint(x: 61, y: 110), CGPoint(x: 61, y: 140),
                    CGPoint(x: 87, y: 140), CGPoint(x: 87, y: 110), CGPoint(x: 120, y: 110)]
        let result = TextFollowingHighlight.segments(in: words, along: path, radius: 2)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.map(\.snippet), ["One", "Three"])
        XCTAssertFalse(result.contains { $0.bounds.intersects(words[1].bounds) })
    }

}
