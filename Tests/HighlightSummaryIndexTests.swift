import XCTest
import PencilKit
import UIKit
@testable import Hashiya

final class HighlightSummaryIndexTests: XCTestCase {
    @MainActor private func fixture() throws -> (URL, PDFWorkspace, PKStroke) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = LibraryStore(root: root, seedDemo: false)
        let workspace = PDFWorkspace(note: try library.installDemonstration(), root: root)
        let marker = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 30, y: 100), to: CGPoint(x: 130, y: 100),
            ink: PKInk(.marker, color: .yellow), width: 12, creationDate: Date(timeIntervalSince1970: 10)))
        return (root, workspace, marker)
    }
    @MainActor func testRebuildReadsActualMarkersWithoutNavigatingOrWritingSourceFiles() async throws {
        let (root, workspace, marker) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        var pen = marker; pen.ink = PKInk(.pen, color: .yellow)
        let url = workspace.storage.appendingPathComponent("0.drawing")
        let ink = PKDrawing(strokes: [pen, marker]).dataRepresentation(); try ink.write(to: url)
        let original = try Data(contentsOf: workspace.fileURL)
        let index = HighlightSummaryIndex(workspace: workspace)
        await index.refresh()
        XCTAssertTrue(index.drawingFailures.isEmpty); XCTAssertEqual(index.rows.count, 1)
        let row = try XCTUnwrap(index.rows.first)
        XCTAssertEqual(row.plan.indices, [1]); XCTAssertEqual(index.pageNumber(for: row.pageID), 1)
        XCTAssertNil(row.mapping, "An unmounted legacy page cannot invent a source-to-ink transform")
        do {
            _ = try await index.image(for: row)
            XCTFail("Wait for real calibration instead of guessing a source crop")
        } catch { XCTAssertEqual(error as? HighlightSummaryIndex.Failure, .uncalibrated) }
        XCTAssertEqual(workspace.page, 1); XCTAssertEqual(try Data(contentsOf: workspace.fileURL), original)
        XCTAssertEqual(try Data(contentsOf: url), ink)
    }
    @MainActor func testOnlyInvalidatedPageIsReadAgainAndUndoRestoresItsExcerptKey() async throws {
        let (root, workspace, marker) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let original = PKDrawing(strokes: [marker]).dataRepresentation()
        for page in [0, 1] { try original.write(to: workspace.storage.appendingPathComponent("\(page).drawing")) }
        var reads: [String] = []
        let index = HighlightSummaryIndex(workspace: workspace, readDrawing: { url in
            reads.append(url.lastPathComponent); return try Data(contentsOf: url)
        })
        await index.refresh(); XCTAssertEqual(reads.sorted(), ["0.drawing", "1.drawing"])
        let first = index.rows.map(\.plan.visualKey)
        reads = []; await index.refresh(); XCTAssertTrue(reads.isEmpty)
        var moved = marker; moved.transform = CGAffineTransform(translationX: 40, y: 0)
        try PKDrawing(strokes: [moved]).dataRepresentation().write(to: workspace.storage.appendingPathComponent("0.drawing"))
        workspace.invalidateThumbnail(page: 1)
        await index.refresh(); XCTAssertEqual(reads, ["0.drawing"])
        XCTAssertNotEqual(index.rows.first?.plan.visualKey, first.first)
        XCTAssertEqual(index.rows.last?.plan.visualKey, first.last)
        reads = []; try original.write(to: workspace.storage.appendingPathComponent("0.drawing"))
        workspace.invalidateThumbnail(page: 1); await index.refresh()
        XCTAssertEqual(reads, ["0.drawing"]); XCTAssertEqual(index.rows.map(\.plan.visualKey), first)
        reads = []; try FileManager.default.removeItem(at: workspace.storage.appendingPathComponent("0.drawing"))
        workspace.invalidateThumbnail(page: 1); await index.refresh()
        XCTAssertTrue(reads.isEmpty); XCTAssertEqual(index.rows.count, 1)
        XCTAssertEqual(index.rows.first?.plan.visualKey, first.last, "A removed primary drawing cannot leave a ghost summary row")
    }
    @MainActor func testUnreadableDrawingIsReportedAndFutureSourceLinksAreNeverOverwritten() async throws {
        let (root, workspace, marker) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        try PKDrawing(strokes: [marker]).dataRepresentation().write(to: workspace.storage.appendingPathComponent("0.drawing"))
        let broken = Data("unreadable original drawing".utf8), url = workspace.storage.appendingPathComponent("1.drawing")
        try broken.write(to: url)
        try FileManager.default.createDirectory(at: workspace.audioFolder, withIntermediateDirectories: true)
        let future = Data("{\"version\":2,\"pages\":[]}".utf8), cache = TextHighlightCache(folder: workspace.audioFolder).url
        try future.write(to: cache)
        let index = HighlightSummaryIndex(workspace: workspace); await index.refresh()
        XCTAssertEqual(index.rows.count, 1); XCTAssertNotNil(index.drawingFailures[2])
        XCTAssertNotNil(index.sourceLinkWarning)
        XCTAssertEqual(try Data(contentsOf: url), broken); XCTAssertEqual(try Data(contentsOf: cache), future)
    }
    @MainActor func testExplicitRebuildReadsPrimaryFilesEvenWithoutAnInAppInvalidation() async throws {
        let (root, workspace, marker) = try fixture(); defer { try? FileManager.default.removeItem(at: root) }
        let url = workspace.storage.appendingPathComponent("0.drawing")
        try PKDrawing(strokes: [marker]).dataRepresentation().write(to: url)
        let index = HighlightSummaryIndex(workspace: workspace); await index.refresh()
        let old = try XCTUnwrap(index.rows.first?.plan.visualKey)
        var moved = marker; moved.transform = CGAffineTransform(translationX: 40, y: 0)
        let changed = PKDrawing(strokes: [moved]).dataRepresentation(); try changed.write(to: url)
        await index.refresh(force: true)
        XCTAssertEqual(index.rows.count, 1); XCTAssertNotEqual(index.rows.first?.plan.visualKey, old)
        XCTAssertEqual(try Data(contentsOf: url), changed, "A forced derived-index rebuild must not rewrite primary ink")
    }
}
