import Foundation

enum AnswerMaskGrade: String, Codable, CaseIterable { case known, review, unknown }
struct AnswerMaskRegion: Codable, Equatable {
    var x: Double; var y: Double; var width: Double; var height: Double
    /// Normalized, unrotated PDF crop-box coordinates, not view pixels.
    var isValid: Bool {
        [x, y, width, height, x + width, y + height].allSatisfy(\.isFinite)
            && x >= 0 && y >= 0 && width > 0 && height > 0 && x + width <= 1 && y + height <= 1
    }
}
struct AnswerMaskOutcome: Codable, Equatable, Identifiable {
    var id: UUID; var at: Date; var grade: AnswerMaskGrade
}
struct AnswerMask: Codable, Equatable, Identifiable {
    var id = UUID(); var pageID: UUID; var region: AnswerMaskRegion; var history: [AnswerMaskOutcome] = []
}
struct AnswerMaskStore {
    struct Index: Codable { var version = 1; var masks: [AnswerMask] }
    enum Failure: Error, Equatable { case invalid, missing, hidden, duplicateAttempt }
    let folder: URL
    var writeData: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    var url: URL { folder.appendingPathComponent("study-answer-masks.json") }
    func read() throws -> [AnswerMask] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let bytes = try Data(contentsOf: url)
        // Primary learner data is not a rebuildable cache. Refuse unknown
        // fields as well as future versions rather than erasing them on save.
        try checkSchema(JSONSerialization.jsonObject(with: bytes))
        let index = try JSONDecoder().decode(Index.self, from: bytes)
        guard index.version == 1 else { throw Failure.invalid }
        try validate(index.masks); return index.masks
    }
    func add(pageID: UUID, region: AnswerMaskRegion) throws -> AnswerMask {
        guard region.isValid else { throw Failure.invalid }
        var masks = try read()
        let mask = AnswerMask(pageID: pageID, region: region)
        masks.append(mask); try commit(masks); return mask
    }
    func move(_ id: UUID, to region: AnswerMaskRegion) throws {
        guard region.isValid else { throw Failure.invalid }
        var masks = try read()
        guard let offset = masks.firstIndex(where: { $0.id == id }) else { throw Failure.missing }
        masks[offset].region = region; try commit(masks)
    }
    func duplicate(_ id: UUID, at region: AnswerMaskRegion) throws -> AnswerMask {
        guard region.isValid else { throw Failure.invalid }
        var masks = try read()
        guard let original = masks.first(where: { $0.id == id }) else { throw Failure.missing }
        let copy = AnswerMask(pageID: original.pageID, region: region)
        masks.append(copy); try commit(masks); return copy
    }
    func remove(_ id: UUID) throws {
        var masks = try read()
        guard masks.contains(where: { $0.id == id }) else { throw Failure.missing }
        masks.removeAll { $0.id == id }; try commit(masks)
    }
    func rate(_ id: UUID, attempt: UUID, grade: AnswerMaskGrade, at date: Date) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalid }
        var masks = try read()
        guard !masks.contains(where: { $0.history.contains { $0.id == attempt } }) else { throw Failure.duplicateAttempt }
        guard let offset = masks.firstIndex(where: { $0.id == id }) else { throw Failure.missing }
        masks[offset].history.append(AnswerMaskOutcome(id: attempt, at: date, grade: grade))
        masks[offset].history = Array(masks[offset].history.suffix(64))
        try commit(masks)
    }
    private func commit(_ masks: [AnswerMask]) throws {
        try validate(masks)
        let bytes = try JSONEncoder().encode(Index(masks: masks))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try writeData(bytes, url)
    }
    private func validate(_ masks: [AnswerMask]) throws {
        guard Set(masks.map(\.id)).count == masks.count else { throw Failure.invalid }
        var attempts = Set<UUID>()
        for mask in masks {
            guard mask.region.isValid, mask.history.count <= 64 else { throw Failure.invalid }
            for event in mask.history {
                guard event.at.timeIntervalSinceReferenceDate.isFinite, attempts.insert(event.id).inserted else { throw Failure.invalid }
            }
        }
    }
    private func checkSchema(_ value: Any) throws {
        func object(_ value: Any, keys: Set<String>) throws -> [String: Any] {
            guard let value = value as? [String: Any], Set(value.keys) == keys else { throw Failure.invalid }
            return value
        }
        let root = try object(value, keys: ["version", "masks"])
        guard let masks = root["masks"] as? [[String: Any]] else { throw Failure.invalid }
        for mask in masks {
            let value = try object(mask, keys: ["id", "pageID", "region", "history"])
            _ = try object(value["region"] as Any, keys: ["x", "y", "width", "height"])
            guard let events = value["history"] as? [[String: Any]] else { throw Failure.invalid }
            for event in events { _ = try object(event, keys: ["id", "at", "grade"]) }
        }
    }
}
struct AnswerMaskSession {
    private(set) var revealed: [UUID: UUID] = [:]
    mutating func reveal(_ id: UUID) -> UUID {
        if let existing = revealed[id] { return existing }
        let attempt = UUID(); revealed[id] = attempt; return attempt
    }
    mutating func close() { revealed.removeAll() }
    mutating func rate(_ id: UUID, grade: AnswerMaskGrade, at date: Date, store: AnswerMaskStore) throws {
        guard let attempt = revealed[id] else { throw AnswerMaskStore.Failure.hidden }
        try store.rate(id, attempt: attempt, grade: grade, at: date)
        // A failed save leaves the reveal and attempt available for retry.
        revealed.removeValue(forKey: id)
    }
}
