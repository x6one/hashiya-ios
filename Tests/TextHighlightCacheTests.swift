import XCTest
import Foundation
@testable import Hashiya

final class TextHighlightCacheTests: XCTestCase {
    private func page(_ id: UUID = UUID()) -> TextHighlightPageCache {
        let link = TextHighlightLink(groupID: UUID(), strokeIndex: 2, snippet: "تعريف مهم",
            sourceRange: TextHighlightSourceRange(NSRange(location: 14, length: 9)),
            sourceBox: TextHighlightSourceBox(CGRect(x: 20, y: 100, width: 90, height: 20)))
        return TextHighlightPageCache(pageID: id, drawingDigest: String(repeating: "a", count: 64),
            sourceDigest: String(repeating: "b", count: 64), links: [link])
    }
    func testSourceLinksRoundTripUnderTheirStablePageIdentity() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TextHighlightCache(folder: root), first = page(), second = page()
        try store.save(first); try store.save(second)
        XCTAssertEqual(try store.read().count, 2)
        XCTAssertEqual(try store.current(pageID: first.pageID, drawingDigest: first.drawingDigest, sourceDigest: first.sourceDigest), first)
        XCTAssertEqual(try TextHighlightCache(folder: root).current(pageID: second.pageID, drawingDigest: second.drawingDigest, sourceDigest: second.sourceDigest), second)
    }
    func testOutdatedDrawingOrPDFCannotReturnStaleSourceLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TextHighlightCache(folder: root), record = page()
        try store.save(record)
        let bytes = try Data(contentsOf: store.url)
        XCTAssertNil(try store.current(pageID: record.pageID, drawingDigest: String(repeating: "c", count: 64), sourceDigest: record.sourceDigest))
        XCTAssertNil(try store.current(pageID: record.pageID, drawingDigest: record.drawingDigest, sourceDigest: String(repeating: "c", count: 64)))
        XCTAssertNil(try store.current(pageID: UUID(), drawingDigest: record.drawingDigest, sourceDigest: record.sourceDigest))
        XCTAssertEqual(try Data(contentsOf: store.url), bytes)
    }
    func testCorruptOrUnknownVersionIndexIsNeverOverwrittenAsAnEmptyIndex() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TextHighlightCache(folder: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for bytes in [Data([0xff, 0x00]), try JSONEncoder().encode(TextHighlightCache.Index(version: 2, pages: []))] {
            try bytes.write(to: store.url, options: .atomic)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(page()))
            XCTAssertEqual(try Data(contentsOf: store.url), bytes)
        }
    }
    func testDuplicatePagesOrStrokeReferencesCannotBeTrusted() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TextHighlightCache(folder: root), record = page()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var duplicateStroke = record
        var copy = record.links[0]; copy.id = UUID(); duplicateStroke.links.append(copy)
        for invalid in [TextHighlightCache.Index(pages: [record, record]), TextHighlightCache.Index(pages: [duplicateStroke])] {
            let bytes = try JSONEncoder().encode(invalid); try bytes.write(to: store.url)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.save(page()))
            XCTAssertEqual(try Data(contentsOf: store.url), bytes)
        }
    }
    func testInvalidIncomingRecordCannotReplaceTheLastGoodIndex() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TextHighlightCache(folder: root), record = page()
        try store.save(record)
        let bytes = try Data(contentsOf: store.url)
        var invalid = record; invalid.links[0].strokeIndex = -1
        XCTAssertThrowsError(try store.save(invalid))
        invalid = record; invalid.links[0].sourceBox.width = 0
        XCTAssertThrowsError(try store.save(invalid))
        invalid = record; invalid.drawingDigest = "not-a-digest"
        XCTAssertThrowsError(try store.save(invalid))
        XCTAssertEqual(try Data(contentsOf: store.url), bytes)
        XCTAssertEqual(try store.read(), [record])
    }
    func testBlockedParentWriteCannotClobberAnExistingFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = Data("Existing user file".utf8)
        try original.write(to: root)
        XCTAssertThrowsError(try TextHighlightCache(folder: root).save(page()))
        XCTAssertEqual(try Data(contentsOf: root), original)
    }
}
