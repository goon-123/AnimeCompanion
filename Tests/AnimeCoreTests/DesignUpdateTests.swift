import XCTest
@testable import AnimeCore

final class DesignUpdateTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "design-update-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testAnEarlierInstallOpensWithTheNewLookOnce() {
        let defaults = defaults()
        defaults.set(ExploreDesign.posterGrid.rawValue, forKey: ExploreDesign.storageKey)
        defaults.set(SeriesLayoutMode.list.rawValue, forKey: SeriesCollection.libraryAnime.layoutKey)
        defaults.set(SeriesLayoutMode.list.rawValue, forKey: SeriesCollection.sources.layoutKey)
        DesignUpdate.apply(defaults)
        XCTAssertEqual(ExploreDesign(preference: defaults.string(forKey: ExploreDesign.storageKey)), .classic)
        for collection in SeriesCollection.allCases where collection.isLibrary {
            XCTAssertEqual(defaults.string(forKey: collection.layoutKey), "grid", collection.rawValue)
        }
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.sources.layoutKey), "list", "Only My Library changes")
    }

    func testWhatIsChosenAfterwardsStays() {
        let defaults = defaults()
        DesignUpdate.apply(defaults)
        defaults.set(ExploreDesign.discover.rawValue, forKey: ExploreDesign.storageKey)
        defaults.set(SeriesLayoutMode.list.rawValue, forKey: SeriesCollection.saved.layoutKey)
        DesignUpdate.apply(defaults)
        XCTAssertEqual(defaults.string(forKey: ExploreDesign.storageKey), "discover")
        XCTAssertEqual(defaults.string(forKey: SeriesCollection.saved.layoutKey), "list")
    }

    func testTheLibraryStartsAsCovers() {
        for collection in SeriesCollection.allCases where collection.isLibrary { XCTAssertEqual(collection.defaultLayout, .grid, collection.rawValue) }
        XCTAssertEqual(SeriesCollection.animeBrowse.defaultLayout, .list)
    }
}
