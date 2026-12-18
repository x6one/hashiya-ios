import Foundation

struct HighlightRGB: Hashable {
    let key: String
    init?(red: Double, green: Double, blue: Double) {
        guard [red, green, blue].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return nil }
        key = String(format: "%02x%02x%02x", Int((Double(Float(red)) * 255).rounded()), Int((Double(Float(green)) * 255).rounded()), Int((Double(Float(blue)) * 255).rounded()))
    }
}
struct HighlightColorName: Codable, Equatable { var color: String; var name: String }
struct HighlightColorNames {
    let folder: URL
    var url: URL { folder.appendingPathComponent("highlight-colors.json") }
    private struct Index: Codable { var version: Int; var names: [HighlightColorName] }
    enum Failure: Error { case invalidIndex, invalidName }
    private static func validName(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 80 && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
            && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    func read() throws -> [HighlightColorName] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let stored = try JSONDecoder().decode(Index.self, from: Data(contentsOf: url))
        guard stored.version == 1, Set(stored.names.map(\.color)).count == stored.names.count,
              stored.names.allSatisfy({ item in
                  item.color.utf8.count == 6 && item.color.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
                      && Self.validName(item.name)
              }) else { throw Failure.invalidIndex }
        return stored.names
    }
    func rename(_ color: HighlightRGB, to name: String) throws {
        var values = try read()
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validName(value) else { throw Failure.invalidName }
        if let index = values.firstIndex(where: { $0.color == color.key }) { values[index].name = value }
        else { values.append(HighlightColorName(color: color.key, name: value)) }
        let data = try JSONEncoder().encode(Index(version: 1, names: values))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
