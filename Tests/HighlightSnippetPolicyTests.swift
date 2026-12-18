import XCTest
@testable import Hashiya

final class HighlightSnippetPolicyTests: XCTestCase {
    private let page = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let canvas = CGRect(x: 0, y: 0, width: 600, height: 800)
    private func stroke(_ index: Int, x: CGFloat, y: CGFloat = 100, kind: HighlightInkKind = .marker,
                        hash: String = "a", color: HighlightRGB? = nil) -> HighlightStrokeSample {
        HighlightStrokeSample(index: index, kind: kind, bounds: CGRect(x: x, y: y, width: 40, height: 12),
            fingerprint: String(repeating: hash, count: 64), color: color ?? HighlightRGB(red: 1, green: 1, blue: 0)!)
    }
    private func rows(_ strokes: [HighlightStrokeSample], links: [TextHighlightLink] = []) throws -> [HighlightSnippetPlan] {
        try HighlightSnippetPolicy.rows(pageID: page, canvasBounds: canvas, sourceKey: "source-1", strokes: strokes, trustedLinks: links)
    }
    func testOnlyActualMarkerKindCreatesEntriesEvenWhenPensHaveTheSameColor() throws {
        let result = try rows([stroke(0, x: 20, kind: .other), stroke(1, x: 100)])
        XCTAssertEqual(result.count, 1); XCTAssertEqual(result.first?.indices, [1])
        XCTAssertNil(result.first?.snippet, "A colored path or text-only OCR cannot invent source words")
    }
    func testValidatedNativeWordGroupKeepsSourceOrderAndActualColor() throws {
        let group = UUID()
        let links = [TextHighlightLink(groupID: group, strokeIndex: 0, snippet: "تعريف", sourceRange: TextHighlightSourceRange(NSRange(location: 20, length: 5)), sourceBox: TextHighlightSourceBox(CGRect(x: 20, y: 100, width: 40, height: 12))),
                     TextHighlightLink(groupID: group, strokeIndex: 1, snippet: "مهم", sourceRange: TextHighlightSourceRange(NSRange(location: 26, length: 3)), sourceBox: TextHighlightSourceBox(CGRect(x: 70, y: 100, width: 40, height: 12)))]
        let result = try rows([stroke(0, x: 20), stroke(1, x: 70, hash: "b")], links: links.reversed())
        XCTAssertEqual(result.count, 1); XCTAssertEqual(result.first?.indices, [0, 1])
        XCTAssertEqual(result.first?.snippet, "تعريف مهم")
        XCTAssertTrue(try XCTUnwrap(result.first?.region).contains(CGRect(x: 20, y: 100, width: 90, height: 12)))
    }
    func testDifferentActualColorsCannotBeMergedByAnOldSharedGroupID() throws {
        let group = UUID()
        let links = (0..<2).map { TextHighlightLink(groupID: group, strokeIndex: $0, snippet: "Word", sourceRange: TextHighlightSourceRange(NSRange(location: $0 * 5, length: 4)), sourceBox: TextHighlightSourceBox(CGRect(x: 20, y: 100, width: 40, height: 12))) }
        let result = try rows([stroke(0, x: 20), stroke(1, x: 70, hash: "b", color: HighlightRGB(red: 0, green: 1, blue: 0))], links: links)
        XCTAssertEqual(result.count, 2); XCTAssertEqual(Set(result.map { $0.color.key }).count, 2)
    }
    func testNearbyInkChangesOnlyTheSnippetItActuallyIntersects() throws {
        let initial = try rows([stroke(0, x: 20), stroke(1, x: 350, hash: "b")])
        let edited = try rows([stroke(0, x: 20), stroke(1, x: 350, hash: "b"), stroke(2, x: 25, kind: .other, hash: "c")])
        XCTAssertEqual(initial.count, 2); XCTAssertEqual(edited.count, 2)
        XCTAssertNotEqual(initial.first?.visualKey, edited.first?.visualKey)
        XCTAssertEqual(initial.last?.visualKey, edited.last?.visualKey)
    }
    func testErasingEarlierInkDoesNotInvalidateASeparateUnchangedSnippetAndUndoRestoresKeys() throws {
        let original = [stroke(0, x: 20), stroke(1, x: 350, hash: "b")]
        let initial = try rows(original)
        let erased = try rows([stroke(0, x: 350, hash: "b")])
        XCTAssertEqual(erased.count, 1)
        XCTAssertEqual(erased.first?.visualKey, initial.last?.visualKey, "Array index changes alone must not rerender unchanged visual content")
        XCTAssertEqual(try rows(original).map(\.visualKey), initial.map(\.visualKey))
    }
    func testDuplicateStrokeIndicesOrLinksAreRejectedAndContextStaysOnPaper() throws {
        XCTAssertThrowsError(try rows([stroke(0, x: 20), stroke(0, x: 30)]))
        let group = UUID(), link = TextHighlightLink(groupID: group, strokeIndex: 0, snippet: "Word", sourceRange: TextHighlightSourceRange(NSRange(location: 0, length: 4)), sourceBox: TextHighlightSourceBox(CGRect(x: 1, y: 1, width: 40, height: 12)))
        XCTAssertThrowsError(try rows([stroke(0, x: 1)], links: [link, link]))
        let result = try rows([stroke(0, x: 1, y: 1)])
        XCTAssertTrue(canvas.contains(try XCTUnwrap(result.first?.region)))
    }
    func testLargeIndexCanBoundEachDerivedKeyBeforeRetainingAllRows() throws {
        let samples = (0..<250).map { index in
            stroke(index, x: CGFloat(index % 10) * 50 + 5, y: CGFloat(index / 10) * 25 + 5)
        }
        var calls = 0, largestContext = 0
        let bounded = String(repeating: "a", count: 64)
        let result = try HighlightSnippetPolicy.rows(pageID: page, canvasBounds: canvas, sourceKey: "source",
            strokes: samples, trustedLinks: [], keyForData: { data in
                calls += 1; largestContext = max(largestContext, data.count); return bounded
            })
        XCTAssertEqual(result.count, 250); XCTAssertEqual(calls, 250)
        XCTAssertGreaterThan(largestContext, 64)
        XCTAssertTrue(result.allSatisfy { $0.visualKey == bounded }, "Do not retain full context JSON in every native image-cache key")
    }
}
