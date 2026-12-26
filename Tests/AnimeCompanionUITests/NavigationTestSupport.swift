import XCTest
import UIKit

/// Launch arguments that open Saved Series unfiltered. The filter and category a
/// person last used are remembered, so one test's choice would otherwise hide the
/// series the next test saved. Don't use them where a test changes that choice.
enum SavedSeriesView {
    static let everySeries = ["-savedSeries.filter", "All series"]
    static let everyCategory = ["-savedSeries.category", ""]
}

extension XCUIApplication {
    /// Goes back until a tab's first page shows `root`. A slow simulator draws
    /// the tab late, so wait before each step; on the first page itself the
    /// bar's first button is the account button, not a way back.
    @MainActor private func leavePages(until root: XCUIElement) {
        for _ in 0..<8 where !root.waitForExistence(timeout: 2) {
            let back = navigationBars.buttons.firstMatch
            guard back.exists, back.isHittable, back.identifier != "account-switcher" else { break }
            back.tap()
        }
    }
    @MainActor func openMangaExplore() { openExploreMedia(written: true) }
    /// One half of Explore, from the words at the top of its page.
    @MainActor func openExploreMedia(written: Bool) {
        appTab("Explore").tap()
        let choice = buttons[written ? "explore-media-written" : "explore-media-anime"]
        leavePages(until: choice)
        XCTAssertTrue(choice.waitForExistence(timeout: 15), debugDescription)
        if !choice.isSelected { choice.tap() }
    }
    /// My Library's Local section, at its root.
    @MainActor func openSavedSeries() {
        // Series pages hide the tab bar, so leave them first.
        var tab = appTab("My Library")
        for _ in 0..<4 where !(tab.exists && tab.isHittable) { returnToBrowsing(); tab = appTab("My Library") }
        tab.tap()
        openLibrarySection("Local")
    }

    // MARK: Explore's picture

    /// What opens a title on Explore's picture: its name on iPhone, whose two
    /// buttons watch and add, or iPad's own button.
    @MainActor func pictureTitle(_ id: Int) -> XCUIElement {
        guard Self.isPhone else { return buttons["featured-details-\(id)"] }
        return descendants(matching: .any).matching(identifier: "featured-title-\(id)").firstMatch
    }
    /// The title on the picture, whichever it is.
    @MainActor var anyPictureTitle: XCUIElement {
        guard Self.isPhone else { return buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'featured-details-'")).firstMatch }
        return descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'featured-title-'")).firstMatch
    }
    @MainActor func pictureID(_ title: XCUIElement) -> Int { Int(title.identifier.split(separator: "-").last ?? "") ?? 0 }

    // MARK: My Library

    /// iPhone shows My Library as shelves with a page for each list, and its
    /// options as plain rows. iPad has the wall of covers with a bar below.
    @MainActor static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    /// The words over iPhone's shelves, or the button that starts iPad's bar.
    @MainActor var librarySection: XCUIElement { Self.isPhone ? segmentedControls["library-section"] : buttons["library-section"] }
    /// "All", "Anime", "Manga & Novels" or "Local".
    @MainActor func openLibrarySection(_ title: String) {
        let menu = librarySection
        leavePages(until: menu)
        XCTAssertTrue(menu.waitForExistence(timeout: 15), debugDescription)
        if Self.isPhone {
            let choice = menu.buttons[title == "Manga & Novels" ? "Reading" : title]
            if !(choice.exists && choice.isHittable) { revealInContent(choice, upward: false) }
            if !choice.isSelected { choice.tap() }
            assertLibrarySection(title); return
        }
        if menu.value as? String == title { return }
        let ids = ["All": "all", "Anime": "anime", "Manga & Novels": "written", "Local": "saved"]
        menu.tap()
        let choice = buttons["library-section-" + (ids[title] ?? title)].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 10), debugDescription); choice.tap()
        assertLibrarySection(title)
    }
    @MainActor func assertLibrarySection(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        if Self.isPhone {
            let choice = librarySection.buttons[title == "Manga & Novels" ? "Reading" : title]
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in choice.exists && choice.isSelected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 15), .completed, "My Library isn't on \(title)\n" + debugDescription, file: file, line: line)
            return
        }
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value == %@", title), object: buttons["library-section"])
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 15), .completed, "My Library isn't on \(title)\n" + debugDescription, file: file, line: line)
    }
    /// One list, by its identifier such as "library-status-CURRENT": the page
    /// behind its shelf on iPhone, its word in the bar on iPad.
    @MainActor func openLibraryList(_ id: String) {
        let list = buttons[id].firstMatch
        if Self.isPhone {
            leavePages(until: librarySection)
            XCTAssertTrue(librarySection.exists, debugDescription)
            revealInContent(list); list.tap()
            XCTAssertTrue(librarySection.waitForNonExistence(timeout: 10), "\(id) has a page of its own\n" + debugDescription)
            XCTAssertTrue(searchFields.firstMatch.waitForExistence(timeout: 10), debugDescription)
        } else {
            XCTAssertTrue(list.waitForExistence(timeout: 10), debugDescription); list.tap()
            XCTAssertTrue(list.isSelected, debugDescription)
        }
    }
    /// The list the library opens on: iPhone's first shelf, iPad's chosen word.
    @MainActor func assertFirstLibraryList(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let list = buttons[id].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 15), debugDescription, file: file, line: line)
        guard Self.isPhone else { return XCTAssertTrue(list.isSelected, debugDescription, file: file, line: line) }
        let all = buttons.matching(NSPredicate(format: "label BEGINSWITH 'See all, '")).allElementsBoundByIndex
        let first = all.min { $0.frame.minY < $1.frame.minY }
        XCTAssertEqual(first?.identifier, id, debugDescription, file: file, line: line)
    }
    /// Covers or a list, and how many in a row, are for the page of one list on iPhone.
    @MainActor private func openFirstListOnPhone() {
        guard Self.isPhone, librarySection.exists else { return }
        let local = librarySection.buttons["Local"].isSelected
        let first = local ? buttons["saved-category-all"].firstMatch : buttons.matching(NSPredicate(format: "label BEGINSWITH 'See all, '")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15), debugDescription)
        openLibraryList(first.identifier)
    }
    /// Picks from a menu row in iPhone's options.
    @MainActor private func choosePhoneOption(_ name: String, from id: String) {
        let row = revealLibraryControl(id)
        if !says(row, name) { row.tap(); tapMenuItem(name) }
        let chosen = XCTNSPredicateExpectation(predicate: NSPredicate { [self] _, _ in says(row, name) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 30), .completed, "\(id) isn't \(name)\n" + debugDescription)
    }
    /// A menu row reads its choice in its label or its value. One snapshot
    /// answers everything: a slow Mac takes seconds for each question.
    @MainActor private func says(_ row: XCUIElement, _ name: String) -> Bool {
        guard row.exists, let shown = try? row.snapshot() else { return false }
        func holds(_ part: XCUIElementSnapshot) -> Bool { part.label == name || part.children.contains(where: holds) }
        return shown.value as? String == name || shown.label.hasSuffix(", " + name) || holds(shown)
    }
    @MainActor private func assertPhoneOption(_ name: String, in id: String, file: StaticString, line: UInt) {
        let row = revealLibraryControl(id)
        XCTAssertTrue(says(row, name), "\(id) says \(row.label), \(row.value ?? "")", file: file, line: line)
    }
    /// Opens the controls behind the sliders button.
    @MainActor func openLibraryControls() {
        if buttons["library-controls-done"].exists { return }
        let button = buttons["library-controls"]
        XCTAssertTrue(button.waitForExistence(timeout: 15), debugDescription); button.tap()
        XCTAssertTrue(buttons["library-controls-done"].waitForExistence(timeout: 10), debugDescription)
    }
    @MainActor func closeLibraryControls() {
        let done = buttons["library-controls-done"]
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 10), debugDescription)
    }
    /// A button inside the controls, scrolled into view.
    @MainActor @discardableResult func revealLibraryControl(_ id: String) -> XCUIElement {
        openLibraryControls()
        // iPhone's options are a list, whose menu rows aren't always buttons.
        let control = Self.isPhone ? descendants(matching: .any).matching(identifier: id).firstMatch : buttons[id].firstMatch
        let page = Self.isPhone ? collectionViews["library-controls-page"] : scrollViews["library-controls-page"]
        // Its middle has to be inside the page, or a tap lands beside the sheet.
        for _ in 0..<8 where !(control.exists && control.isHittable && control.frame.midY < page.frame.maxY - 12) {
            let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)), end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        XCTAssertTrue(control.waitForExistence(timeout: 5), "Missing \(id)\n" + debugDescription)
        return control
    }
    /// Covers or a list, for the section being shown.
    @MainActor func chooseLibraryLayout(_ name: String) {
        if Self.isPhone {
            openFirstListOnPhone()
            choosePhoneOption(name == "Grid" ? "Covers" : "List", from: "library-layout-switch")
            closeLibraryControls(); return
        }
        let change = revealLibraryControl("library-layout-switch")
        // The button names the other layout.
        if change.label != (name == "Grid" ? "Show as a list" : "Show covers") { change.tap() }
        closeLibraryControls()
    }
    @MainActor func assertLibraryLayout(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
        if Self.isPhone {
            assertPhoneOption(name == "Grid" ? "Covers" : "List", in: "library-layout-switch", file: file, line: line)
            closeLibraryControls(); return
        }
        let change = revealLibraryControl("library-layout-switch")
        XCTAssertEqual(change.label, name == "Grid" ? "Show as a list" : "Show covers", file: file, line: line)
        closeLibraryControls()
    }
    /// What My Library says about an anime's progress: a list row counts it and
    /// names the next episode, a cover says "8 of 26".
    @MainActor func assertLibraryProgress(_ mediaID: Int, watched: Int, of total: Int, layout: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = buttons["library-entry-\(mediaID)"].label
        if layout == "List" {
            XCTAssertTrue(label.contains("Watched \(watched)/\(total)"), label, file: file, line: line)
            XCTAssertTrue(label.contains("Next: Ep \(watched + 1)"), label, file: file, line: line)
        } else { XCTAssertTrue(label.contains("\(watched) of \(total)"), label, file: file, line: line) }
    }
    /// How many covers stand in a row; 0 is Auto.
    @MainActor func chooseLibraryColumns(_ count: Int, scope: String = "library") {
        if Self.isPhone {
            openFirstListOnPhone()
            choosePhoneOption(count == 0 ? "Automatic" : "\(count)", from: scope + "-columns")
            closeLibraryControls(); return
        }
        let option = revealLibraryControl("\(scope)-column-option-\(count)")
        option.tap()
        XCTAssertTrue(option.isSelected, debugDescription)
        closeLibraryControls()
    }
    @MainActor func chooseLibraryOrder(_ name: String) {
        if Self.isPhone { choosePhoneOption(name, from: "library-order"); closeLibraryControls(); return }
        let option = revealLibraryControl("library-order-" + name)
        option.tap()
        XCTAssertTrue(option.isSelected, debugDescription)
        closeLibraryControls()
    }
    /// Turns the order around until it reads `direction`, such as "Z–A".
    @MainActor func chooseLibraryDirection(_ direction: String) {
        let button = revealLibraryControl("library-order-direction")
        if button.value as? String != direction { button.tap() }
        XCTAssertEqual(button.value as? String, direction)
        closeLibraryControls()
    }
    @MainActor func assertLibraryColumns(_ count: Int, scope: String = "library", file: StaticString = #filePath, line: UInt = #line) {
        if Self.isPhone {
            assertPhoneOption(count == 0 ? "Automatic" : "\(count)", in: scope + "-columns", file: file, line: line)
            closeLibraryControls(); return
        }
        XCTAssertTrue(revealLibraryControl("\(scope)-column-option-\(count)").isSelected, debugDescription, file: file, line: line)
        closeLibraryControls()
    }
    @MainActor func assertLibraryOrder(_ name: String, direction: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        if Self.isPhone { assertPhoneOption(name, in: "library-order", file: file, line: line) }
        else {
            let option = revealLibraryControl("library-order-" + name)
            XCTAssertTrue(option.isSelected, debugDescription, file: file, line: line)
        }
        if let direction { XCTAssertEqual(buttons["library-order-direction"].value as? String, direction, file: file, line: line) }
        closeLibraryControls()
    }
    /// The search in My Library's bar, or the field over iPhone's shelves.
    @MainActor @discardableResult func openLibrarySearch(_ field: String = "library-search") -> XCUIElement {
        // A list's own page searches from its title bar.
        if Self.isPhone, !librarySection.exists, searchFields.firstMatch.waitForExistence(timeout: 5) { return searchFields.firstMatch }
        let search = textFields[field]
        if Self.isPhone, !(search.exists && search.isHittable) { revealInContent(search, upward: false) }
        if !search.exists {
            let open = buttons["library-search-open"]
            XCTAssertTrue(open.waitForExistence(timeout: 10), debugDescription); open.tap()
        }
        XCTAssertTrue(search.waitForExistence(timeout: 10), debugDescription)
        return search
    }

    // MARK: Layouts

    /// The shared layout control: Grid or List, a segmented picker.
    @MainActor func chooseLayout(_ name: String, in identifier: String = "discovery-layout") {
        if Self.isPhone, identifier == "discovery-layout" {
            let button = discoveryLayout
            XCTAssertTrue(button.waitForExistence(timeout: 10), "\(identifier) is missing")
            if button.value as? String != name { button.tap() }
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", name), object: button)
            XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: 10), .completed)
            return
        }
        let control = segmentedControls[identifier]
        XCTAssertTrue(control.waitForExistence(timeout: 10), "\(identifier) is missing")
        let option = control.buttons[name]
        if !option.isSelected { option.tap() }
        XCTAssertTrue(option.isSelected)
    }
    /// An anime list's own switch: one button on iPhone, two segments on iPad.
    @MainActor var discoveryLayout: XCUIElement { Self.isPhone ? buttons["discovery-layout"] : segmentedControls["discovery-layout"] }
    /// Picks filters of an anime list on iPhone's Filters page, by the end of
    /// their identifiers, such as "genre-Action" or "status-RELEASING".
    @MainActor func pickAnimeFilters(_ names: [String]) {
        let open = buttons["anime-filters"]
        XCTAssertTrue(open.waitForExistence(timeout: 10)); open.tap()
        let page = scrollViews["anime-filters-page"], show = buttons["anime-filters-show"]
        XCTAssertTrue(page.waitForExistence(timeout: 10)); XCTAssertTrue(show.waitForExistence(timeout: 10))
        for name in names {
            let chip = buttons["anime-filter-" + name]
            XCTAssertTrue(chip.waitForExistence(timeout: 10), "\(name) is missing")
            for _ in 0..<12 where !chip.isHittable || chip.frame.maxY > show.frame.minY {
                let above = chip.frame.midY < page.frame.midY
                page.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: above ? 0.35 : 0.65))
                    .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: above ? 0.65 : 0.35)),
                           withVelocity: .slow, thenHoldForDuration: 0.05)
            }
            chip.tap()
            let picked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: chip)
            XCTAssertEqual(XCTWaiter.wait(for: [picked], timeout: 10), .completed, "\(name) wasn't picked")
        }
        show.tap()
        XCTAssertTrue(show.waitForNonExistence(timeout: 10))
    }
    /// The anime list on screen shows this genre and nothing else is picked.
    @MainActor func assertAnimeGenre(_ name: String) {
        guard Self.isPhone else {
            // While the page slides in, the one under it is still there.
            let button = buttons.matching(NSPredicate(format: "identifier == 'discovery-genre' AND label == %@", name)).firstMatch
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: button)
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 10), .completed, "The opened page must apply the tapped genre, not retain old filters")
            return
        }
        let open = buttons["anime-filters"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        XCTAssertEqual(open.value as? String, "None"); open.tap()
        let chip = buttons["anime-filter-genre-" + name], show = buttons["anime-filters-show"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10)); XCTAssertTrue(chip.isSelected, "The opened page must apply the tapped genre, not retain old filters")
        show.tap(); XCTAssertTrue(show.waitForNonExistence(timeout: 10))
    }
    @MainActor func showsLayout(_ name: String, in identifier: String = "discovery-layout") -> Bool {
        if Self.isPhone, identifier == "discovery-layout" { return discoveryLayout.value as? String == name }
        return segmentedControls[identifier].buttons[name].isSelected
    }
    /// The titles-per-row button beside it, shown only for the grid.
    @MainActor func chooseColumns(_ count: Int, in identifier: String = "discovery-columns") {
        if Self.isPhone, identifier == "discovery-columns" {
            // iPhone keeps it in "…".
            let options = buttons["discovery-options"]
            XCTAssertTrue(options.waitForExistence(timeout: 10)); options.tap()
            tapMenuItem("Covers across"); tapMenuItem("\(count) across")
            _ = buttons["\(count) across"].waitForNonExistence(timeout: 10)
            return
        }
        let menu = buttons[identifier]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "\(identifier) is missing")
        menu.tap()
        let scope = identifier.hasSuffix("-columns") ? String(identifier.dropLast("-columns".count)) : identifier
        let option = buttons["\(scope)-column-option-\(count)"]
        XCTAssertTrue(option.waitForExistence(timeout: 10)); option.tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: option)
        _ = XCTWaiter.wait(for: [closed], timeout: 10)
        XCTAssertTrue(menu.label.contains("\(count) per row"), menu.label)
    }
    @MainActor func openMangaCollection(_ collection: String) {
        // Saved series moved from Explore to My Library.
        if collection == "saved" { openSavedSeries(); return }
        openMangaExplore()
        let tile = buttons["explore-reading-" + collection]
        revealInContent(tile)
        XCTAssertTrue(tile.waitForExistence(timeout: 15)); tile.tap()
        // iPhone's Sources page has no tabs. iPad's opens on the tab used last, also by an earlier test.
        if Self.isPhone { return }
        let sources = segmentedControls["manga-sources-tab"].buttons["Sources"]
        if collection == "sources", sources.waitForExistence(timeout: 10), !sources.isSelected { sources.tap() }
    }
    @MainActor func openReadingHistory() {
        openMangaCollection("saved")
        revealLibraryControl("saved-series-history").tap()
        XCTAssertTrue(navigationBars["Reading history"].waitForExistence(timeout: 10), debugDescription)
    }
    @MainActor func openAnimeActions() {
        let options = buttons["detail-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 45)); options.tap()
        XCTAssertTrue(buttons["watch-in-vidhub"].waitForExistence(timeout: 10))
    }
    @MainActor func dismissAnimeActions() {
        coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.40)).tap()
    }
    @MainActor func openLibraryActions(_ mediaID: Int) {
        let entry = buttons["library-entry-\(mediaID)"]
        XCTAssertTrue(entry.waitForExistence(timeout: 45)); revealInContent(entry)
        entry.press(forDuration: 1.1)
        // While a slow Mac is still loading the covers, a press can be missed, or
        // count as a tap and open the series. The covers have settled by now.
        if !buttons["library-watch-\(mediaID)"].waitForExistence(timeout: 10) {
            if buttons["detail-options"].exists { returnToBrowsing(); XCTAssertTrue(entry.waitForExistence(timeout: 15), debugDescription) }
            if entry.isHittable { entry.press(forDuration: 1.5) }
        }
        XCTAssertTrue(buttons["library-watch-\(mediaID)"].waitForExistence(timeout: 10), debugDescription)
    }
    @MainActor func watchLibraryEntry(_ mediaID: Int) {
        openLibraryActions(mediaID)
        buttons["library-watch-\(mediaID)"].tap()
    }
    @MainActor func chooseAiringLayout(_ title: String) {
        let options = buttons["schedule-airing-layout"]
        XCTAssertTrue(options.waitForExistence(timeout: 15)); revealInContent(options, upward: false)
        options.tap(); buttons[title].firstMatch.tap()
    }
    /// Explore is on screen: its options button ("…") is in every Explore
    /// design's header.
    @MainActor private func openExploreTab() {
        if buttons["explore-customize"].waitForExistence(timeout: 5) { return }
        // While the app starts, only its launch screen may be there.
        if UIDevice.current.userInterfaceIdiom == .phone { _ = tabBars.buttons["Explore"].waitForExistence(timeout: 20) }
        else {
            // iPad: the sidebar's row, or the tab bar beside a split view.
            _ = descendants(matching: .any).matching(NSPredicate(format: "identifier == 'sidebar-tab-explore' OR (elementType == %d AND label == 'Explore')",
                XCUIElement.ElementType.button.rawValue)).firstMatch.waitForExistence(timeout: 20)
        }
        appTab("Explore").tap()
    }
    @MainActor func waitForExplore(timeout: TimeInterval = 15) -> Bool {
        // A launch without preview flags opens on the last tab used, or Home.
        openExploreTab()
        return buttons["explore-customize"].waitForExistence(timeout: timeout)
    }
    /// Opens the floating catalog search or the Manga toolbar search.
    @MainActor func openExploreSearch() {
        let unified = buttons["unified-explore-search"]
        if unified.exists && unified.isHittable { unified.tap(); return }
        let search = buttons["explore-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10)); search.tap()
    }
    /// The search through every catalog, from Explore. On iPhone the anime
    /// page's own button searches anime only, and "…" has this one.
    @MainActor func openStorySearch() {
        guard Self.isPhone, buttons["explore-media-anime"].exists, buttons["explore-media-anime"].isSelected else {
            openExploreSearch()
            // Each part of Explore opens its own search; this one is for all of them.
            let every = buttons["search-scope-catalogs"]
            XCTAssertTrue(every.waitForExistence(timeout: 10))
            if !every.isSelected { every.tap() }
            return
        }
        buttons["explore-customize"].tap(); tapMenuItem("Search everything")
    }
    /// Anime's full catalog search: iPhone's own button, or the story search's "Browse anime" link
    /// (Dec 10 on). Its results are "discovery-entry-<id>" under the shared
    /// "discovery-layout" control.
    @MainActor func openAnimeCatalogSearch() {
        openExploreSearch()
        let field = textFields["discovery-search"]
        if field.waitForExistence(timeout: Self.isPhone ? 12 : 3) { return }
        let browse = buttons["Browse anime"].firstMatch
        if !browse.waitForExistence(timeout: 10) {
            // Recorded by name so a run shows whether the first tap was lost.
            XCTContext.runActivity(named: "Explore search needed a second tap") { _ in
                let unified = buttons["unified-explore-search"]
                if unified.exists && unified.isHittable { unified.tap() }
            }
        }
        if !browse.waitForExistence(timeout: 10) {
            // Name where the search went, if it opened in another tab's pages.
            let tree = debugDescription
            var found = [String]()
            for tab in ["Home", "My Library"] {
                let button = appTab(tab)
                guard button.exists, button.isHittable else { continue }
                button.tap()
                if buttons["Browse anime"].waitForExistence(timeout: 4) { found.append(tab) }
            }
            XCTFail("Browse anime is missing" + (found.isEmpty ? "" : "; the search opened in " + found.joined(separator: ", ")) + "\n" + tree)
            return
        }
        // The story search opens with its keyboard up; dragging its page puts it away.
        for _ in 0..<6 where keyboards.firstMatch.exists || !browse.isHittable {
            let up = keyboards.firstMatch.exists
            let start = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.3 : 0.75))
            let end = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.5 : 0.4))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        browse.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 15), "Anime search did not open\n" + debugDescription)
    }
    /// Explore's header keeps an options menu ("…"); advanced options live
    /// there. Browse pages retain their normal toolbar actions.
    @MainActor func openExploreControl(_ id: String) {
        if buttons[id].exists && buttons[id].isHittable { buttons[id].tap(); return }
        // A launch without preview flags opens on the last tab used.
        openExploreTab()
        let options = buttons["explore-customize"]
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        // The first screen can still be fading in on a slow Mac.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in options.exists && options.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed, "Explore's options can't be tapped\n" + debugDescription)
        // Display, dub and season options belong to the anime catalog.
        let animeOnly = ["explore-display-options", "explore-dub-filter-toolbar", "explore-season"]
        let media = buttons["explore-media-anime"]
        if animeOnly.contains(id), media.exists, !media.isSelected {
            media.tap()
            let anime = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: media)
            XCTAssertEqual(XCTWaiter.wait(for: [anime], timeout: 10), .completed)
            if buttons[id].exists && buttons[id].isHittable { buttons[id].tap(); return }
        }
        options.tap()
        let labels = ["explore-display-options": "Display options", "explore-dub-filter-toolbar": "Dub filters", "explore-settings": "Settings", "explore-season": "Browse seasons",
                      "explore-designs": "Explore design"]
        tapMenuItem(labels[id] ?? id)
    }
    /// A button on iPad's Manga & Novels page; in the "…" menu on iPhone.
    @MainActor func openReadingTool(_ id: String, menu: String) {
        if Self.isPhone {
            let options = buttons["explore-customize"]
            XCTAssertTrue(options.waitForExistence(timeout: 15), debugDescription)
            options.tap(); tapMenuItem(menu); return
        }
        let tool = buttons[id]
        XCTAssertTrue(tool.waitForExistence(timeout: 15), debugDescription)
        revealInContent(tool); tool.tap()
    }
    /// The series page's Info tab, called More Info outside the Classic design.
    @MainActor func openAnimeInfo() {
        let info = descendants(matching: .any).matching(identifier: "anime-detail-tabs").firstMatch.buttons.matching(NSPredicate(format: "label IN %@", ["More Info", "Info"])).firstMatch
        XCTAssertTrue(info.waitForExistence(timeout: 15), debugDescription)
        if !info.isSelected { revealInContent(info); info.tap() }
    }
    /// An item of the open menu. The page behind it can hold a button with the
    /// same name, which the menu covers.
    @MainActor func tapMenuItem(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let items = buttons.matching(NSPredicate(format: "label == %@", label))
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 10), debugDescription, file: file, line: line)
        for _ in 0..<5 {
            if let item = items.allElementsBoundByIndex.first(where: { $0.isHittable }) { item.tap(); return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTFail("No menu item \(label)\n" + debugDescription, file: file, line: line)
    }
    /// Settings from My Library's controls.
    @MainActor func openLibrarySettings() {
        revealLibraryControl("library-settings").tap()
        XCTAssertTrue(navigationBars["Settings"].waitForExistence(timeout: 10), debugDescription)
    }
    /// Back through any pages and an open search, then Done, which only the
    /// first Settings page has.
    @MainActor func closeSettings() {
        for _ in 0..<5 {
            let settings = navigationBars["Settings"], done = settings.buttons["Done"]
            if done.exists && done.isHittable { done.tap(); return }
            let cancel = buttons["Cancel"].firstMatch
            if settings.exists && cancel.exists && cancel.isHittable { cancel.tap() }
            else { navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Settings", "Back", "Sources & playback", "Appearance & layout", "Library & tracking",
                "Discovery & Home", "Storage & performance", "Accounts & about"])).firstMatch.tap() }
            _ = done.waitForExistence(timeout: 2)
        }
        XCTFail("Could not close Settings\n" + debugDescription)
    }
    @MainActor func revealSettingsDestination(_ id: String) {
        let parents = [
            "settings-sources": ["playback-settings", "seanime-settings", "settings-torbox", "settings-player", "settings-safari-vidhub", "settings-manga-extensions"],
            "settings-personalization": ["settings-bottom-tabs", "settings-ipad-layout", "settings-grid-density", "settings-series-appearance", "settings-page-designs"],
            "settings-library": ["settings-library-defaults", "settings-tracking", "settings-manga-tracking"],
            "settings-discovery": ["settings-home-sections", "settings-explore-design", "settings-browsing", "settings-community"],
            "settings-storage": ["settings-downloads", "settings-device-sync", "settings-library-import"],
            "settings-accounts": ["settings-account", "settings-account-switcher", "settings-mangabaka-account", "settings-reset-app", "settings-setup-guide", "settings-about"]
        ]
        let parent = parents.first { $0.value.contains(id) }?.key
        if buttons[id].exists { return }
        for title in ["Sources & playback", "Appearance & layout", "Library & tracking", "Discovery & Home", "Storage & performance", "Accounts & about"] where navigationBars[title].exists {
            let back = navigationBars[title].buttons["Settings"]
            if back.exists { back.tap() }
        }
        if let parent {
            let row = buttons[parent]; revealInContent(row)
            XCTAssertTrue(row.waitForExistence(timeout: 10)); row.tap()
        }
    }
    /// iPad's adaptive tabs may be represented as a top bar or sidebar rather
    /// than the phone's bottom tab bar. Keep feature assertions in both modes.
    @MainActor func appTab(_ title: String) -> XCUIElement {
        // Legacy feature journeys now enter through Home's permanent links.
        // Calendar and Airing Now have separate Home destinations.
        if title == "Schedule" || title == "Airing Now" || title == "News" {
            let home = appTab("Home")
            if home.waitForExistence(timeout: 10) { home.tap() }
            // Quick access names each shortcut; an older layout's tile is found by its label.
            let id = title == "Schedule" ? "home-open-schedule" : (title == "Airing Now" ? "home-open-catchUp" : "home-open-news")
            let label = title == "Schedule" ? "Calendar," : title + ","
            let action = buttons.matching(NSPredicate(format: "identifier == %@ OR (identifier BEGINSWITH 'home-widget-' AND label BEGINSWITH %@)", id, label)).firstMatch
            for _ in 0..<8 {
                if action.exists && action.isHittable { return action }
                let back = navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Home", "Back", "Anime News", "Headlines", "Schedule", "Weekly schedule", "Airing now"])).firstMatch
                if back.exists && back.isHittable { back.tap() }
                else if scrollViews["home-dashboard"].exists { scrollViews["home-dashboard"].swipeDown() }
                else { break }
            }
            return action
        }
        let ids = ["Home": "home", "Explore": "explore", "My Library": "library", "Manga": "manga", "Schedule": "schedule", "News": "news"]
        if let id = ids[title] {
            let sidebar = descendants(matching: .any).matching(identifier: "sidebar-tab-" + id).firstMatch
            // A sheet that is still closing hides the iPad sidebar for a moment.
            if UIDevice.current.userInterfaceIdiom == .pad { _ = sidebar.waitForExistence(timeout: 3) }
            if sidebar.exists && sidebar.isHittable { return sidebar }
        }
        // The sidebar's row, before a page's own back button with the same name.
        let row = descendants(matching: .any).matching(identifier: "companion-sidebar").firstMatch.staticTexts[title].firstMatch
        if row.exists && row.isHittable { return row }
        let tab = tabBars.buttons[title].firstMatch
        if tab.exists && tab.isHittable { return tab }
        let button = buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if button.exists { return button }
        // While the app starts nothing is there yet: hand back the tab itself, or
        // the row in iPad's sidebar, for the test to wait for.
        if UIDevice.current.userInterfaceIdiom == .phone { return tab }
        guard let id = ids[title] else { return staticTexts[title].firstMatch }
        return descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR (elementType == %d AND label == %@)",
            "sidebar-tab-" + id, XCUIElement.ElementType.button.rawValue, title)).firstMatch
    }

    @MainActor var browseSurface: XCUIElement {
        for id in ["home-dashboard", "library-controls-page", "combined-library", "mangabaka-library", "manga-library", "unified-search", "unified-explore-discover", "unified-explore-posterGrid", "discovery-scroll", "library-scroll", "explore-scroll", "manga-explore-scroll", "downloads-page", "schedule-airing-scroll", "news-list"] {
            let scroll = scrollViews[id]
            if scroll.exists { return scroll }
        }
        for id in ["library-controls-page", "manga-sources", "manga-manage", "manga-add"] {
            let list = collectionViews[id]
            if list.exists { return list }
        }
        return self
    }

    @MainActor var contentSurface: XCUIElement {
        if navigationBars["Customize News"].exists { return self }
        let news = scrollViews["news-list"]
        if news.exists && news.isHittable { return news }
        let picker = scrollViews["stream-picker-scroll"].firstMatch
        if picker.exists && picker.isHittable { return picker }
        if descendants(matching: .any).matching(identifier: "torbox-webdav-list").firstMatch.exists { return self }
        // Edit Home and a widget's settings are a sheet over Home.
        let editing = descendants(matching: .any).matching(identifier: "home-edit-sheet").firstMatch
        if editing.exists && editing.isHittable { return editing }
        if buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home-style-'")).firstMatch.exists { return self }
        // A sheet sits over the browse/detail panes; drag its form, not the
        // retained view underneath. The screen center is inside these sheets.
        // One query for all of them: asking for each in turn took over half a minute.
        let sheets = ["Sources & playback", "Appearance & layout", "Library & tracking", "Discovery & Home", "Storage & performance", "Accounts & about", "Content preferences", "Reader", "Grid density", "Customize Home", "Saved views", "Accounts", "MangaBaka account", "Customize News", "Display options", "Dub filters", "Settings", "Watch in VidHub", "Find streams", "Source options", "Playback help", "Release information", "Edit AniList tracking", "Stremio add-ons", "Browse add-ons", "Review add-on", "Installed catalogs", "Exact video ID", "Add-on sources", "Subtitles", "Seanime extensions", "Torrent extensions", "TorBox", "AniList account", "Browsing & content", "Watch tracking", "Video player", "About & data sources", "Compatibility & privacy", "Review Seanime extension", "Seanime sources", "TorBox playback", "Configure provider"]
        if navigationBars.matching(NSPredicate(format: "identifier IN %@", sheets)).firstMatch.exists {
            return self
        }
        if navigationBars["iPhone & iPad view"].exists { return self }
        let detail = scrollViews["anime-detail-scroll"]
        return detail.exists ? detail : browseSurface
    }

    /// The match furthest right: the detail column's, when both iPad columns have one.
    @MainActor func trailingmost(_ query: XCUIElementQuery) -> XCUIElement {
        let found = query.allElementsBoundByIndex
        return found.max { $0.frame.minX < $1.frame.minX } ?? query.firstMatch
    }

    @MainActor func returnToBrowsing() {
        let back = buttons["back-to-browsing"]
        if back.exists { back.tap(); return }
        // The iPad sidebar's bar comes first; its button shows or hides the sidebar.
        let system = navigationBars.buttons["BackButton"]
        if system.exists && system.isHittable { system.tap(); return }
        navigationBars.buttons.matching(NSPredicate(format: "identifier != 'ToggleSidebar'")).firstMatch.tap()
    }

    @MainActor func enterPlaybackEpisode(_ number: Int) {
        let field = textFields["playback-episode-number"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let expected = String(number)
        for _ in 0..<2 {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            // Cold simulator keyboards can drop the last key if clearing and
            // typing share one event. Keep both operations observable.
            let count = (field.value as? String)?.count ?? 0
            if count > 0 { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count)) }
            field.typeText(expected)
            let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: field)
            if XCTWaiter.wait(for: [typed], timeout: 5) == .completed { break }
        }
        XCTAssertEqual(field.value as? String, expected)
    }

    /// Saves from the category sheet, uncategorized unless categories were ticked.
    @MainActor func confirmSave() {
        let confirm = buttons["save-series-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 15), "Saving asks for categories\n" + debugDescription)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10))
    }
    /// Where the person stopped, as the series bar's Read button says it.
    @MainActor func readingPlace(file: StaticString = #filePath, line: UInt = #line) -> String {
        let read = buttons["manga-read"]
        let known = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value CONTAINS 'Chapter'"), object: read)
        XCTAssertEqual(XCTWaiter.wait(for: [known], timeout: 15), .completed, "No reading place\n" + debugDescription, file: file, line: line)
        return read.value as? String ?? ""
    }
    /// One tap on a series' source control opens the sources sheet.
    @MainActor func openSourcesSheet() {
        let menu = buttons["manga-source-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), debugDescription); menu.tap()
        XCTAssertTrue(navigationBars["Sources"].waitForExistence(timeout: 10), "One tap opens the sources sheet\n" + debugDescription)
    }
    /// The sources sheet opens half height; its lower rows are a swipe away.
    @MainActor @discardableResult func revealSourcesRow(_ id: String) -> XCUIElement {
        let row = buttons[id].firstMatch, sheet = navigationBars["Sources"]
        for _ in 0..<6 where !(row.exists && row.isHittable) {
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: 260))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -240)))
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing \(id)\n" + debugDescription)
        return row
    }
    /// Enlarges a series cover. It answers once its artwork is there.
    @MainActor func enlargeCover() {
        let cover = buttons["expand-anime-cover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 35), debugDescription)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: cover)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 20), .completed, debugDescription)
        cover.tap()
        XCTAssertTrue(buttons["Close enlarged image"].waitForExistence(timeout: 15), debugDescription)
    }
    /// Flips a labelled switch. The whole row is the switch, but only its thumb
    /// answers a tap, and on iPad the middle of the row does nothing.
    @MainActor func flip(_ toggle: XCUIElement, to value: String) {
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), debugDescription)
        for attempt in 0..<3 where toggle.exists && toggle.value as? String != value {
            let thumb = toggle.switches.firstMatch
            if thumb.exists && thumb.isHittable { thumb.tap() }
            else if attempt == 0 { toggle.tap() }
            else { toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap() }
            let done = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in toggle.exists && toggle.value as? String == value }, object: nil)
            if XCTWaiter.wait(for: [done], timeout: 5) == .completed { return }
        }
        XCTAssertTrue(toggle.exists && toggle.value as? String == value, "\(toggle) did not change to \(value)\n" + debugDescription)
    }
    /// Types into a field and waits until it holds the text: a slow Mac's
    /// keyboard can drop keys while it is still coming up.
    @MainActor func enter(_ text: String, into field: XCUIElement) {
        for _ in 0..<3 {
            field.tap()
            _ = keyboards.firstMatch.waitForExistence(timeout: 10)
            let old = field.value as? String ?? ""
            if !old.isEmpty, old != field.placeholderValue {
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
            }
            field.typeText(text)
            let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
            if XCTWaiter.wait(for: [typed], timeout: 15) == .completed { return }
        }
        XCTAssertEqual(field.value as? String, text)
    }
    @MainActor func revealInContent(_ element: XCUIElement, upward: Bool = true) {
        for _ in 0..<24 {
            let surface = contentSurface
            let bounds = surface.frame
            let frame = element.exists ? element.frame : .zero
            // Asking whether something past the edge can be tapped is an error.
            if frame.midX > bounds.minX, frame.midX < bounds.maxX, frame.midY > bounds.minY + 12,
               frame.midY < bounds.maxY - 35, element.isHittable { return }
            // The end of a row that scrolls sideways, such as Home's shortcuts.
            if element.exists, element.frame.height > 0, element.frame.midX >= bounds.maxX - 20,
               element.frame.midY > bounds.minY + 60, element.frame.midY < bounds.maxY - 60 {
                let y = element.frame.midY - bounds.minY, row = surface.coordinate(withNormalizedOffset: .zero)
                row.withOffset(CGVector(dx: bounds.width * 0.8, dy: y))
                    .press(forDuration: 0.05, thenDragTo: row.withOffset(CGVector(dx: bounds.width * 0.25, dy: y)), withVelocity: .slow, thenHoldForDuration: 0.05)
                continue
            }
            let backwards = element.exists && element.frame.height > 0 ? element.frame.midY < bounds.midY : !upward
            // A keyboard covers the lower half, where a drag would never reach the page.
            let typing = keyboards.firstMatch.exists
            let start = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? (typing ? 0.2 : 0.35) : (typing ? 0.42 : 0.75)))
            let end = surface.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: backwards ? (typing ? 0.42 : 0.70) : (typing ? 0.18 : 0.40)))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.05)
        }
        // Asking something that isn't there for its identifier would hide the screen's own report.
        guard element.exists else { XCTFail("Could not find \(element)\n" + debugDescription); return }
        XCTAssertTrue(element.isHittable, "Could not reveal \(element.identifier)\n" + debugDescription)
    }
}
