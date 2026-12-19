import PDFKit
import PencilKit
import SwiftUI
import UIKit

struct HighlightSummaryRow: Identifiable {
    var pageID: UUID
    var plan: HighlightSnippetPlan
    var drawingDigest: String
    var mapping: PDFInkMapping?
    var id: String { plan.id }
}
struct HighlightCalibrationInput {
    var page: PDFPage
    var drawing: PKDrawing
    var sourceDigest: String
}

/// Metadata is rebuildable from authoritative drawing files. Cache only small
/// row descriptors and bounded derived images; never retain every PKDrawing.
@MainActor final class HighlightSummaryIndex: ObservableObject {
    enum Failure: Error, Equatable { case unavailablePage, staleSnapshot, uncalibrated }
    @Published private(set) var rows: [HighlightSummaryRow] = []
    @Published private(set) var drawingFailures: [Int: String] = [:]
    @Published private(set) var sourceLinkWarning: String?
    @Published private(set) var catalogWarning: String?
    @Published private(set) var colorNames: [HighlightColorName] = []
    @Published private(set) var loading = false
    private struct Entry { var token: String; var geometry: String; var mappingKey: String; var rows: [HighlightSummaryRow] }
    private weak var workspace: PDFWorkspace?
    private let readDrawing: @MainActor (URL) async throws -> Data
    private var entries: [UUID: Entry] = [:]
    private var calibrations: [String: PDFInkMapping] = [:]
    private let images = NSCache<NSString, UIImage>()
    private var documentID: ObjectIdentifier?
    private var generation = 0

    init(workspace: PDFWorkspace, readDrawing: (@MainActor (URL) async throws -> Data)? = nil) {
        self.workspace = workspace
        self.readDrawing = readDrawing ?? { url in
            try await Task.detached(priority: .utility) { try Data(contentsOf: url, options: .mappedIfSafe) }.value
        }
        images.countLimit = 80; images.totalCostLimit = 24 * 1024 * 1024
    }
    func pageNumber(for pageID: UUID) -> Int? {
        guard let workspace,
              let ids = try? AudioPageIdentityStore(folder: workspace.audioFolder).identities(pageCount: workspace.document.pageCount),
              let index = ids.firstIndex(of: pageID) else { return nil }
        return index + 1
    }
    func rename(_ color: HighlightRGB, to name: String) throws {
        guard let workspace else { throw Failure.unavailablePage }
        let store = HighlightColorNames(folder: workspace.audioFolder)
        try store.rename(color, to: name); colorNames = try store.read(); catalogWarning = nil
    }
    func refresh(force: Bool = false) async {
        guard !Task.isCancelled, let workspace else { return }
        generation += 1; let request = generation, document = workspace.document, count = document.pageCount
        loading = true; drawingFailures = [:]; sourceLinkWarning = nil; catalogWarning = nil
        defer { if generation == request { loading = false } }
        if documentID != ObjectIdentifier(document) {
            rows = []; entries.removeAll(); calibrations.removeAll(); images.removeAllObjects(); documentID = ObjectIdentifier(document)
        }
        do {
            guard let ids = try AudioPageIdentityStore(folder: workspace.audioFolder).identities(pageCount: count, create: true) else { throw Failure.unavailablePage }
            let retained = Set(ids)
            var updated = entries.filter { retained.contains($0.key) }
            var links: [UUID: TextHighlightPageCache] = [:]
            do { links = Dictionary(uniqueKeysWithValues: try TextHighlightCache(folder: workspace.audioFolder).read().map { ($0.pageID, $0) }) }
            catch { sourceLinkWarning = error.localizedDescription }
            do { colorNames = try HighlightColorNames(folder: workspace.audioFolder).read() }
            catch { colorNames = []; catalogWarning = error.localizedDescription }
            captureMountedGeometry(workspace)
            let files = try FileManager.default.contentsOfDirectory(atPath: workspace.storage.path)
            let indices = files.compactMap { name -> Int? in
                let url = URL(fileURLWithPath: name), stem = url.deletingPathExtension().lastPathComponent
                guard url.pathExtension == "drawing", let index = Int(stem), String(index) == stem, index >= 0, index < count else { return nil }
                return index
            }.sorted()
            let storedIDs = Set(indices.map { ids[$0] })
            updated = updated.filter { storedIDs.contains($0.key) }
            // A trusted word on a later page can calibrate earlier legacy
            // pages with identical native geometry. Only those entries need
            // the second pass, not the rest of the book.
            for pass in 0..<2 {
                for ordinal in indices {
                    guard !Task.isCancelled, generation == request, workspace.document === document, document.pageCount == count else { return }
                    let id = ids[ordinal]
                    guard let page = document.page(at: ordinal) else { continue }
                    do {
                        let geometry = try geometryKey(page), token = workspace.thumbnails.imageKey(page: ordinal + 1)
                        let key = try mappingKey(calibrations[geometry])
                        if (!force || pass > 0), let old = updated[id], old.token == token, old.geometry == geometry, old.mappingKey == key { continue }
                        let data = try await readDrawing(workspace.storage.appendingPathComponent("\(ordinal).drawing"))
                        guard !Task.isCancelled, generation == request, workspace.document === document, document.pageCount == count else { return }
                        let entry = try autoreleasepool { () throws -> Entry in
                            if calibrations[geometry] == nil, let cache = links[id], cache.drawingDigest == PDFTextHighlighter.digest(data),
                               cache.sourceDigest == (try PDFTextHighlighter.sourceDigest(page)), let word = cache.links.first {
                                let drawing = try PKDrawing(data: data)
                                if drawing.strokes.indices.contains(word.strokeIndex) {
                                    calibrations[geometry] = HighlightSourceCalibration.fromTrustedWord(sourceBox: word.sourceBox.bounds, stroke: drawing.strokes[word.strokeIndex])
                                }
                            }
                            let mapping = calibrations[geometry], signature = try mappingKey(mapping)
                            let paper = mapping.map { page.bounds(for: .cropBox).applying($0.cgAffine) }
                                ?? CGRect(origin: .zero, size: page.bounds(for: .mediaBox).size)
                            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                            let text = try encoder.encode(workspace.texts.filter { $0.page == ordinal })
                            let source = String(describing: ObjectIdentifier(page)) + ":" + PDFTextHighlighter.digest(text) + ":" + signature
                            let snapshot = try HighlightSummaryBuilder.build(pageID: id, page: page, drawingData: data,
                                canvasBounds: paper, sourceVisualKey: source, cache: links[id])
                            return Entry(token: token, geometry: geometry, mappingKey: signature, rows: snapshot.rows.map {
                                HighlightSummaryRow(pageID: id, plan: $0, drawingDigest: snapshot.drawingDigest, mapping: mapping)
                            })
                        }
                        updated[id] = entry
                    } catch is CancellationError { return }
                    catch { updated.removeValue(forKey: id); drawingFailures[ordinal + 1] = error.localizedDescription }
                    await Task.yield()
                }
                if pass == 0 && !updated.values.contains(where: { $0.mappingKey == "uncalibrated" && calibrations[$0.geometry] != nil }) { break }
            }
            guard !Task.isCancelled, generation == request, workspace.document === document, document.pageCount == count else { return }
            entries = updated
            rows = ids.flatMap { entries[$0]?.rows ?? [] }
        } catch { rows = []; drawingFailures[0] = error.localizedDescription }
    }
    /// Call only with a real PDFView/canvas or a validated native word-mask
    /// calibration. A stale page/source cannot install a guessed transform.
    func installCalibration(_ mapping: PDFInkMapping, pageID: UUID, sourceDigest: String) async throws {
        guard let workspace, let number = pageNumber(for: pageID), let page = workspace.document.page(at: number - 1),
              mapping.inverse != nil, try PDFTextHighlighter.sourceDigest(page) == sourceDigest else { throw Failure.staleSnapshot }
        calibrations[try geometryKey(page)] = mapping
        await refresh()
    }
    func calibrationInput(for row: HighlightSummaryRow) async throws -> HighlightCalibrationInput {
        guard let workspace, let number = pageNumber(for: row.pageID), let page = workspace.document.page(at: number - 1),
              documentID == ObjectIdentifier(workspace.document),
              entries[row.pageID]?.token == workspace.thumbnails.imageKey(page: number),
              let current = rows.first(where: { $0.id == row.id && $0.plan.visualKey == row.plan.visualKey }) else { throw Failure.staleSnapshot }
        let document = workspace.document
        let data = try await readDrawing(workspace.storage.appendingPathComponent("\(number - 1).drawing"))
        try Task.checkCancellation()
        guard workspace.document === document, PDFTextHighlighter.digest(data) == current.drawingDigest,
              entries[row.pageID]?.token == workspace.thumbnails.imageKey(page: number) else { throw Failure.staleSnapshot }
        return try HighlightCalibrationInput(page: page, drawing: PKDrawing(data: data), sourceDigest: PDFTextHighlighter.sourceDigest(page))
    }
    func image(for row: HighlightSummaryRow) async throws -> UIImage {
        guard let workspace, let number = pageNumber(for: row.pageID), let page = workspace.document.page(at: number - 1),
              documentID == ObjectIdentifier(workspace.document),
              entries[row.pageID]?.token == workspace.thumbnails.imageKey(page: number),
              let current = rows.first(where: { $0.id == row.id && $0.plan.visualKey == row.plan.visualKey }) else { throw Failure.staleSnapshot }
        guard let mapping = current.mapping else { throw Failure.uncalibrated }
        if let image = images.object(forKey: row.plan.visualKey as NSString) { return image }
        let document = workspace.document
        let data = try await readDrawing(workspace.storage.appendingPathComponent("\(number - 1).drawing"))
        try Task.checkCancellation()
        guard workspace.document === document, entries[row.pageID]?.token == workspace.thumbnails.imageKey(page: number),
              PDFTextHighlighter.digest(data) == current.drawingDigest,
              rows.contains(where: { $0.id == row.id && $0.plan.visualKey == row.plan.visualKey }) else { throw Failure.staleSnapshot }
        let image = try autoreleasepool {
            try HighlightSnippetRenderer.image(page: page, drawing: PKDrawing(data: data), region: current.plan.region, mapping: mapping)
        }
        images.setObject(image, forKey: row.plan.visualKey as NSString, cost: image.cgImage.map { $0.bytesPerRow * $0.height } ?? 1600 * 1600 * 4)
        return image
    }
    private func captureMountedGeometry(_ workspace: PDFWorkspace) {
        guard let view = workspace.view, view.document === workspace.document else { return }
        func visit(_ node: UIView) {
            if let canvas = node as? LassoCanvas, let page = workspace.document.page(at: canvas.tag),
               let mapping = HighlightSourceCalibration.capture(page: page, in: view, canvas: canvas), let key = try? geometryKey(page) {
                calibrations[key] = mapping
            }
            for child in node.subviews { visit(child) }
        }
        visit(view)
    }
    private func geometryKey(_ page: PDFPage) throws -> String {
        let media = page.bounds(for: .mediaBox), crop = page.bounds(for: .cropBox)
        return PDFTextHighlighter.digest(try JSONEncoder().encode([media.minX, media.minY, media.width, media.height,
            crop.minX, crop.minY, crop.width, crop.height, CGFloat(page.rotation)].map(Double.init)))
    }
    private func mappingKey(_ mapping: PDFInkMapping?) throws -> String {
        guard let value = mapping else { return "uncalibrated" }
        return PDFTextHighlighter.digest(try JSONEncoder().encode([value.a, value.b, value.c, value.d, value.tx, value.ty].map { Double(Float($0)) }))
    }
}
