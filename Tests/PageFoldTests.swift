import XCTest
import PDFKit
@testable import Hashiya

final class PageFoldTests: XCTestCase {
    private func directory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    func testRepeatedSetIsIdempotentAndCategoryIsOptionalAfterReload() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PageFoldStore(folder: root)
        let identity = try AudioPageIdentityStore(folder: root).pageID(number: 7, pageCount: 8)
        try store.set(pageID: identity, category: nil)
        let first = try XCTUnwrap(store.read().first)
        try store.set(pageID: identity, category: .important)
        try store.set(pageID: identity, category: .important)
        let saved = try PageFoldStore(folder: root).read()
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.id, first.id)
        XCTAssertEqual(saved.first?.category, .important)
        try store.set(pageID: identity, category: nil)
        XCTAssertNil(try store.read().first?.category)
        try store.remove(pageID: identity)
        XCTAssertTrue(try store.read().isEmpty)
    }

    func testFoldTracksPageIdentityAcrossInsertionAndRetainsMissingSource() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let identities = AudioPageIdentityStore(folder: root)
        let original = try XCTUnwrap(identities.identities(pageCount: 8, create: true))
        let store = PageFoldStore(folder: root)
        try store.set(pageID: original[6], category: .question)
        let fold = try XCTUnwrap(store.read().first)
        var inserted = original
        inserted.insert(UUID(), at: 2)
        try JSONEncoder().encode(AudioPageIdentityStore.Index(pages: inserted)).write(to: identities.url, options: .atomic)
        XCTAssertEqual(try store.pageNumber(for: fold, pageCount: 9), 8)
        inserted.remove(at: 7)
        try JSONEncoder().encode(AudioPageIdentityStore.Index(pages: inserted)).write(to: identities.url, options: .atomic)
        XCTAssertNil(try store.pageNumber(for: fold, pageCount: 8))
        XCTAssertEqual(try store.read(), [fold], "Missing pages retain their fold; never jump to a different page")
    }

    func testCorruptAndDuplicateIndexesCannotBeOverwritten() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PageFoldStore(folder: root)
        let corrupt = Data("{interrupted".utf8)
        try corrupt.write(to: store.url)
        XCTAssertThrowsError(try store.set(pageID: UUID(), category: .review))
        XCTAssertThrowsError(try store.remove(pageID: UUID()))
        XCTAssertEqual(try Data(contentsOf: store.url), corrupt)
        let fold = PageFold(pageID: UUID(), category: nil)
        let duplicate = try JSONEncoder().encode(PageFoldStore.Index(folds: [fold, fold]))
        try duplicate.write(to: store.url)
        XCTAssertThrowsError(try store.read())
        XCTAssertThrowsError(try store.set(pageID: UUID(), category: nil))
        XCTAssertEqual(try Data(contentsOf: store.url), duplicate)
    }

    @MainActor func testDamagedFoldIndexDoesNotDisableUnrelatedDocumentEditing() throws {
        let root = try directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        library.create("Independent ink and folds")
        let note = try XCTUnwrap(library.notebooks.first)
        let folder = root.appendingPathComponent(note.id.uuidString + "-audio/linked")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bytes = Data("broken fold index".utf8)
        let url = PageFoldStore(folder: folder).url
        try bytes.write(to: url)
        let workspace = PDFWorkspace(note: note, root: root)
        XCTAssertNotNil(workspace.error)
        workspace.saveText(PageText(page: 0, text: "Still writable", x: 20, y: 30))
        XCTAssertEqual(PDFWorkspace(note: note, root: root).texts.first?.text, "Still writable")
        workspace.setPageFold(category: .important)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
    }

    @MainActor func testPageDeletionUndoAndBackupKeepFoldsAndOriginalBytes() async throws {
        let root = try directory(), restoredRoot = try directory()
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: restoredRoot)
        }
        let library = LibraryStore(root: root, seedDemo: false)
        library.create("Legacy compatible folds")
        let note = try XCTUnwrap(library.notebooks.first)
        let workspace = PDFWorkspace(note: note, root: root)
        workspace.appendPaper(.dots); workspace.appendPaper(.lecture)
        let originalPDF = try Data(contentsOf: workspace.fileURL)
        let folder = workspace.audioFolder
        let identities = AudioPageIdentityStore(folder: folder)
        let pages = try XCTUnwrap(identities.identities(pageCount: 3, create: true))
        let store = PageFoldStore(folder: folder)
        try store.set(pageID: pages[1], category: .unclear)
        try store.set(pageID: pages[2], category: .important)
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), originalPDF)
        let folds = try store.read(), index = try Data(contentsOf: store.url)
        try workspace.deletePage(2, note: note, root: root)
        XCTAssertNil(try store.pageNumber(for: folds[0], pageCount: 2))
        XCTAssertEqual(try store.pageNumber(for: folds[1], pageCount: 2), 2)
        XCTAssertEqual(try Data(contentsOf: store.url), index)
        try workspace.undoPageDeletion(note: note, root: root)
        XCTAssertEqual(try store.pageNumber(for: folds[0], pageCount: 3), 2)
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), originalPDF)
        let archive = try await library.exportBackup()
        defer { try? FileManager.default.removeItem(at: archive) }
        let restored = LibraryStore(root: restoredRoot, seedDemo: false)
        let count = try await restored.restoreBackup(archive, policy: .keepBoth)
        XCTAssertEqual(count, 1)
        let restoredFolder = restoredRoot.appendingPathComponent(note.id.uuidString + "-audio/linked")
        XCTAssertEqual(try PageFoldStore(folder: restoredFolder).read(), folds)
        XCTAssertEqual(try Data(contentsOf: restoredFolder.appendingPathComponent("page-folds.json")), index)
        XCTAssertEqual(try Data(contentsOf: restoredRoot.appendingPathComponent(try XCTUnwrap(restored.notebooks.first).file)), originalPDF)
    }
}
