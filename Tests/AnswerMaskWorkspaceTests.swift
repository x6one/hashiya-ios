import XCTest
import PencilKit
@testable import Hashiya

final class AnswerMaskWorkspaceTests: XCTestCase {
    @MainActor private func fixture() throws -> (URL, Notebook, PDFWorkspace) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false), note = try library.installDemonstration()
        return (root, note, PDFWorkspace(note: note, root: root))
    }
    private let region = AnswerMaskRegion(x: 0.2, y: 0.3, width: 0.4, height: 0.2)
    @MainActor private func create(_ workspace: PDFWorkspace) throws -> UUID {
        XCTAssertTrue(workspace.beginAnswerQuiz()); workspace.beginAnswerMaskCreation()
        let pageID = try workspace.answerMaskCurrentPageID()
        XCTAssertTrue(workspace.commitAnswerMask(region, pageID: pageID, replacing: nil))
        return try XCTUnwrap(workspace.answerQuiz.selected)
    }
    @MainActor func testActualWorkspaceGradesOnlyRevealedMasksWithoutChangingOriginalPDFInkOrPen() throws {
        let (_, _, workspace) = try fixture()
        let pdf = try Data(contentsOf: workspace.fileURL)
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 40, y: 100), to: CGPoint(x: 160, y: 100),
            ink: PKInk(.pen, color: .black), width: 3, creationDate: Date(timeIntervalSince1970: 10)))
        let ink = PKDrawing(strokes: [stroke]).dataRepresentation(), url = workspace.storage.appendingPathComponent("0.drawing")
        try ink.write(to: url); workspace.tool = .ink
        let color = workspace.inkColor, width = workspace.inkWidth
        let id = try create(workspace)
        XCTAssertFalse(workspace.gradeAnswerMask(.known, at: Date(timeIntervalSince1970: 10)))
        XCTAssertTrue(workspace.activateAnswerMask(id)); XCTAssertTrue(workspace.answerQuiz.revealed.contains(id))
        XCTAssertTrue(workspace.gradeAnswerMask(.known, at: Date(timeIntervalSince1970: 10)))
        XCTAssertTrue(workspace.answerQuiz.revealed.isEmpty)
        XCTAssertEqual(try workspace.answerMaskStore.read().first?.history.map(\.grade), [.known])
        workspace.endAnswerQuiz(); XCTAssertFalse(workspace.answerQuiz.active)
        XCTAssertTrue(workspace.beginAnswerQuiz()); XCTAssertTrue(workspace.answerQuiz.revealed.isEmpty)
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), pdf); XCTAssertEqual(try Data(contentsOf: url), ink)
        XCTAssertEqual(workspace.tool, .ink); XCTAssertEqual(workspace.inkColor, color); XCTAssertEqual(workspace.inkWidth, width)
    }
    @MainActor func testUnreadableMaskIndexCannotStartQuizOrOverwriteTheFile() throws {
        let (_, _, workspace) = try fixture()
        try FileManager.default.createDirectory(at: workspace.audioFolder, withIntermediateDirectories: true)
        let bytes = Data("{\"version\":9,\"masks\":[]}".utf8); try bytes.write(to: workspace.answerMaskStore.url)
        XCTAssertFalse(workspace.beginAnswerQuiz()); XCTAssertFalse(workspace.answerQuiz.active)
        XCTAssertNotNil(workspace.error); XCTAssertEqual(try Data(contentsOf: workspace.answerMaskStore.url), bytes)
    }
    @MainActor func testFailedStoreOperationRetainsTheCurrentRevealForRetry() throws {
        let (_, _, workspace) = try fixture(), id = try create(workspace)
        XCTAssertTrue(workspace.activateAnswerMask(id))
        let url = workspace.answerMaskStore.url, backup = url.appendingPathExtension("retained-test-copy")
        let bytes = try Data(contentsOf: url)
        try FileManager.default.moveItem(at: url, to: backup)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertThrowsError(try Data(contentsOf: url), "Prove the real filesystem failure before invoking the production boundary")
        XCTAssertFalse(workspace.gradeAnswerMask(.unknown, at: Date()))
        XCTAssertTrue(workspace.answerQuiz.revealed.contains(id)); XCTAssertNotNil(workspace.error)
        XCTAssertEqual(try Data(contentsOf: backup), bytes)
        try FileManager.default.removeItem(at: url); try FileManager.default.moveItem(at: backup, to: url)
        XCTAssertTrue(workspace.gradeAnswerMask(.unknown, at: Date()))
        XCTAssertTrue(workspace.answerQuiz.revealed.isEmpty)
    }
    @MainActor func testChangingPageClearsRevealsAndCannotCarryAReplacementToAnotherPage() throws {
        let (_, _, workspace) = try fixture(), id = try create(workspace)
        XCTAssertTrue(workspace.activateAnswerMask(id)); XCTAssertTrue(workspace.replaceAnswerMask(id))
        workspace.page = 2
        XCTAssertTrue(workspace.answerQuiz.revealed.isEmpty); XCTAssertNil(workspace.answerQuiz.selected)
        XCTAssertEqual(workspace.answerQuiz.mode, .study)
        XCTAssertFalse(workspace.activateAnswerMask(id), "An old page's mask cannot reveal or grade on a new page")
    }
    @MainActor func testExistingMasksWithoutTheirIdentityIndexCannotInventReplacementPageIDs() throws {
        let (_, _, workspace) = try fixture(), id = try create(workspace)
        let index = try Data(contentsOf: workspace.answerMaskStore.url)
        workspace.endAnswerQuiz()
        let identities = AudioPageIdentityStore(folder: workspace.audioFolder).url
        try FileManager.default.removeItem(at: identities)
        XCTAssertFalse(workspace.beginAnswerQuiz()); XCTAssertFalse(FileManager.default.fileExists(atPath: identities.path))
        XCTAssertEqual(try Data(contentsOf: workspace.answerMaskStore.url), index)
        XCTAssertEqual(try workspace.answerMaskStore.read().first?.id, id)
    }
    @MainActor func testMasksReturnWithStableSourceIdentityAfterPageDeletionUndo() throws {
        let (root, note, workspace) = try fixture(), id = try create(workspace)
        let before = try Data(contentsOf: workspace.fileURL), masks = try Data(contentsOf: workspace.answerMaskStore.url)
        let original = try XCTUnwrap(workspace.answerMaskStore.read().first)
        workspace.endAnswerQuiz()
        try workspace.deletePage(1, note: note, root: root)
        XCTAssertNil(workspace.answerMaskPageNumber(original))
        try workspace.undoPageDeletion(note: note, root: root)
        XCTAssertEqual(workspace.answerMaskPageNumber(original), 1)
        XCTAssertEqual(try workspace.answerMaskStore.read().first?.id, id)
        XCTAssertEqual(try Data(contentsOf: workspace.answerMaskStore.url), masks)
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), before)
    }
    @MainActor func testNewMaskAfterPageDeletionPreventsDestructiveUndoAndKeepsAllNewData() throws {
        let (root, note, workspace) = try fixture(); _ = try create(workspace); workspace.endAnswerQuiz()
        try workspace.deletePage(1, note: note, root: root)
        let id = try create(workspace), masks = try Data(contentsOf: workspace.answerMaskStore.url)
        let pdf = try Data(contentsOf: workspace.fileURL)
        XCTAssertThrowsError(try workspace.undoPageDeletion(note: note, root: root))
        XCTAssertTrue(try workspace.answerMaskStore.read().contains { $0.id == id })
        XCTAssertEqual(try Data(contentsOf: workspace.answerMaskStore.url), masks)
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), pdf)
    }
}
