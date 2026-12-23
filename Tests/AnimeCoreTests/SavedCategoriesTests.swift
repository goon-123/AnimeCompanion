import XCTest
@testable import AnimeCore

final class SavedCategoriesTests: XCTestCase {
    func testCreateTrimsAndRejectsDuplicateNames() throws {
        var value = SavedCategories()
        let weekly = try XCTUnwrap(value.create("  Weekly   reads "))
        XCTAssertEqual(weekly.name, "Weekly reads")
        XCTAssertNil(value.create("weekly READS"), "Names differing only in case are the same category")
        XCTAssertNil(value.create("   "))
        XCTAssertEqual(value.create(String(repeating: "a", count: 60))?.name.count, SavedCategories.maximumNameLength)
        XCTAssertEqual(value.categories.count, 2)
    }

    func testRenameKeepsAssignmentsAndRejectsTakenNames() throws {
        var value = SavedCategories()
        let first = try XCTUnwrap(value.create("Reading"))
        _ = value.create("Finished")
        value.set(["a", "b"], in: first.id, included: true)
        XCTAssertFalse(value.rename(first.id, to: "finished"))
        XCTAssertTrue(value.rename(first.id, to: "Reading now"))
        XCTAssertTrue(value.rename(first.id, to: "reading NOW"), "Renaming a category to its own name in another case is allowed")
        XCTAssertEqual(value.categories(for: "a").map(\.name), ["reading NOW"])
    }

    func testMoveMatchesListReordering() {
        let names = ["A", "B", "C", "D", "E"]
        let cases: [(IndexSet, Int, String)] = [
            ([0], 3, "BCADE"), ([4], 0, "EABCD"), ([1, 3], 5, "ACEBD"),
            ([2], 2, "ABCDE"), ([0, 1], 4, "CDABE"), ([3], 1, "ADBCE")
        ]
        for (source, destination, expected) in cases {
            var value = SavedCategories()
            for name in names { value.create(name) }
            value.move(fromOffsets: source, toOffset: destination)
            XCTAssertEqual(value.categories.map(\.name).joined(), expected, "move \(Array(source)) to \(destination)")
        }
    }

    func testDeleteRemovesOnlyThatCategory() throws {
        var value = SavedCategories()
        let one = try XCTUnwrap(value.create("One")), two = try XCTUnwrap(value.create("Two"))
        value.set(["a"], in: one.id, included: true)
        value.set(["a", "b"], in: two.id, included: true)
        value.delete(two.id)
        XCTAssertEqual(value.categories.map(\.name), ["One"])
        XCTAssertEqual(value.categories(for: "a").map(\.id), [one.id])
        XCTAssertTrue(value.categories(for: "b").isEmpty)
        XCTAssertNil(value.assignments["b"], "Series left in no category leave no entry behind")
    }

    func testMembershipForSeveralSeries() throws {
        var value = SavedCategories()
        let category = try XCTUnwrap(value.create("Weekly"))
        XCTAssertEqual(value.membership(of: ["a", "b"], in: category.id), .none)
        value.set(["a"], in: category.id, included: true)
        XCTAssertEqual(value.membership(of: ["a", "b"], in: category.id), .some)
        value.set(["a", "b"], in: category.id, included: true)
        XCTAssertEqual(value.membership(of: ["a", "b"], in: category.id), .all)
        XCTAssertEqual(value.count(in: category.id, among: ["a", "b", "c"]), 2)
        XCTAssertEqual(value.count(in: category.id, among: ["a"]), 1, "Counts only series still saved")
    }

    func testUnknownCategoriesAreIgnoredAndDecodingDropsThem() throws {
        var value = SavedCategories()
        value.set(["a"], in: UUID(), included: true)
        XCTAssertTrue(value.assignments.isEmpty)
        let kept = SavedCategory(name: "Kept")
        let decoded = SavedCategories(categories: [kept], assignments: ["a": [kept.id, UUID()], "b": [UUID()]])
        XCTAssertEqual(decoded.assignments, ["a": [kept.id]])
        let data = try JSONEncoder().encode(decoded)
        XCTAssertEqual(try JSONDecoder().decode(SavedCategories.self, from: data), decoded)
    }

    func testCleanCollapsesWhitespace() {
        XCTAssertEqual(SavedCategories.clean("a\tb\nc"), "a b c")
        XCTAssertNil(SavedCategories.clean(" \n "))
    }

    func testAssignReplacesCategoriesForEverySourceAndCanLeaveNone() throws {
        var value = SavedCategories()
        let weekly = try XCTUnwrap(value.create("Weekly")), done = try XCTUnwrap(value.create("Done"))
        value.set(["a"], in: done.id, included: true)
        value.set(["other"], in: done.id, included: true)
        value.assign(["a", "b"], to: [weekly.id])
        XCTAssertEqual(value.categories(for: "a"), [weekly]); XCTAssertEqual(value.categories(for: "b"), [weekly])
        XCTAssertEqual(value.categories(for: "other"), [done], "Other series keep theirs")
        value.assign(["a", "b"], to: [])
        XCTAssertNil(value.assignments["a"]); XCTAssertNil(value.assignments["b"])
    }

    func testNewSeriesStartWithEarlierCategoriesThenDefaults() throws {
        var value = SavedCategories()
        let weekly = try XCTUnwrap(value.create("Weekly")), done = try XCTUnwrap(value.create("Done"))
        let preference = SavedCategoryPreference(defaults: [weekly.id, UUID()])
        XCTAssertEqual(value.starting(for: ["new"], preference: preference), [weekly.id], "Deleted defaults are ignored")
        value.set(["old"], in: done.id, included: true)
        XCTAssertEqual(value.starting(for: ["new", "old"], preference: preference), [done.id])
        XCTAssertEqual(value.starting(for: ["new"], preference: SavedCategoryPreference()), [])
    }

    func testSavePreferenceSurvivesStorageAndAsksByDefault() {
        XCTAssertTrue(SavedCategoryPreference(saved: nil).asks)
        XCTAssertTrue(SavedCategoryPreference(saved: "not json").asks)
        let quick = SavedCategoryPreference(asks: false, defaults: [UUID()])
        XCTAssertEqual(SavedCategoryPreference(saved: quick.saved), quick)
    }
}
