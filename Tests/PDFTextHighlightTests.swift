import XCTest
import SwiftUI
import PDFKit
import PencilKit
@testable import Hashiya

final class PDFTextHighlightTests: XCTestCase {
    @MainActor private func fixturePDF() -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            ("Definition words" as NSString).draw(at: CGPoint(x: 40, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            ("Question" as NSString).draw(at: CGPoint(x: 350, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
            context.beginPage()
            ("Second source" as NSString).draw(at: CGPoint(x: 40, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 20)])
        }
    }
    @MainActor private func box(_ text: String, on page: PDFPage) throws -> CGRect {
        let source = try XCTUnwrap(page.string) as NSString
        let range = source.range(of: text)
        XCTAssertNotEqual(range.location, NSNotFound)
        return try XCTUnwrap(page.selection(for: range)).bounds(for: page)
    }
    @MainActor private func withFixture(rotation: Int = 0, cropped: Bool = false,
        _ action: (URL, LibraryStore, Notebook, PDFWorkspace, NativePDF.Coordinator, LassoCanvas) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false); library.create("Native following highlight")
        let note = try XCTUnwrap(library.notebooks.first)
        try fixturePDF().write(to: root.appendingPathComponent(note.file))
        let workspace = PDFWorkspace(note: note, root: root)
        let page = try XCTUnwrap(workspace.document.page(at: 0)); page.rotation = rotation
        if cropped { page.setBounds(CGRect(x: 20, y: 20, width: 570, height: 740), for: .cropBox) }
        workspace.tool = .ink
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.windows.first { $0.isKeyWindow }, window = UIWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        let host = UIHostingController(rootView: NativePDF(workspace: workspace))
        window.rootViewController = host; window.makeKeyAndVisible(); host.view.layoutIfNeeded()
        defer { window.isHidden = true; window.rootViewController = nil; previous?.makeKeyAndVisible() }
        let mounted = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let view = workspace.view, let owner = view.pageOverlayViewProvider as? NativePDF.Coordinator else { return false }
            return owner.canvases[0]?.window === window
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [mounted], timeout: 3), .completed)
        let view = try XCTUnwrap(workspace.view), owner = try XCTUnwrap(view.pageOverlayViewProvider as? NativePDF.Coordinator)
        try action(root, library, note, workspace, owner, XCTUnwrap(owner.canvases[0]))
    }
    @MainActor func testNativePDFWordBoxesKeepRealColumnsSeparateAndResolveBackToSourceText() throws {
        let document = try XCTUnwrap(PDFDocument(data: fixturePDF())), page = try XCTUnwrap(document.page(at: 0))
        let first = try box("Definition", on: page), last = try box("Question", on: page)
        let path = [CGPoint(x: first.minX + 1, y: first.midY), CGPoint(x: last.maxX - 1, y: last.midY)]
        let words = PDFTextHighlighter().words(on: page, along: path, radius: 4)
        XCTAssertEqual(Set(words.map(\.text)), ["Definition", "words", "Question"])
        let segments = TextFollowingHighlight.segments(in: words, along: path, radius: 4)
        XCTAssertEqual(segments.count, 3, "Unknown line identity must keep each native word bounded")
        XCTAssertTrue(segments.allSatisfy { $0.bounds.width < 200 })
        for word in words {
            XCTAssertEqual(page.selection(for: word.sourceRange)?.string?.trimmingCharacters(in: .whitespacesAndNewlines), word.text)
        }
    }
    @MainActor func testActualArabicDemonstrationHasNativeArabicWordMatches() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LibraryStore(root: root, seedDemo: false)
        let workspace = PDFWorkspace(note: try library.installDemonstration(), root: root)
        let page = try XCTUnwrap(workspace.document.page(at: 0))
        func arabic(_ text: String) -> Bool {
            text.unicodeScalars.contains { (0x0600...0x06ff).contains($0.value) || (0xfe70...0xfeff).contains($0.value) }
        }
        let line = try XCTUnwrap(page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine().first { arabic($0.string ?? "") })
        let bounds = line.bounds(for: page)
        let path = [CGPoint(x: bounds.minX + 1, y: bounds.midY), CGPoint(x: bounds.maxX - 1, y: bounds.midY)]
        let words = PDFTextHighlighter().words(on: page, along: path, radius: 4)
        XCTAssertFalse(words.isEmpty)
        XCTAssertTrue(words.contains { arabic($0.text) })
        XCTAssertTrue(words.allSatisfy { $0.sourceRange.location != NSNotFound && $0.bounds.width > 0 })
    }
    @MainActor func testMixedNativeTextAndImageOnlyPageKeepConfidenceBoundary() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 420, height: 100)).image { _ in
            ("Scanned Definition" as NSString).draw(at: CGPoint(x: 10, y: 20), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
        }
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { context in
            context.beginPage()
            ("Definition دراسة Notes" as NSString).draw(at: CGPoint(x: 40, y: 100), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
            context.beginPage(); image.draw(in: CGRect(x: 40, y: 100, width: 420, height: 100))
        }
        let document = try XCTUnwrap(PDFDocument(data: data)), native = try XCTUnwrap(document.page(at: 0))
        let bounds = try XCTUnwrap(native.selection(for: native.bounds(for: .cropBox))).bounds(for: native)
        let path = [CGPoint(x: bounds.minX + 1, y: bounds.midY), CGPoint(x: bounds.maxX - 1, y: bounds.midY)]
        let words = PDFTextHighlighter().words(on: native, along: path, radius: 4)
        XCTAssertTrue(words.contains { $0.text == "Definition" })
        XCTAssertTrue(words.contains { $0.text.unicodeScalars.contains { (0x0600...0x06ff).contains($0.value) || (0xfe70...0xfeff).contains($0.value) } })
        let scanned = try XCTUnwrap(document.page(at: 1))
        XCTAssertTrue((scanned.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        XCTAssertTrue(PDFTextHighlighter().words(on: scanned, along: path, radius: 4).isEmpty,
                      "Raster text is not native selectable evidence; preserve the actual freehand path")
    }
    @MainActor func testRealOverlayCoordinatesAlignWordMasksAcrossCropAndFourRotations() throws {
        for rotation in [0, 90, 180, 270] {
            try withFixture(rotation: rotation, cropped: true) { _, _, _, workspace, _, canvas in
                let page = try XCTUnwrap(workspace.document.page(at: 0)), view = try XCTUnwrap(workspace.view)
                let bounds = try box("Definition", on: page)
                let source = CGPoint(x: bounds.midX, y: bounds.midY)
                let drawing = PDFTextHighlighter.drawingPoint(source, on: page, in: view, canvas: canvas)
                let mapping = try XCTUnwrap(HighlightSourceCalibration.capture(page: page, in: view, canvas: canvas))
                let mapped = mapping.point(source), unprojected = try XCTUnwrap(mapping.inverse).point(drawing)
                XCTAssertEqual(mapped.x, drawing.x, accuracy: 0.01); XCTAssertEqual(mapped.y, drawing.y, accuracy: 0.01)
                XCTAssertEqual(unprojected.x, source.x, accuracy: 0.01); XCTAssertEqual(unprojected.y, source.y, accuracy: 0.01)
                let native = canvas.convert(CGPoint(x: drawing.x * canvas.zoomScale, y: drawing.y * canvas.zoomScale), to: view)
                let expected = view.convert(source, from: page)
                XCTAssertEqual(native.x, expected.x, accuracy: 0.01)
                XCTAssertEqual(native.y, expected.y, accuracy: 0.01)
                let back = PDFTextHighlighter.pagePoint(drawing, on: page, in: view, canvas: canvas)
                XCTAssertEqual(back.x, source.x, accuracy: 0.01); XCTAssertEqual(back.y, source.y, accuracy: 0.01)
                let start = PDFTextHighlighter.drawingPoint(CGPoint(x: bounds.minX + 1, y: bounds.midY), on: page, in: view, canvas: canvas)
                let end = PDFTextHighlighter.drawingPoint(CGPoint(x: bounds.maxX - 1, y: bounds.midY), on: page, in: view, canvas: canvas)
                let raw = try XCTUnwrap(InkStrokeEditing.line(from: start, to: end, ink: PKInk(.marker, color: .yellow.withAlphaComponent(0.4)), width: 12, creationDate: Date(timeIntervalSince1970: 20)))
                let proposal = try XCTUnwrap(PDFTextHighlighter().proposal(for: raw, on: page, in: view, canvas: canvas))
                XCTAssertEqual(proposal.strokes.count, 1)
                XCTAssertEqual(proposal.segments.first?.snippet, "Definition")
                let mask = try XCTUnwrap(proposal.strokes.first?.mask)
                XCTAssertTrue(mask.contains(drawing))
                XCTAssertEqual(proposal.strokes.first?.ink.inkType, .marker)
                // The summary reads existing archives, not freshly constructed
                // in-memory masks. Verify the real native codec round trip.
                let fitted = try PKDrawing(data: PKDrawing(strokes: proposal.strokes).dataRepresentation())
                let inferred = try XCTUnwrap(HighlightSourceCalibration.fromTrustedWord(sourceBox: bounds,
                    stroke: try XCTUnwrap(fitted.strokes.first)))
                XCTAssertEqual(inferred.point(source).x, drawing.x, accuracy: 0.01)
                XCTAssertEqual(inferred.point(source).y, drawing.y, accuracy: 0.01)
                let region = fitted.bounds.insetBy(dx: -12, dy: -12)
                let originalBytes = try Data(contentsOf: workspace.fileURL)
                let excerpt = try HighlightSnippetRenderer.image(page: page, drawing: fitted, region: region, mapping: mapping)
                let pixels = try sourceExcerptPixels(excerpt)
                XCTAssertGreaterThan(pixels.text, 20, "A real source excerpt must include readable source glyphs at the calibrated ink location")
                XCTAssertGreaterThan(pixels.marker, 20, "The actual fitted marker must be rendered once beside the same source glyphs")
                XCTAssertEqual(try Data(contentsOf: workspace.fileURL), originalBytes)
                let evidence = XCTAttachment(data: try XCTUnwrap(excerpt.pngData()), uniformTypeIdentifier: "public.png")
                evidence.name = "F07-Actual-Source-Excerpt-Crop-Rotation-\(rotation)"; evidence.lifetime = .keepAlways; add(evidence)
            }
        }
    }
    @MainActor private func sourceExcerptPixels(_ image: UIImage) throws -> (text: Int, marker: Int) {
        let cg = try XCTUnwrap(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: cg.width * cg.height * 4)
        return try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: cg.width, height: cg.height, bitsPerComponent: 8,
                bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
            var text = 0, marker = 0
            for offset in stride(from: 0, to: raw.count, by: 4) {
                let r = Int(raw[offset]), g = Int(raw[offset + 1]), b = Int(raw[offset + 2])
                if r < 100 && g < 100 && b < 100 { text += 1 }
                if r > 180 && g > 180 && b < 220 { marker += 1 }
            }
            return (text, marker)
        }
    }
    @MainActor func testNoTextFallbackKeepsCurvedContactsAndOneUndoOnBothOwners() throws {
        let mode = try XCTUnwrap(InkGeometryMode(rawValue: "textHighlighter"))
        let canvases: [PKCanvasView] = [LassoCanvas(frame: .zero), MarginCanvas(frame: .zero)]
        for canvas in canvases {
            let owner = PrecisionInkController(canvas: canvas)
            owner.configure(mode: mode, selection: false, ruler: false, brush: .marker, color: .green, width: 3, enabled: true)
            let history = try XCTUnwrap(canvas.undoManager); history.groupsByEvent = false; history.removeAllActions()
            owner.beginLine(at: CGPoint(x: 20, y: 100)); owner.updateLine(to: CGPoint(x: 80, y: 140))
            XCTAssertTrue(owner.finishLine(at: CGPoint(x: 160, y: 100)))
            XCTAssertEqual(canvas.drawing.strokes.count, 1)
            let stroke = canvas.drawing.strokes[0]
            XCTAssertEqual(stroke.ink.inkType, .marker)
            XCTAssertTrue(stroke.path.contains { $0.location.y > 130 }, "No-text fallback cannot flatten the user's curved path")
            history.undo(); XCTAssertTrue(canvas.drawing.strokes.isEmpty)
            history.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 1)
            history.removeAllActions()
        }
    }
    @MainActor func testProductionFollowingGestureSavesSourceLinksAndExportsOnceWithOneUndo() throws {
        try withFixture { root, _, note, workspace, owner, canvas in
            let page = try XCTUnwrap(workspace.document.page(at: 0)), view = try XCTUnwrap(workspace.view)
            let originalPDF = try Data(contentsOf: workspace.fileURL), annotationCount = page.annotations.count
            let left = try box("Definition", on: page), right = try box("words", on: page)
            let start = PDFTextHighlighter.drawingPoint(CGPoint(x: left.minX + 1, y: left.midY), on: page, in: view, canvas: canvas)
            let end = PDFTextHighlighter.drawingPoint(CGPoint(x: right.maxX - 1, y: right.midY), on: page, in: view, canvas: canvas)
            workspace.inkGeometry = try XCTUnwrap(InkGeometryMode(rawValue: "textHighlighter")); owner.setDrawing(true)
            let history = try XCTUnwrap(canvas.undoManager); history.groupsByEvent = false; history.removeAllActions()
            let scale = view.scaleFactor, currentPage = workspace.page
            var writingEvents = 0; workspace.onInkSaved = { _, _ in writingEvents += 1 }
            canvas.precisionInk.beginLine(at: CGPoint(x: start.x * canvas.zoomScale, y: start.y * canvas.zoomScale))
            XCTAssertTrue(canvas.precisionInk.finishLine(at: CGPoint(x: end.x * canvas.zoomScale, y: end.y * canvas.zoomScale)))
            XCTAssertEqual(canvas.drawing.strokes.count, 2)
            XCTAssertTrue(canvas.drawing.strokes.allSatisfy { $0.mask != nil && $0.ink.inkType == .marker })
            let file = workspace.storage.appendingPathComponent("0.drawing")
            let saved = try Data(contentsOf: file)
            let identity = try AudioPageIdentityStore(folder: workspace.audioFolder).pageID(number: 1, pageCount: workspace.document.pageCount)
            let cache = TextHighlightCache(folder: workspace.audioFolder)
            let record = try XCTUnwrap(cache.current(pageID: identity, drawingDigest: PDFTextHighlighter.digest(saved), sourceDigest: PDFTextHighlighter.sourceDigest(page)))
            XCTAssertEqual(Set(record.links.map(\.snippet)), ["Definition", "words"])
            XCTAssertEqual(Set(record.links.map(\.groupID)).count, 1)
            XCTAssertEqual(record.links.map(\.strokeIndex), [0, 1])
            XCTAssertEqual(writingEvents, 1)
            // Repeating the identical matched path must not darken the same words.
            canvas.precisionInk.beginLine(at: CGPoint(x: start.x * canvas.zoomScale, y: start.y * canvas.zoomScale))
            XCTAssertFalse(canvas.precisionInk.finishLine(at: CGPoint(x: end.x * canvas.zoomScale, y: end.y * canvas.zoomScale)))
            XCTAssertEqual(canvas.drawing.strokes.count, 2)
            history.undo(); XCTAssertTrue(canvas.drawing.strokes.isEmpty)
            XCTAssertNil(try cache.current(pageID: identity, drawingDigest: PDFTextHighlighter.digest(Data(contentsOf: file)), sourceDigest: PDFTextHighlighter.sourceDigest(page)))
            history.redo(); XCTAssertEqual(canvas.drawing.strokes.count, 2)
            XCTAssertEqual(writingEvents, 1)
            XCTAssertNotNil(try cache.current(pageID: identity, drawingDigest: PDFTextHighlighter.digest(Data(contentsOf: file)), sourceDigest: PDFTextHighlighter.sourceDigest(page)))
            let reopened = PDFWorkspace(note: note, root: root)
            XCTAssertEqual(try reopened.loadDrawing(on: 0).strokes.count, 2)
            workspace.export(); let exported = try XCTUnwrap(workspace.exported)
            defer { try? FileManager.default.removeItem(at: exported) }
            let output = try XCTUnwrap(PDFDocument(url: exported))
            XCTAssertEqual(output.pageCount, workspace.document.pageCount)
            let size = CGSize(width: 612, height: 792)
            let before = try XCTUnwrap(page.thumbnail(of: size, for: .mediaBox).pngData())
            let after = try XCTUnwrap(output.page(at: 0)?.thumbnail(of: size, for: .mediaBox).pngData())
            XCTAssertNotEqual(after, before)
            for (name, data) in [("F05-Actual-Source-Before", before), ("F05-Actual-Native-Highlight-Export", after)] {
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
                attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
            }
            let pdfEvidence = XCTAttachment(data: try Data(contentsOf: exported), uniformTypeIdentifier: "com.adobe.pdf")
            pdfEvidence.name = "F05-Actual-Highlighted-PDF"; pdfEvidence.lifetime = .keepAlways; add(pdfEvidence)
            XCTAssertEqual(try Data(contentsOf: workspace.fileURL), originalPDF)
            XCTAssertEqual(page.annotations.count, annotationCount, "The original PKDrawing renderer must be the only highlight export source")
            XCTAssertEqual(view.scaleFactor, scale); XCTAssertEqual(workspace.page, currentPage)
            history.removeAllActions()
        }
    }
    @MainActor func testCorruptSourceIndexKeepsTheRawGestureAndDoesNotOverwriteUserFiles() throws {
        try withFixture { _, _, _, workspace, owner, canvas in
            let page = try XCTUnwrap(workspace.document.page(at: 0)), view = try XCTUnwrap(workspace.view)
            let bounds = try box("Definition", on: page)
            let start = PDFTextHighlighter.drawingPoint(CGPoint(x: bounds.minX + 1, y: bounds.midY), on: page, in: view, canvas: canvas)
            let end = PDFTextHighlighter.drawingPoint(CGPoint(x: bounds.maxX - 1, y: bounds.midY), on: page, in: view, canvas: canvas)
            let cache = TextHighlightCache(folder: workspace.audioFolder)
            try FileManager.default.createDirectory(at: cache.folder, withIntermediateDirectories: true)
            let original = Data("Damaged existing source index".utf8)
            try original.write(to: cache.url)
            workspace.inkGeometry = try XCTUnwrap(InkGeometryMode(rawValue: "textHighlighter")); owner.setDrawing(true)
            canvas.precisionInk.beginLine(at: CGPoint(x: start.x * canvas.zoomScale, y: start.y * canvas.zoomScale))
            canvas.precisionInk.updateLine(to: CGPoint(x: (start.x + end.x) / 2 * canvas.zoomScale, y: (start.y + 4) * canvas.zoomScale))
            XCTAssertTrue(canvas.precisionInk.finishLine(at: CGPoint(x: end.x * canvas.zoomScale, y: end.y * canvas.zoomScale)))
            XCTAssertEqual(canvas.drawing.strokes.count, 1)
            XCTAssertNil(canvas.drawing.strokes.first?.mask, "Corrupt linkage must fall back to the actual free path")
            XCTAssertGreaterThan(canvas.drawing.strokes[0].path.count, 2)
            XCTAssertEqual(try Data(contentsOf: cache.url), original)
            XCTAssertEqual(try PKDrawing(data: Data(contentsOf: workspace.storage.appendingPathComponent("0.drawing"))).strokes.count, 1)
            XCTAssertNotNil(workspace.error)
        }
    }
    @MainActor func testStableHighlightSourceSurvivesPrecedingPageDeletionUndoAndRealBackup() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let restoredRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root); try? FileManager.default.removeItem(at: restoredRoot) }
        let library = LibraryStore(root: root, seedDemo: false); library.create("Stable highlighted source")
        let note = try XCTUnwrap(library.notebooks.first)
        try fixturePDF().write(to: root.appendingPathComponent(note.file))
        let workspace = PDFWorkspace(note: note, root: root), page = try XCTUnwrap(workspace.document.page(at: 1))
        let identities = AudioPageIdentityStore(folder: workspace.audioFolder)
        let pageID = try identities.pageID(number: 2, pageCount: 2)
        let sourceText = try XCTUnwrap(page.string)
        let nativeRange = NSRange(try XCTUnwrap(sourceText.range(of: "Second")), in: sourceText)
        let bounds = try box("Second", on: page)
        let stroke = try XCTUnwrap(InkStrokeEditing.line(from: CGPoint(x: 40, y: 100), to: CGPoint(x: 110, y: 100), ink: PKInk(.marker, color: .yellow), width: 12, creationDate: Date(timeIntervalSince1970: 10)))
        let data = PKDrawing(strokes: [stroke]).dataRepresentation()
        try data.write(to: workspace.storage.appendingPathComponent("1.drawing"))
        let link = TextHighlightLink(groupID: UUID(), strokeIndex: 0, snippet: "Second", sourceRange: TextHighlightSourceRange(nativeRange), sourceBox: TextHighlightSourceBox(bounds))
        let record = TextHighlightPageCache(pageID: pageID, drawingDigest: PDFTextHighlighter.digest(data), sourceDigest: try PDFTextHighlighter.sourceDigest(page), links: [link])
        let cache = TextHighlightCache(folder: workspace.audioFolder); try cache.save(record)
        let cacheBytes = try Data(contentsOf: cache.url), originalPDF = try Data(contentsOf: workspace.fileURL)
        try workspace.deletePage(1, note: note, root: root)
        XCTAssertEqual(try identities.identities(pageCount: 1), [pageID])
        XCTAssertEqual(workspace.document.page(at: 0)?.selection(for: nativeRange)?.string, "Second")
        XCTAssertEqual(try Data(contentsOf: cache.url), cacheBytes)
        try workspace.undoPageDeletion(note: note, root: root)
        XCTAssertEqual(try Data(contentsOf: workspace.fileURL), originalPDF)
        let archive = try await library.exportBackup()
        defer { try? FileManager.default.removeItem(at: archive) }
        let restored = LibraryStore(root: restoredRoot, seedDemo: false)
        let restoredCount = try await restored.restoreBackup(archive, policy: .keepBoth)
        XCTAssertEqual(restoredCount, 1)
        let newWorkspace = PDFWorkspace(note: try XCTUnwrap(restored.notebooks.first), root: restoredRoot)
        XCTAssertEqual(try Data(contentsOf: TextHighlightCache(folder: newWorkspace.audioFolder).url), cacheBytes)
        XCTAssertEqual(try newWorkspace.loadDrawing(on: 1).strokes.count, 1)
    }
}
