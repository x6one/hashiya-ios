import Foundation

struct TextHighlightWord: Equatable {
    let text: String
    let bounds: CGRect
    let sourceRange: NSRange
    let lineIdentifier: Int?

    init(text: String, bounds: CGRect, sourceRange: NSRange, lineIdentifier: Int? = nil) {
        self.text = text; self.bounds = bounds; self.sourceRange = sourceRange
        self.lineIdentifier = lineIdentifier
    }
}

struct TextHighlightSegment: Equatable {
    let snippet: String
    let bounds: CGRect
    let wordRanges: [NSRange]
}

/// Value-only policy; inputs are native PDF word boxes in page coordinates.
/// Empty output means keep the original freehand stroke unchanged.
enum TextFollowingHighlight {
    static func segments(in words: [TextHighlightWord], along path: [CGPoint], radius: CGFloat) -> [TextHighlightSegment] {
        guard path.count >= 2, radius.isFinite, radius >= 0,
              path.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return [] }
        let pairs = Array(zip(path, path.dropFirst()))
        let length = pairs.reduce(CGFloat.zero) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        guard length.isFinite, length >= 4 else { return [] }
        var seen = Set<Int>()
        let hits = words.filter { word in
            let box = word.bounds
            guard !word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  word.sourceRange.location >= 0, word.sourceRange.location != NSNotFound,
                  word.sourceRange.length > 0, word.sourceRange.length <= Int.max - word.sourceRange.location,
                  [box.origin.x, box.origin.y, box.width, box.height].allSatisfy({ $0.isFinite }),
                  box.width > 0, box.height > 0 else { return false }
            let expanded = box.insetBy(dx: -radius, dy: -radius)
            guard [expanded.minX, expanded.minY, expanded.maxX, expanded.maxY].allSatisfy({ $0.isFinite }),
                  pairs.contains(where: { intersects($0.0, $0.1, expanded) }),
                  seen.insert(word.sourceRange.location).inserted else { return false }
            return true
        }.sorted {
            $0.bounds.midY == $1.bounds.midY ? $0.bounds.minX < $1.bounds.minX : $0.bounds.midY < $1.bounds.midY
        }
        var rows: [[TextHighlightWord]] = []
        for word in hits {
            if let row = rows.indices.last(where: { index in
                guard let reference = rows[index].first,
                      let referenceLine = reference.lineIdentifier, let line = word.lineIdentifier,
                      referenceLine == line else { return false }
                let overlap = min(reference.bounds.maxY, word.bounds.maxY) - max(reference.bounds.minY, word.bounds.minY)
                return overlap >= min(reference.bounds.height, word.bounds.height) * 0.6
            }) { rows[row].append(word) }
            else { rows.append([word]) }
        }
        var groups: [[TextHighlightWord]] = []
        for row in rows {
            var group: [TextHighlightWord] = []
            for word in row.sorted(by: { $0.bounds.minX < $1.bounds.minX }) {
                if let previous = group.last,
                   (word.bounds.minX - previous.bounds.maxX > min(previous.bounds.height, word.bounds.height) * 2
                    || !consecutive(previous.sourceRange, word.sourceRange)) {
                    groups.append(group); group = []
                }
                group.append(word)
            }
            if !group.isEmpty { groups.append(group) }
        }
        return groups.map { words in
            let ordered = words.sorted { $0.sourceRange.location < $1.sourceRange.location }
            let box = words.reduce(CGRect.null) { $0.union($1.bounds) }
            return TextHighlightSegment(snippet: ordered.map(\.text).joined(separator: " "), bounds: box,
                                        wordRanges: ordered.map(\.sourceRange))
        }.sorted { ($0.wordRanges.first?.location ?? Int.max) < ($1.wordRanges.first?.location ?? Int.max) }
    }
    private static func consecutive(_ a: NSRange, _ b: NSRange) -> Bool {
        let first = a.location < b.location ? a : b
        let second = a.location < b.location ? b : a
        let end = first.location + first.length
        return second.location <= end || second.location - end <= 1
    }
    private static func intersects(_ start: CGPoint, _ end: CGPoint, _ box: CGRect) -> Bool {
        if box.contains(start) || box.contains(end) { return true }
        let dx = end.x - start.x, dy = end.y - start.y
        guard dx.isFinite, dy.isFinite else { return false }
        var minimum: CGFloat = 0, maximum: CGFloat = 1
        for (p, q) in [(-dx, start.x - box.minX), (dx, box.maxX - start.x),
                       (-dy, start.y - box.minY), (dy, box.maxY - start.y)] {
            if p == 0 { if q < 0 { return false }; continue }
            let fraction = q / p
            if p < 0 { minimum = max(minimum, fraction) }
            else { maximum = min(maximum, fraction) }
            if minimum > maximum { return false }
        }
        return true
    }
}
