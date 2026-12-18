import Foundation

enum StudyCoreTool: String, Codable, CaseIterable { case pen, text, selection, notes, pages }
enum StudyToolbarPlacement: String, Codable { case top, bottom }
struct StudyToolbarLayout: Codable, Equatable {
    var tools: [StudyCoreTool] = StudyCoreTool.allCases
    var placement: StudyToolbarPlacement = .bottom
    var leftHanded = false
    var hidesWhileReading = false
    var valid: Bool { tools.count == StudyCoreTool.allCases.count && Set(tools) == Set(StudyCoreTool.allCases) }
}
struct StudyToolbarPreferences {
    static let key = "tayya.studyToolbar.v1"
    let defaults: UserDefaults
    private struct Envelope: Codable { var version: Int; var layout: StudyToolbarLayout }
    enum Failure: Error { case unreadable, unsupportedVersion, invalidTools }
    func load() throws -> StudyToolbarLayout {
        guard defaults.object(forKey: Self.key) != nil else { return StudyToolbarLayout() }
        guard let data = defaults.data(forKey: Self.key) else { throw Failure.unreadable }
        let stored = try JSONDecoder().decode(Envelope.self, from: data)
        guard stored.version == 1 else { throw Failure.unsupportedVersion }
        guard stored.layout.valid else { throw Failure.invalidTools }
        return stored.layout
    }
    func save(_ layout: StudyToolbarLayout) throws {
        _ = try load() // Never replace unreadable or future settings with defaults.
        guard layout.valid else { throw Failure.invalidTools }
        let data = try JSONEncoder().encode(Envelope(version: 1, layout: layout))
        defaults.set(data, forKey: Self.key)
    }
}
