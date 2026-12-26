import XCTest

final class AppSmokeTests: XCTestCase {
    @MainActor
    func testDisplayOptionsAndExploreDensityOnPhone() throws {
        continueAfterFailure = false
        // On a new simulator the first-launch setup would cover the tabs.
        let app = XCUIApplication(); app.launchArguments = ["-setup.lifecycle", "finished"]; app.launch()
        app.openExploreControl("explore-display-options")
        XCTAssertTrue(app.navigationBars["Display options"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.sliders["explore-list-size"].isHittable)
        app.sliders["explore-list-size"].adjust(toNormalizedSliderPosition: 0.6)
        let saved = app.sliders["explore-list-size"].value as? String
        app.buttons["Done"].tap()
        app.terminate(); app.launch()
        app.openExploreControl("explore-display-options")
        XCTAssertTrue(app.navigationBars["Display options"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.sliders["explore-list-size"].value as? String, saved)
        app.buttons["Done"].tap()
        revealExplore(app.buttons["explore-category-topTen"], in: app)
        app.buttons["explore-category-topTen"].tap()
        XCTAssertTrue(app.textFields["discovery-search"].waitForExistence(timeout: 15))
        waitForLoadingToFinish("Loading anime…", in: app)
        app.chooseLayout("Grid")
        app.chooseColumns(3)
        capture("Phone-Custom-Explore-Grid")
        app.chooseLayout("List")
    }

    @MainActor
    func testExploreCategoryFilters() throws {
        continueAfterFailure = false
        // On a new simulator the first-launch setup would cover the tabs.
        let app = XCUIApplication(); app.launchArguments = ["-setup.lifecycle", "finished"]; app.launch()
        XCTAssertTrue(app.waitForExplore(timeout: 20))
        XCTAssertTrue(app.buttons["explore-category-topTen"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["Continue watching"].exists)
        waitForLoadingToFinish("Finding your season…", in: app)
        revealExplore(app.buttons["explore-category-topTen"], in: app)
        app.buttons["explore-category-topTen"].tap()
        XCTAssertTrue(app.textFields["discovery-search"].waitForExistence(timeout: 15))
        waitForLoadingToFinish("Loading anime…", in: app)
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "discovery-entry-")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 35))
        if XCUIApplication.isPhone {
            capture("Expanded-Trending")
            app.pickAnimeFilters(["format-MOVIE"])
            XCTAssertEqual(app.buttons["anime-filters"].value as? String, "1 picked")
        } else {
            XCTAssertTrue(app.buttons["discovery-genre"].exists)
            XCTAssertTrue(app.buttons["discovery-year"].exists)
            XCTAssertTrue(app.buttons["discovery-season"].exists)
            capture("Expanded-Trending")
            app.buttons["discovery-format"].tap()
            XCTAssertTrue(app.buttons["Movie"].waitForExistence(timeout: 10))
            app.buttons["Movie"].tap()
        }
        waitForLoadingToFinish("Loading anime…", in: app)
        XCTAssertTrue(entry.waitForExistence(timeout: 35))
        capture("Filtered-Category")
    }

    @MainActor
    func testLibraryLayoutsDubCountsAndRating() throws {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--ui-library-preview"]; app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 35))
        XCTAssertFalse(app.staticTexts["Continue watching"].exists)
        app.chooseLibraryLayout("Grid")
        app.chooseLibraryColumns(3)
        app.chooseLibraryOrder("AniList rating")
        // A cover says that English audio is out in one word.
        let entry = app.buttons["library-entry-1"]
        let dubbed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", "Dub"), object: entry)
        XCTAssertEqual(XCTWaiter.wait(for: [dubbed], timeout: 35), .completed, app.debugDescription)
        capture("Library-Grid-Three-Columns")
        app.terminate(); app.launch()
        app.appTab("My Library").tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 35))
        if XCUIApplication.isPhone { app.openLibraryList("library-status-CURRENT") }
        app.assertLibraryLayout("Grid")
        app.assertLibraryColumns(3)
        app.assertLibraryOrder("AniList rating")
        app.chooseLibraryLayout("List")
        // The list spells it out, as it has since build 218.
        let dub = app.staticTexts["library-dub-1"]
        XCTAssertTrue(dub.waitForExistence(timeout: 15))
        let known = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "English dub available"), object: dub)
        XCTAssertEqual(XCTWaiter.wait(for: [known], timeout: 35), .completed)
        let genres = app.descendants(matching: .any).matching(identifier: "library-genres-1").firstMatch
        XCTAssertTrue(genres.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(genres.label.contains("Action")); XCTAssertTrue(genres.label.contains("Sci-Fi"))
        capture("Library-List-Dub-Counts")
    }

    @MainActor
    func testExploreAtAGlanceLibraryDubAndAiringIndicators() throws {
        continueAfterFailure = false
        let app = XCUIApplication(); app.launchArguments = ["--ui-library-preview"]; app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 35))
        app.appTab("Explore").tap()
        waitForLoadingToFinish("Finding your season…", in: app)
        // A cover in a row says when English audio is out.
        let shelfDub = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "explore-shelf-entry-", "English dub available")).firstMatch
        for _ in 0..<8 where !shelfDub.waitForExistence(timeout: 4) { app.scrollViews["explore-scroll"].swipeUp() }
        XCTAssertTrue(shelfDub.exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "explore-next-")).firstMatch.exists)
        capture("Explore-Glance-Shelves")

        app.openAnimeCatalogSearch()
        let search = app.textFields["discovery-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 15))
        app.chooseLayout("List")
        search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["discovery-entry-1"].waitForExistence(timeout: 35))
        let dub = app.staticTexts["explore-dub-1"]
        XCTAssertTrue(dub.exists)
        let known = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "English dub available"), object: dub)
        XCTAssertEqual(XCTWaiter.wait(for: [known], timeout: 35), .completed)
        XCTAssertEqual(app.staticTexts["explore-library-1"].label, "Watching")
        XCTAssertTrue(app.staticTexts["explore-library-5"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["explore-library-5"].label, "Completed")
        XCTAssertFalse(app.descendants(matching: .any)["explore-airing-1"].exists)
        XCTAssertFalse(app.staticTexts["explore-next-sub-1"].exists)
        capture("Explore-Glance-List")

        app.chooseLayout("Grid")
        // Two per row leaves each card room for its genre chips.
        app.chooseColumns(2)
        XCTAssertTrue(app.staticTexts["explore-dub-1"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["explore-dub-1"].label, "English dub available")
        XCTAssertEqual(app.staticTexts["explore-library-5"].label, "Completed")
        XCTAssertFalse(app.descendants(matching: .any)["explore-airing-5"].exists)
        XCTAssertFalse(app.staticTexts["explore-next-sub-5"].exists)
        // iPhone's plain covers leave the genres to the list.
        let genres = app.descendants(matching: .any).matching(identifier: "explore-genres-1").firstMatch
        XCTAssertEqual(genres.exists, !XCUIApplication.isPhone)
        if genres.exists { XCTAssertTrue(genres.label.contains("Action")); XCTAssertTrue(genres.label.contains("Sci-Fi")) }
        capture("Explore-Glance-Grid")
        app.chooseLayout("List")
    }

    @MainActor
    func testScheduleNavigationAndSavedDubFilter() throws {
        continueAfterFailure = false
        // On a new simulator the first-launch setup would cover the tabs.
        let app = XCUIApplication(); app.launchArguments = ["-setup.lifecycle", "finished"]; app.launch()
        XCTAssertTrue(app.appTab("Schedule").waitForExistence(timeout: 20))
        app.appTab("Schedule").tap()
        XCTAssertFalse(app.segmentedControls["schedule-mode"].exists)
        let week = app.buttons["schedule-week"]
        XCTAssertTrue(week.waitForExistence(timeout: 15))
        let initial = week.value as? String
        XCTAssertNotNil(initial)
        app.buttons["Next week"].tap()
        XCTAssertNotEqual(week.value as? String, initial)
        app.buttons["Previous week"].tap()
        XCTAssertEqual(week.value as? String, initial)
        week.tap()
        XCTAssertTrue(app.navigationBars["Choose a date"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.datePickers.firstMatch.exists)
        capture("Schedule-Date-Picker")
        app.buttons["Done"].tap()
        app.segmentedControls["schedule-release-type"].buttons["Dub"].tap()
        waitForLoadingToFinish("Loading releases…", in: app)
        capture("Schedule-Dub-Filter")
        app.terminate(); app.launch()
        app.appTab("Schedule").tap()
        XCTAssertFalse(app.segmentedControls["schedule-mode"].exists)
        XCTAssertTrue(app.segmentedControls["schedule-release-type"].buttons["Dub"].isSelected)
        app.segmentedControls["schedule-release-type"].buttons["All"].tap()
    }

    @MainActor
    func testLibrarySearchDetailCoverAndDubSchedule() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--ui-library-preview"]
        app.launch()
        XCTAssertTrue(app.appTab("My Library").waitForExistence(timeout: 20))
        app.appTab("My Library").tap()
        XCTAssertTrue(app.buttons["library-entry-1"].waitForExistence(timeout: 35))
        XCTAssertTrue(XCUIApplication.isPhone ? app.textFields["library-search"].exists : app.buttons["library-search-open"].exists)
        XCTAssertTrue(app.buttons["library-status-CURRENT"].exists)
        capture("My-Library-Reference")

        let search = app.openLibrarySearch()
        search.tap(); search.typeText("Cowboy\n")
        XCTAssertTrue(app.buttons["library-entry-1"].exists)
        XCTAssertFalse(app.buttons["library-entry-205"].exists)
        app.buttons["library-entry-1"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 35))
        capture("Anime-detail")
        app.enlargeCover()
        capture("Expanded-cover")
        app.buttons["Close enlarged image"].tap()
        XCTAssertTrue(app.buttons["expand-anime-cover"].waitForExistence(timeout: 15))
        app.openAnimeInfo()
        let dubLink = app.buttons["detail-episodes-dubbed"]
        app.revealInContent(dubLink); dubLink.tap()
        XCTAssertTrue(app.navigationBars["English dub"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Upcoming releases"].exists)
        capture("Anime-dub-schedule")
    }

    @MainActor
    func testFourTabsAndAccountSettings() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // On a new simulator the first-launch setup would cover the tabs.
        // Another test may have hidden a tab, so start from the default ones.
        app.launchArguments = ["-setup.lifecycle", "finished", "-navigation.tabs.v1", "default"]
        app.launch()

        for title in ["Explore", "Schedule", "My Library", "News"] {
            let tab = app.appTab(title)
            XCTAssertTrue(tab.waitForExistence(timeout: 15), "Missing tab: \(title)")
            tab.tap()
            let navigationTitle = title == "News" ? "Anime News" : title == "Schedule" ? "Weekly schedule" : title
            if title == "Explore" { XCTAssertTrue(app.waitForExplore(timeout: 10)) }
            else if title == "My Library" { XCTAssertTrue(app.librarySection.waitForExistence(timeout: 10)) }
            else { XCTAssertTrue(app.navigationBars[navigationTitle].waitForExistence(timeout: 10)) }
            if title == "Explore" { waitForLoadingToFinish("Finding your season…", in: app) }
            if title == "Schedule" { waitForLoadingToFinish("Loading releases…", in: app) }
            if title == "News" { waitForLoadingToFinish("Loading headlines…", in: app) }
            XCTAssertFalse(app.staticTexts["Unable to read the saved AniList connection."].exists,
                           "The signed simulator app must be able to read its Keychain.")
            capture(title)
        }

        app.appTab("My Library").tap()
        app.openLibrarySettings()
        XCTAssertTrue(app.buttons["settings-sources"].exists)
        app.revealSettingsDestination("settings-account")
        XCTAssertTrue(app.buttons["settings-account"].waitForExistence(timeout: 10)); app.buttons["settings-account"].tap()
        XCTAssertTrue(app.textFields["AniList app ID"].exists)
        XCTAssertTrue(app.buttons["Connect AniList"].exists)
        XCTAssertFalse(app.switches["settings-mature-stories"].exists)
        capture("Settings")
        app.closeSettings()
        XCTAssertTrue(app.librarySection.waitForExistence(timeout: 10))
    }

    @MainActor
    private func revealExplore(_ element: XCUIElement, in app: XCUIApplication) {
        // Slow drags: a fast swipe throws the row right past the screen.
        app.revealInContent(element)
    }

    @MainActor
    private func waitForLoadingToFinish(_ label: String, in app: XCUIApplication) {
        let indicator = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 45), .completed,
                       "Loading did not finish: \(label)")
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "AnimeCompanion-\(name.replacingOccurrences(of: " ", with: "-"))"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
