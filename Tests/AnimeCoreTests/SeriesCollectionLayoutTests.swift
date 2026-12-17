import XCTest
@testable import AnimeCore

final class SeriesCollectionLayoutTests: XCTestCase {
    func testEachSectionKeepsItsOwnKeys() {
        let layoutKeys = SeriesCollection.allCases.map(\.layoutKey)
        XCTAssertEqual(Set(layoutKeys).count, layoutKeys.count, "Every section remembers its own layout")
        let columnKeys = SeriesCollection.allCases.flatMap { [$0.columnsKey(regular: false), $0.columnsKey(regular: true)] }
        XCTAssertEqual(Set(columnKeys).count, columnKeys.count)
        // My Library's titles-per-row choices stay where they were.
        XCTAssertEqual(SeriesCollection.libraryAll.columnsKey(regular: false), "library.grid.all.columns.compact")
        XCTAssertEqual(SeriesCollection.libraryAnime.columnsKey(regular: true), "library.grid.anime.columns.regular")
        XCTAssertEqual(SeriesCollection.libraryReading.columnsKey(regular: false), "library.grid.reading.columns.compact")
        XCTAssertEqual(SeriesCollection.sources.columnsKey(regular: false), "collections.sources.columns.compact")
    }

    func testLayoutChoicesSyncButTitlesPerRowStayOnTheDevice() {
        XCTAssertTrue(Set(SeriesCollection.syncedKeys).isSubset(of: DeviceSyncPreferences.keys))
        for collection in SeriesCollection.allCases {
            XCTAssertFalse(DeviceSyncPreferences.keys.contains(collection.columnsKey(regular: false)))
        }
    }

    func testMigrationCopiesOldChoicesOnceWithoutReplacingNewOnes() throws {
        let name = "SeriesCollectionLayoutTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("grid", forKey: "library.layout")
        defaults.set("list", forKey: "mangabaka.library.layout")
        defaults.set("list", forKey: "mangabaka.browseLayout")
        defaults.set(4, forKey: "savedSeries.columns.compact")
        defaults.set(7, forKey: "savedSeries.columns.regular")
        defaults.set("grid", forKey: SeriesCollection.feeds.layoutKey)
        SeriesCollection.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.libraryAnime.layoutKey), "grid")
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.libraryAll.layoutKey), "list")
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.libraryReading.layoutKey), "list")
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.mangaDiscovery.layoutKey), "list")
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.feeds.layoutKey), "grid", "An existing choice is kept")
        XCTAssertNil(defaults.string(forKey: SeriesCollection.sources.layoutKey), "New pages start at their default")
        XCTAssertEqual(defaults.integer(forKey: SeriesCollection.saved.columnsKey(regular: false)), 4)
        XCTAssertEqual(defaults.integer(forKey: SeriesCollection.saved.columnsKey(regular: true)), 7)
        // Choosing again later is not undone by another launch.
        defaults.set("list", forKey: SeriesCollection.libraryAnime.layoutKey)
        defaults.set(3, forKey: SeriesCollection.saved.columnsKey(regular: false))
        SeriesCollection.migrate(defaults)
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.libraryAnime.layoutKey), "list")
        XCTAssertEqual(defaults.integer(forKey: SeriesCollection.saved.columnsKey(regular: false)), 3)
    }

    func testChoicesFollowTheWindowWidth() {
        XCTAssertEqual(SeriesGridLayout.choices(width: 350), 2...4, "iPhone portrait")
        XCTAssertEqual(SeriesGridLayout.choices(width: 800), 2...10, "Landscape and iPad offer more")
        XCTAssertEqual(SeriesGridLayout.choices(width: 600), 2...7)
        XCTAssertEqual(SeriesGridLayout.choices(width: 350, accessible: true), 2...2)
        XCTAssertEqual(SeriesGridLayout.choices(width: 200, accessible: true), 1...1)
        XCTAssertEqual(SeriesGridLayout.choices(width: 0), 2...2)
    }

    func testChosenCountsFitTheWindowAndAutomaticUsesTheCoverSize() {
        XCTAssertEqual(SeriesGridLayout.columns(width: 350, preferred: 3), 3)
        XCTAssertEqual(SeriesGridLayout.columns(width: 350, preferred: 8), 4, "Covers never shrink below 64 pt")
        XCTAssertEqual(SeriesGridLayout.columns(width: 1140, preferred: 8), 8)
        XCTAssertEqual(SeriesGridLayout.columns(width: 350, preferred: 0), 2)
        XCTAssertEqual(SeriesGridLayout.columns(width: 350, preferred: 0, minimum: 100), 3)
        XCTAssertEqual(SeriesGridLayout.columns(width: 1140, preferred: 0), 7)
        XCTAssertEqual(SeriesGridLayout.columns(width: 0, preferred: 5), 5, "Before the width is known")
        XCTAssertEqual(SeriesGridLayout.cardWidth(width: 350, columns: 2), 168)
    }

    func testPinchStepsStayWithinTheChoices() {
        XCTAssertEqual(SeriesGridLayout.pinched(from: 3, magnification: 1.3, width: 350), 2)
        XCTAssertEqual(SeriesGridLayout.pinched(from: 3, magnification: 0.7, width: 350), 4)
        XCTAssertNil(SeriesGridLayout.pinched(from: 4, magnification: 0.7, width: 350), "Five don't fit a phone")
        XCTAssertNil(SeriesGridLayout.pinched(from: 2, magnification: 1.4, width: 350))
        XCTAssertNil(SeriesGridLayout.pinched(from: 3, magnification: 1.0, width: 350))
    }

    func testDetailDependsOnlyOnTheCardWidth() {
        XCTAssertEqual(SeriesCardDetail.forWidth(168), .full, "Two per row on a phone")
        XCTAssertEqual(SeriesCardDetail.forWidth(107), .standard, "Three per row")
        XCTAssertEqual(SeriesCardDetail.forWidth(80), .compact, "Four per row")
        XCTAssertEqual(SeriesCardDetail.forWidth(nil), .full)
        XCTAssertEqual(SeriesCardDetail.forWidth(168, accessible: true), .standard)
    }

    func testCardsOfOneWidthAreOneHeight() {
        // The details area comes from line heights only, never from a series' data.
        let full = SeriesCardMetrics.infoHeight(.full, titleLine: 20, detailLine: 16, chipRow: 28)
        let standard = SeriesCardMetrics.infoHeight(.standard, titleLine: 20, detailLine: 16, chipRow: 28)
        let compact = SeriesCardMetrics.infoHeight(.compact, titleLine: 16, detailLine: 16, chipRow: 28)
        XCTAssertEqual(full, 20 + 40 + 40 + 32)
        XCTAssertEqual(standard, 20 + 40 + 20)
        XCTAssertEqual(compact, 14 + 32)
        XCTAssertGreaterThan(SeriesCardMetrics.infoHeight(.full, titleLine: 20, detailLine: 16, chipRow: 28, accessible: true), full)
    }

    func testRowsAreAsTallAsTheirCoverOrTheirText() {
        XCTAssertEqual(SeriesCardMetrics.rowHeight(posterWidth: 128, titleLine: 20, detailLine: 16, chipRow: 28), (128 * 1.45).rounded(.up))
        // A thin cover still leaves room for the title, three lines and the genres.
        XCTAssertEqual(SeriesCardMetrics.rowHeight(posterWidth: 60, titleLine: 20, detailLine: 16, chipRow: 28), 24 + 40 + 60 + 28 + 6)
    }
}
