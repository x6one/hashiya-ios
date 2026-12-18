import PDFKit
import PencilKit

/// Rebuildable, read-only metadata from the real native drawing. No secondary
/// drawing store, OCR guesses, live canvas mutation or Undo registration.
@MainActor enum HighlightSummaryBuilder {
    struct Snapshot {
        var rows: [HighlightSnippetPlan]
        var drawingDigest: String
        var sourceDigest: String
        var trustedSourceLinks: Bool
    }
    static func build(pageID: UUID, page: PDFPage, drawingData: Data, canvasBounds: CGRect,
                      sourceVisualKey: String, cache: TextHighlightPageCache?) throws -> Snapshot {
        let drawing = try PKDrawing(data: drawingData)
        let drawingDigest = PDFTextHighlighter.digest(drawingData)
        let sourceDigest = try PDFTextHighlighter.sourceDigest(page)
        let samples = try drawing.strokes.enumerated().map { index, stroke in
            HighlightStrokeSample(index: index, kind: stroke.ink.inkType == .marker ? .marker : .other,
                bounds: stroke.renderBounds, fingerprint: try InkVisualFingerprint.value(stroke),
                color: try InkVisualFingerprint.color(stroke.ink.color))
        }
        let sourceKey = sourceVisualKey + ":" + sourceDigest
        if let cache, cache.pageID == pageID, cache.drawingDigest == drawingDigest, cache.sourceDigest == sourceDigest,
           let rows = try? HighlightSnippetPolicy.rows(pageID: pageID, canvasBounds: canvasBounds, sourceKey: sourceKey,
                strokes: samples, trustedLinks: cache.links, keyForData: { PDFTextHighlighter.digest($0) }) {
            return Snapshot(rows: rows, drawingDigest: drawingDigest, sourceDigest: sourceDigest, trustedSourceLinks: true)
        }
        let rows = try HighlightSnippetPolicy.rows(pageID: pageID, canvasBounds: canvasBounds, sourceKey: sourceKey,
            strokes: samples, trustedLinks: [], keyForData: { PDFTextHighlighter.digest($0) })
        return Snapshot(rows: rows, drawingDigest: drawingDigest, sourceDigest: sourceDigest, trustedSourceLinks: false)
    }
}
