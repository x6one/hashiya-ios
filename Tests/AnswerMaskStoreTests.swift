import Foundation
import XCTest
@testable import Hashiya

final class AnswerMaskStoreTests: XCTestCase {
    private let region = AnswerMaskRegion(x: 0.1, y: 0.2, width: 0.4, height: 0.15)
    private func fixture() -> (URL, AnswerMaskStore) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return (folder, AnswerMaskStore(folder: folder))
    }
    func testReadingAnAbsentMaskIndexDoesNotCreateFiles() throws {
        let (folder, store) = fixture()
        XCTAssertEqual(try store.read(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }
    func testCreateMoveDuplicateDeleteAndReopenKeepStablePageIdentityAndIndependentHistory() throws {
        let (_, store) = fixture(), pageID = UUID()
        let mask = try store.add(pageID: pageID, region: region)
        try store.rate(mask.id, attempt: UUID(), grade: .known, at: Date(timeIntervalSince1970: 100))
        let moved = AnswerMaskRegion(x: 0.2, y: 0.3, width: 0.3, height: 0.2)
        try store.move(mask.id, to: moved)
        let copy = try store.duplicate(mask.id, at: region)
        XCTAssertNotEqual(copy.id, mask.id); XCTAssertEqual(copy.pageID, pageID); XCTAssertTrue(copy.history.isEmpty)
        let reopened = AnswerMaskStore(folder: store.folder)
        let original = try XCTUnwrap(reopened.read().first { $0.id == mask.id })
        XCTAssertEqual(original.pageID, pageID); XCTAssertEqual(original.region, moved)
        XCTAssertEqual(original.history.map(\.grade), [.known])
        try store.remove(mask.id)
        XCTAssertEqual(try reopened.read().map(\.id), [copy.id])
    }
    func testNormalizedRegionsRejectNonfiniteEmptyNegativeAndOffPageGeometry() throws {
        let (_, store) = fixture()
        for bad in [AnswerMaskRegion(x: .nan, y: 0, width: 0.1, height: 0.1),
                    AnswerMaskRegion(x: 0, y: .infinity, width: 0.1, height: 0.1),
                    AnswerMaskRegion(x: -0.01, y: 0, width: 0.1, height: 0.1),
                    AnswerMaskRegion(x: 0, y: 0, width: 0, height: 0.1),
                    AnswerMaskRegion(x: 0.9, y: 0, width: 0.2, height: 0.1),
                    AnswerMaskRegion(x: 0, y: 0.95, width: 0.1, height: 0.1)] {
            XCTAssertFalse(bad.isValid); XCTAssertThrowsError(try store.add(pageID: UUID(), region: bad))
        }
        XCTAssertTrue(region.isValid)
        XCTAssertTrue(AnswerMaskRegion(x: 0, y: 0, width: 1, height: 1).isValid)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path))
    }
    func testCorruptAndFutureIndexesCannotBeOverwrittenByAnyMutation() throws {
        for bytes in [Data("broken original mask index".utf8), Data("{\"version\":2,\"masks\":[]}".utf8),
                      Data("{\"version\":1,\"masks\":[],\"futureField\":\"preserve\"}".utf8)] {
            let (folder, store) = fixture()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try bytes.write(to: store.url)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.add(pageID: UUID(), region: region))
            XCTAssertThrowsError(try store.remove(UUID()))
            XCTAssertEqual(try Data(contentsOf: store.url), bytes)
        }
    }
    func testDuplicateMaskAndAttemptIdentitiesOrInvalidStoredRegionsAreRejectedWithoutRewriting() throws {
        let (folder, store) = fixture(), pageID = UUID(), attempt = UUID()
        let mask = AnswerMask(pageID: pageID, region: region)
        var bad = mask; bad.region.width = -1
        var repeated = mask
        repeated.history = [.init(id: attempt, at: Date(timeIntervalSince1970: 10), grade: .known),
                            .init(id: attempt, at: Date(timeIntervalSince1970: 11), grade: .review)]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for masks in [[mask, mask], [bad], [repeated]] {
            let bytes = try JSONEncoder().encode(AnswerMaskStore.Index(masks: masks)); try bytes.write(to: store.url)
            XCTAssertThrowsError(try store.read()); XCTAssertThrowsError(try store.add(pageID: pageID, region: region))
            XCTAssertEqual(try Data(contentsOf: store.url), bytes)
        }
    }
    func testHiddenAnswersCannotBeGradedAndRevealsNeverPersist() throws {
        let (_, store) = fixture(), mask = try store.add(pageID: UUID(), region: region)
        let before = try Data(contentsOf: store.url)
        var session = AnswerMaskSession()
        XCTAssertThrowsError(try session.rate(mask.id, grade: .known, at: Date(), store: store))
        XCTAssertEqual(try Data(contentsOf: store.url), before)
        let attempt = session.reveal(mask.id)
        XCTAssertEqual(session.reveal(mask.id), attempt); XCTAssertEqual(session.revealed[mask.id], attempt)
        try session.rate(mask.id, grade: .review, at: Date(timeIntervalSince1970: 20), store: store)
        XCTAssertNil(session.revealed[mask.id]); XCTAssertTrue(AnswerMaskSession().revealed.isEmpty)
        XCTAssertEqual(try store.read().first?.history.map(\.grade), [.review])
        let bytes = try Data(contentsOf: store.url)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("revealed"))
    }
    func testSameAttemptCannotRecordTwoGradesOrChangeTheExistingBytes() throws {
        let (_, store) = fixture(), mask = try store.add(pageID: UUID(), region: region), attempt = UUID()
        try store.rate(mask.id, attempt: attempt, grade: .known, at: Date(timeIntervalSince1970: 20))
        let before = try Data(contentsOf: store.url)
        XCTAssertThrowsError(try store.rate(mask.id, attempt: attempt, grade: .unknown, at: Date(timeIntervalSince1970: 21)))
        XCTAssertEqual(try Data(contentsOf: store.url), before)
    }
    func testFailedAtomicSaveKeepsTheRevealAndOriginalDataForRetry() throws {
        let (_, store) = fixture(), mask = try store.add(pageID: UUID(), region: region)
        let before = try Data(contentsOf: store.url)
        var failing = store
        failing.writeData = { _, _ in throw CocoaError(.fileWriteOutOfSpace) }
        var session = AnswerMaskSession(); let attempt = session.reveal(mask.id)
        XCTAssertThrowsError(try session.rate(mask.id, grade: .unknown, at: Date(), store: failing))
        XCTAssertEqual(session.revealed[mask.id], attempt); XCTAssertEqual(try Data(contentsOf: store.url), before)
        try session.rate(mask.id, grade: .unknown, at: Date(), store: store)
        XCTAssertNil(session.revealed[mask.id]); XCTAssertEqual(try store.read().first?.history.count, 1)
    }
    func testHistoryIsBoundedAndNewSessionsCloseAllReveals() throws {
        let (_, store) = fixture(), mask = try store.add(pageID: UUID(), region: region)
        for value in 0..<70 { try store.rate(mask.id, attempt: UUID(), grade: .known, at: Date(timeIntervalSince1970: Double(value))) }
        let history = try XCTUnwrap(store.read().first).history
        XCTAssertEqual(history.count, 64); XCTAssertEqual(history.first?.at, Date(timeIntervalSince1970: 6))
        var session = AnswerMaskSession(); _ = session.reveal(mask.id); session.close(); XCTAssertTrue(session.revealed.isEmpty)
    }
    func testMasksCannotChangeOriginalPDFOrInkBytes() throws {
        let (folder, store) = fixture()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let originals = ["original.pdf": Data("retained PDF bytes".utf8), "0.drawing": Data("retained original ink bytes".utf8)]
        for (name, bytes) in originals { try bytes.write(to: folder.appendingPathComponent(name)) }
        let mask = try store.add(pageID: UUID(), region: region)
        try store.move(mask.id, to: region); _ = try store.duplicate(mask.id, at: region)
        try store.rate(mask.id, attempt: UUID(), grade: .review, at: Date()); try store.remove(mask.id)
        for (name, bytes) in originals { XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), bytes) }
    }
}
