import XCTest
@testable import Hashiya

final class HighlightColorNameTests: XCTestCase {
    private func fixture(_ action: (HighlightColorNames) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try action(HighlightColorNames(folder: folder))
    }
    func testColorIdentityMatchesNativeFloatPrecisionWithoutDependingOnOpacity() throws {
        let original = try XCTUnwrap(HighlightRGB(red: 0.07, green: 0.25, blue: 0.22))
        let decoded = try XCTUnwrap(HighlightRGB(red: Double(Float(0.07)), green: Double(Float(0.25)), blue: Double(Float(0.22))))
        XCTAssertEqual(original, decoded)
        XCTAssertEqual(try XCTUnwrap(HighlightRGB(red: 0.7, green: 0, blue: 0)),
                       try XCTUnwrap(HighlightRGB(red: Double(Float(0.7)), green: 0, blue: 0)),
                       "A Float32 archive must not move a marker across an RGB8 category boundary")
        XCTAssertNil(HighlightRGB(red: .nan, green: 0, blue: 0))
        XCTAssertNil(HighlightRGB(red: 1.1, green: 0, blue: 0))
    }
    func testNamesRoundTripAndEditingOneColorKeepsAllOtherNames() throws {
        try fixture { store in
            let green = try XCTUnwrap(HighlightRGB(red: 0, green: 1, blue: 0))
            let yellow = try XCTUnwrap(HighlightRGB(red: 1, green: 1, blue: 0))
            try store.rename(green, to: "  تعريفات  ")
            try store.rename(yellow, to: "Questions")
            try store.rename(green, to: "معلومات مهمة")
            let fresh = HighlightColorNames(folder: store.folder)
            XCTAssertEqual(try fresh.read().sorted { $0.color < $1.color }, [HighlightColorName(color: "00ff00", name: "معلومات مهمة"), HighlightColorName(color: "ffff00", name: "Questions")])
        }
    }
    func testMissingIndexIsEmptyWithoutCreatingAnyFile() throws {
        try fixture { store in XCTAssertTrue(try store.read().isEmpty); XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path)) }
    }
    func testCorruptFutureAndDuplicateColorIndexesAreNeverOverwritten() throws {
        try fixture { store in
            try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
            let color = try XCTUnwrap(HighlightRGB(red: 1, green: 0, blue: 0))
            let fixtures = ["broken names", "{\"version\":99,\"names\":[]}", "{\"version\":1,\"names\":[{\"color\":\"ff0000\",\"name\":\"A\"},{\"color\":\"ff0000\",\"name\":\"B\"}]}", "{\"version\":1,\"names\":[{\"color\":\"invalid\",\"name\":\"A\"}]}"]
            for text in fixtures {
                let bytes = Data(text.utf8); try bytes.write(to: store.url)
                XCTAssertThrowsError(try store.read()); XCTAssertThrowsError(try store.rename(color, to: "New"))
                XCTAssertEqual(try Data(contentsOf: store.url), bytes)
            }
        }
    }
    func testInvalidNamesKeepPreviouslySavedData() throws {
        try fixture { store in
            let color = try XCTUnwrap(HighlightRGB(red: 1, green: 0, blue: 0))
            try store.rename(color, to: "Review")
            let original = try Data(contentsOf: store.url)
            for name in ["", "   ", String(repeating: "أ", count: 81), "Two\nlines"] {
                XCTAssertThrowsError(try store.rename(color, to: name))
                XCTAssertEqual(try Data(contentsOf: store.url), original)
            }
        }
    }
    func testBlockedDestinationNeverReplacesAnExistingFile() throws {
        try fixture { store in
            let original = Data("existing file".utf8); try original.write(to: store.folder)
            let color = try XCTUnwrap(HighlightRGB(red: 1, green: 0, blue: 0))
            XCTAssertThrowsError(try store.rename(color, to: "Review"))
            XCTAssertEqual(try Data(contentsOf: store.folder), original)
        }
    }
}
