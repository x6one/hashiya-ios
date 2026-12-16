import Foundation

enum PageFoldCategory: String, Codable, CaseIterable, Identifiable {
    case important, review, question, unclear, explanation
    var id: String { rawValue }
    var title: String {
        switch self {
        case .important: return "مهمة"
        case .review: return "راجعها لاحقًا"
        case .question: return "سؤال متوقع"
        case .unclear: return "لم أفهمها"
        case .explanation: return "تحتاج شرحًا"
        }
    }
    var symbol: String {
        switch self {
        case .important: return "star"
        case .review: return "clock"
        case .question: return "questionmark.circle"
        case .unclear: return "exclamationmark.circle"
        case .explanation: return "lightbulb"
        }
    }
}

struct PageFold: Codable, Identifiable, Equatable {
    var id = UUID()
    var pageID: UUID
    var category: PageFoldCategory?
}

/// Stored beside the existing page identities, inside the original backup and
/// recoverable page-edit boundary. No PDF, drawing or legacy key is replaced.
struct PageFoldStore {
    struct Index: Codable {
        var version = 1
        var folds: [PageFold]
    }
    let folder: URL
    var url: URL { folder.appendingPathComponent("page-folds.json") }

    func read() throws -> [PageFold] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: url))
        guard index.version == 1,
              Set(index.folds.map(\.id)).count == index.folds.count,
              Set(index.folds.map(\.pageID)).count == index.folds.count else { throw PageRemovalError.invalid }
        return index.folds
    }

    func set(pageID: UUID, category: PageFoldCategory?) throws {
        var folds = try read()
        if let index = folds.firstIndex(where: { $0.pageID == pageID }) {
            folds[index].category = category
        } else { folds.append(PageFold(pageID: pageID, category: category)) }
        try write(folds)
    }

    func remove(pageID: UUID) throws { try write(read().filter { $0.pageID != pageID }) }

    func pageNumber(for fold: PageFold, pageCount: Int) throws -> Int? {
        guard let pages = try AudioPageIdentityStore(folder: folder).identities(pageCount: pageCount) else {
            // Folds without their identity index are damaged, not safely routable.
            throw PageRemovalError.invalid
        }
        return pages.firstIndex(of: fold.pageID).map { $0 + 1 }
    }

    private func write(_ folds: [PageFold]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Index(folds: folds)).write(to: url, options: .atomic)
    }
}
