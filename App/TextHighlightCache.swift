import Foundation

struct TextHighlightSourceRange: Codable, Equatable {
    var location: Int
    var length: Int
    init(_ range: NSRange) { location = range.location; length = range.length }
    var range: NSRange { NSRange(location: location, length: length) }
}
struct TextHighlightSourceBox: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    init(_ rect: CGRect) { x = rect.origin.x; y = rect.origin.y; width = rect.width; height = rect.height }
    var bounds: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
struct TextHighlightLink: Codable, Equatable, Identifiable {
    var id = UUID()
    var groupID: UUID
    var strokeIndex: Int
    var snippet: String
    var sourceRange: TextHighlightSourceRange
    var sourceBox: TextHighlightSourceBox
}
struct TextHighlightPageCache: Codable, Equatable {
    var pageID: UUID
    var drawingDigest: String
    var sourceDigest: String
    var links: [TextHighlightLink]
}

/// A derived index of source links, not another drawing store. Both fingerprints
/// must match before a stored stroke index is trusted. It lives in the existing
/// backed-up/recoverable linked-audio folder without changing legacy filenames.
struct TextHighlightCache {
    struct Index: Codable {
        var version = 1
        var pages: [TextHighlightPageCache]
    }
    enum Failure: Error { case invalidIndex }
    let folder: URL
    var url: URL { folder.appendingPathComponent("text-highlights.json") }
    func read() throws -> [TextHighlightPageCache] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: url))
        guard index.version == 1, Set(index.pages.map(\.pageID)).count == index.pages.count else { throw Failure.invalidIndex }
        for page in index.pages { try validate(page) }
        return index.pages
    }
    func save(_ page: TextHighlightPageCache) throws {
        var pages = try read()
        try validate(page)
        if let index = pages.firstIndex(where: { $0.pageID == page.pageID }) { pages[index] = page }
        else { pages.append(page) }
        let bytes = try JSONEncoder().encode(Index(pages: pages))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }
    private func validate(_ page: TextHighlightPageCache) throws {
        func digest(_ value: String) -> Bool {
            let bytes = Array(value.utf8)
            return bytes.count == 64 && bytes.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        guard digest(page.drawingDigest), digest(page.sourceDigest),
              Set(page.links.map(\.id)).count == page.links.count,
              Set(page.links.map(\.strokeIndex)).count == page.links.count else { throw Failure.invalidIndex }
        for link in page.links {
            let range = link.sourceRange, box = link.sourceBox
            guard link.strokeIndex >= 0, range.location >= 0, range.location != NSNotFound, range.length > 0,
                  range.length <= Int.max - range.location,
                  !link.snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  [box.x, box.y, box.width, box.height, box.x + box.width, box.y + box.height].allSatisfy({ $0.isFinite }),
                  box.width > 0, box.height > 0 else { throw Failure.invalidIndex }
        }
    }
    func current(pageID: UUID, drawingDigest: String, sourceDigest: String) throws -> TextHighlightPageCache? {
        try read().first { $0.pageID == pageID && $0.drawingDigest == drawingDigest && $0.sourceDigest == sourceDigest }
    }
}
