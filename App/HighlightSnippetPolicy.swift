import Foundation

enum HighlightInkKind { case marker, other }
struct HighlightStrokeSample {
    var index: Int
    var kind: HighlightInkKind
    var bounds: CGRect
    var fingerprint: String
    var color: HighlightRGB
}
struct HighlightSnippetPlan {
    var id: String
    var indices: [Int]
    var color: HighlightRGB
    var snippet: String?
    var region: CGRect
    var visualKey: String
}
enum HighlightSnippetPolicy {
    static func rows(pageID: UUID, canvasBounds: CGRect, sourceKey: String, strokes: [HighlightStrokeSample],
                     trustedLinks: [TextHighlightLink],
                     keyForData: (Data) -> String = { String(decoding: $0, as: UTF8.self) }) throws -> [HighlightSnippetPlan] {
        guard !canvasBounds.isNull, canvasBounds.width > 0, canvasBounds.height > 0,
              [canvasBounds.minX, canvasBounds.minY, canvasBounds.width, canvasBounds.height].allSatisfy({ $0.isFinite }),
              Set(strokes.map(\.index)).count == strokes.count,
              strokes.allSatisfy({ $0.index >= 0 && $0.fingerprint.utf8.count == 64 &&
                  $0.fingerprint.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } &&
                  [$0.bounds.minX, $0.bounds.minY, $0.bounds.width, $0.bounds.height].allSatisfy { $0.isFinite } }) else { throw Failure.invalidDrawing }
        let visible = strokes.filter { !$0.bounds.isEmpty }
        let markers = visible.filter { $0.kind == .marker }
        let markerIndices = Set(markers.map(\.index))
        guard Set(trustedLinks.map(\.strokeIndex)).count == trustedLinks.count,
              trustedLinks.allSatisfy({ markerIndices.contains($0.strokeIndex) && !$0.snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  && $0.sourceRange.location >= 0 && $0.sourceRange.length > 0
                  && $0.sourceRange.location <= Int.max - $0.sourceRange.length }) else { throw Failure.invalidSourceLinks }
        let links = Dictionary(uniqueKeysWithValues: trustedLinks.map { ($0.strokeIndex, $0) })
        var groups: [String: [HighlightStrokeSample]] = [:]
        for sample in markers {
            let id = links[sample.index].map { "group-" + $0.groupID.uuidString + "-" + sample.color.key }
                ?? "stroke-\(sample.index)-" + sample.fingerprint
            groups[id, default: []].append(sample)
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try groups.map { id, samples in
            let ordered = samples.sorted { a, b in
                if let first = links[a.index], let second = links[b.index], first.sourceRange.location != second.sourceRange.location {
                    return first.sourceRange.location < second.sourceRange.location
                }
                return a.index < b.index
            }
            guard let first = ordered.first else { throw Failure.invalidDrawing }
            let extent = ordered.reduce(CGRect.null) { $0.union($1.bounds) }
            let clipped = extent.insetBy(dx: -12, dy: -12).intersection(canvasBounds)
            // Off-paper legacy ink remains represented with an honest full-page
            // context, never a fabricated word or an invalid image crop.
            let region = clipped.isNull || clipped.isEmpty ? canvasBounds : clipped
            let words = ordered.compactMap { links[$0.index]?.snippet }
            let identity = VisualIdentity(page: pageID, source: sourceKey, color: first.color.key,
                region: [region.minX, region.minY, region.width, region.height].map { Double(Float($0)) },
                nearbyInk: visible.filter { $0.bounds.intersects(region) }.map(\.fingerprint).sorted())
            let key = keyForData(try encoder.encode(identity))
            return HighlightSnippetPlan(id: pageID.uuidString + "-" + id, indices: ordered.map(\.index), color: first.color,
                snippet: words.isEmpty ? nil : words.joined(separator: " "), region: region, visualKey: key)
        }.sorted { ($0.indices.min() ?? 0) < ($1.indices.min() ?? 0) }
    }
    enum Failure: Error { case invalidDrawing, invalidSourceLinks }
    private struct VisualIdentity: Codable {
        var page: UUID
        var source: String
        var color: String
        var region: [Double]
        var nearbyInk: [String]
    }
}
