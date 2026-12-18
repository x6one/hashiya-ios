import XCTest
import SwiftUI
@testable import Hashiya

final class StudyPenGroupTests: XCTestCase {
    @MainActor private func fixture(_ action: (UserDefaults, PenPresetStore) throws -> Void) throws {
        let name = "TayyaPenGroup-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try action(defaults, PenPresetStore(defaults: defaults))
    }
    @MainActor func testLegacyThreePensRemainDefaultAndOriginalBytesAreNotMigrated() throws {
        try fixture { defaults, store in
            XCTAssertTrue(store.save(slot: 0, brush: .pencil, color: .red, width: 7))
            let original = try XCTUnwrap(defaults.data(forKey: PenPresetStore.key))
            let fresh = PenPresetStore(defaults: defaults)
            XCTAssertNil(fresh.selectedGroupID); XCTAssertEqual(fresh.presets[0].width, 7)
            XCTAssertTrue(fresh.groups.isEmpty)
            XCTAssertEqual(defaults.data(forKey: PenPresetStore.key), original)
        }
    }
    @MainActor func testSubjectGroupChangesAreIndependentAndPersistWithTheSelectedGroup() throws {
        try fixture { defaults, store in
            XCTAssertTrue(store.save(slot: 1, brush: .pencil, color: .red, width: 7))
            let original = try XCTUnwrap(defaults.data(forKey: PenPresetStore.key))
            let id = try XCTUnwrap(store.addGroup(name: "فيزياء"))
            XCTAssertEqual(store.selectedGroupID, id); XCTAssertEqual(store.presets[1].width, 7)
            XCTAssertTrue(store.save(slot: 1, brush: .marker, color: .yellow, width: 9))
            let reopened = PenPresetStore(defaults: defaults)
            XCTAssertEqual(reopened.selectedGroupID, id); XCTAssertEqual(reopened.presets[1].brush, .marker)
            XCTAssertEqual(reopened.presets[1].width, 9)
            XCTAssertTrue(reopened.selectGroup(nil)); XCTAssertEqual(reopened.presets[1].width, 7)
            XCTAssertEqual(defaults.data(forKey: PenPresetStore.key), original)
            XCTAssertTrue(reopened.selectGroup(id)); XCTAssertEqual(reopened.presets[1].width, 9)
        }
    }
    @MainActor func testRenameAndDeleteGroupNeverDeleteOriginalPensOrAnotherGroup() throws {
        try fixture { defaults, store in
            let first = try XCTUnwrap(store.addGroup(name: "Physics"))
            let second = try XCTUnwrap(store.addGroup(name: "Arabic"))
            XCTAssertTrue(store.renameGroup(first, name: "  الفيزياء  "))
            XCTAssertEqual(store.groups.first { $0.id == first }?.name, "الفيزياء")
            XCTAssertTrue(store.removeGroup(second)); XCTAssertNil(store.selectedGroupID)
            XCTAssertEqual(store.presets.count, 3)
            XCTAssertEqual(PenPresetStore(defaults: defaults).groups.map(\.id), [first])
            XCTAssertFalse(store.selectGroup(second))
        }
    }
    @MainActor func testInvalidNamesAndUnknownGroupLeaveSettingsUntouched() throws {
        try fixture { defaults, store in
            let id = try XCTUnwrap(store.addGroup(name: "Physics"))
            let bytes = try XCTUnwrap(defaults.data(forKey: PenPresetStore.groupsKey))
            XCTAssertNil(store.addGroup(name: "   "))
            XCTAssertNil(store.addGroup(name: "Physics"))
            XCTAssertFalse(store.renameGroup(id, name: ""))
            XCTAssertFalse(store.removeGroup(UUID()))
            XCTAssertFalse(store.selectGroup(UUID()))
            XCTAssertEqual(defaults.data(forKey: PenPresetStore.groupsKey), bytes)
        }
    }
    @MainActor func testCorruptOrFutureGroupPreferenceNeverOverwritesGroupsOrLegacyPens() throws {
        try fixture { defaults, store in
            XCTAssertTrue(store.save(slot: 2, brush: .pen, color: .blue, width: 4))
            let pens = try XCTUnwrap(defaults.data(forKey: PenPresetStore.key))
            for bytes in [Data("damaged groups".utf8), Data("{\"version\":99,\"groups\":[]}".utf8)] {
                defaults.set(bytes, forKey: PenPresetStore.groupsKey)
                let damaged = PenPresetStore(defaults: defaults)
                XCTAssertNotNil(damaged.error)
                XCTAssertNil(damaged.addGroup(name: "New"))
                XCTAssertFalse(damaged.save(slot: 0, brush: .pen, color: .red, width: 3))
                XCTAssertEqual(defaults.data(forKey: PenPresetStore.groupsKey), bytes)
                XCTAssertEqual(defaults.data(forKey: PenPresetStore.key), pens)
            }
        }
    }
}
