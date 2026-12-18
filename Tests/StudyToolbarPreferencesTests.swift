import XCTest
@testable import Hashiya

final class StudyToolbarPreferencesTests: XCTestCase {
    private func fixture(_ action: (UserDefaults, StudyToolbarPreferences) throws -> Void) throws {
        let name = "TayyaToolbar-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try action(defaults, StudyToolbarPreferences(defaults: defaults))
    }
    func testFirstLaunchPreservesFiveOriginalToolsAndBottomPlacementWithoutWriting() throws {
        try fixture { defaults, store in
            XCTAssertEqual(try store.load(), StudyToolbarLayout())
            XCTAssertNil(defaults.object(forKey: StudyToolbarPreferences.key))
        }
    }
    func testOrderHandednessPlacementAndReadingPreferencePersistAcrossNewOwners() throws {
        try fixture { defaults, store in
            let layout = StudyToolbarLayout(tools: [.notes, .pen, .selection, .pages, .text], placement: .top, leftHanded: true, hidesWhileReading: true)
            try store.save(layout)
            XCTAssertEqual(try StudyToolbarPreferences(defaults: defaults).load(), layout)
        }
    }
    func testInvalidToolOrderCannotDeleteOrDuplicateCoreToolsAndKeepsLastGoodBytes() throws {
        try fixture { defaults, store in
            try store.save(StudyToolbarLayout(placement: .top))
            let original = try XCTUnwrap(defaults.data(forKey: StudyToolbarPreferences.key))
            for tools: [StudyCoreTool] in [[.pen], [.pen, .pen, .text, .selection, .pages]] {
                XCTAssertThrowsError(try store.save(StudyToolbarLayout(tools: tools)))
                XCTAssertEqual(defaults.data(forKey: StudyToolbarPreferences.key), original)
            }
        }
    }
    func testCorruptOrUnknownVersionIsNotReplacedByDefaults() throws {
        try fixture { defaults, store in
            for bytes in [Data("damaged settings".utf8), Data("{\"version\":99,\"layout\":{}}".utf8)] {
                defaults.set(bytes, forKey: StudyToolbarPreferences.key)
                XCTAssertThrowsError(try store.load())
                XCTAssertThrowsError(try store.save(StudyToolbarLayout()))
                XCTAssertEqual(defaults.data(forKey: StudyToolbarPreferences.key), bytes)
            }
        }
    }
    func testExistingNonDataPreferenceCannotBeOverwrittenSilently() throws {
        try fixture { defaults, store in
            defaults.set("legacy damaged", forKey: StudyToolbarPreferences.key)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.save(StudyToolbarLayout()))
            XCTAssertEqual(defaults.string(forKey: StudyToolbarPreferences.key), "legacy damaged")
        }
    }
}
