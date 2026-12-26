## Sheets no longer freeze AniNext (0.62.99, build 254)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Never let a value from `onGeometryChange` redraw the view it was measured in: while UIKit
  lays out a sheet inside its animation, SwiftUI repeats the pass until nothing changes, and
  `SpotlightHero` never got there. `SpotlightTexts` holds the heights without the hero
  observing it, `SpotlightTextHeight` redraws only the shade, the cover and the line the
  header turns solid at, and a changed height waits until the pass is done.

---

## One Explore, and linked manga on Home from MangaBaka (0.62.98, build 253)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `ExploreDesign`, `UnifiedExploreView` and the `.discovery` and `.grid` surfaces are gone.
  `ExploreStory` and its cards stay for the search through every catalog. The old settings
  keys are ignored in backups and sync.
- `HomeReadingItem.record` carries a `HomeBookLink` (`App/LinkedSeriesRecords.swift`). Its
  series is nil until MangaBaka's record is known, and the source's cover shows until then.
  A linked title the content settings hide keeps its source page.
- `LinkedSeriesRecords` keeps up to 60 records in `HomeContentCache` and asks again after a
  day. Home waits for it, the links and the account before it shows books.
- `HomeSpotlight.height`: one height for every title whenever a cover stands beside the text.
- `SpotlightHero` keeps each title's text height, and is the one that knows whether the
  text is under the header (`under`); the page's `passed` follows it.

---

## Every source syncs, and iPad's Explore, search and source pages (0.62.97, build 252)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `MangaExtensionStore.applyDeviceSync` returns a `SyncPass`: a notice, and whether more is
  waiting. `DeviceSyncStore` then starts the next pass at once. A package that failed waits
  15 minutes (`syncRetries`); Sync now clears that.
- `DeviceSyncMangaExtension.package(installed:catalog:)` (Core) picks the version. Never an
  older one than the device has.
- `MangaExtensionState.maximumInstallations` (256) is the one limit for storage and sync.
- `DiscoveryBrowseView` has one top for both views; the `Phone…` names there are history.
  iPad keeps its own cards, and its own choice of list or covers.
- `SourcePageLook(saved:)` no longer depends on the device.
- `SpotlightViewport.fittingCover`: how tall a wide picture with a standing cover is.

---

## Backup and sync, redone (0.62.96, build 251)

IPA link, CI and phone checks: see BUILD_STATUS.md. How it works: `docs/device-sync.md`.

- **Renaming or removing a synced key is safe now**: `DeviceSyncDocument.read`,
  `DeviceSyncBackup.read` and `DeviceSyncJournal.read` drop what `DeviceSyncPayload.usable`
  refuses. Builds up to 250 still refuse a whole file with a new key, so both devices need 251.
- New kinds of entry: `category.`, `shelf.` (a title's categories) and `book.marks.`.
- `DeviceSyncPreferences.deviceKeys` are only in backups, and only restored on the same kind
  of device. Put a new "each device chooses" setting there.
- `GitHubSync` (Core) talks to the gist through a closure, so tests need no network.
  `GitHubSyncFolder` (App) compresses and encrypts; its key comes from the token.
- Use `BackupFilePicker`, never `fileImporter`.
- Changes are compared once things are still for 2 seconds (12 with GitHub), and sent when
  the app is left. `DeviceSyncScheduler.localChange` is no longer used by the app.

---

## Source page, season tiles and Home's manga covers, each with several designs (0.62.95, build 250)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `PageLooks.swift` (Core) has the choices: `SourcePageLook`, `SeasonTilesLook`,
  `HomePictureLook`. Each keeps the earlier page as a case. None are synced.
- `MangaSourceBrowseView` has one catalog for each look; `classicCatalog` is the page up to
  build 249 and only that one folds its search. Shared pieces are in `SourcePageParts.swift`.
- The header design's search bar lies over the scroll view. `SourceBarGap` reports where it
  belongs and only `SourceBarHolder` observes that, so scrolling doesn't redraw the catalog.
- `SeasonTile.around(.current())`: the season that is on, the next and the two before.
- `SpotlightHero.besideText`: the text brings its own cover, the picture is only color.

---

## Tabs for the lists on Manga & Novels, a page style choice, and hold to add in a source (0.62.94, build 249)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `ExploreSurface.groupsLists`: neighbouring MangaBaka lists are one `ExploreBlock`, shown
  by `ReadingShelfTabs` on both pages. Saved layouts are version 4; an iPhone manga page
  saved before that has its lists gathered once (`gatherLists`).
- Ask `PhoneDesign.phoneReading` which Manga & Novels page shows, not `isOn`.
  `ReadingPageLook` (Core) isn't synced, like the other two.
- `phoneSizes()` runs one of the iPhone's pages in a compact width inside iPad's view.
- `SourceQuickAdd.swift`: the menu only changes state; everything it asks (name, removal,
  duplicate) is shown by `quickAddQuestions` on the page, because a menu can't present.

---

## iPhone or iPad view on either device, and iPad's navigation back at the top (0.62.93, build 248)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Ask `PhoneDesign`, not `UIDevice`, which design to show: `isOn` is the iPhone's, `wide` is
  iPad's design on an iPad (sidebar, split view, regular columns), `enlarged` is the
  iPhone's design on an iPad, which runs in a compact width. `isOn` only changes in
  `refresh()`, from `applyLayoutPreference` when Settings closes; `viewChanges` then builds
  every page anew.
- `DeviceView` and `LibraryLook` (Core) aren't synced on purpose.
- `TabletLayout`'s key is `display.ipad.layout.v2` and its default is `.fullWidth`. An
  earlier "sidebar" isn't carried over, because it used to be the default.
- My Library follows `libraryStyle` in the environment, or `PhoneDesign.libraryShelves`.
- `SpotlightHero` stands a manga or novel cover in front of its color (`stands`) on wide
  pages, and on narrow ones with `covers`.
- `ExploreSurface.feedsInForYou`: pinned feeds are still in the saved order, but have no
  row of their own there.

---

## Anime search with one Filters page, and a search for each part (0.62.92, build 247)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `PhoneAnimeSearch.swift` holds the iPhone's controls, Filters page and covers.
  `DiscoveryBrowseView` keeps the loading for both devices; iPad's controls are `tabletTop`.
- `AnimeActiveFilter.list` compares with `opening`, what the page was opened with, so
  "This season" doesn't show its own season as a chip. Clear goes back to `opening`.
- The iPhone's grid-or-list choice for anime lists has its own key
  (`SeriesLayoutDefaults.phoneAnimeKey`), which isn't synced: the shared one is iPad's.
- `StorySearchScope.reading` is manga, novels and installed sources. `ExploreSearchRoute`
  takes the words typed so far.
- Chips on the Filters page use `SheetTap`: on iOS 18 a normal button in a sheet's scroll
  view fires when a scroll starts on it.

---

## Spotlight back on Anime, anime search and feed fixes (0.62.91, build 246)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `PhoneAnimePicture` (`PhonePicture.swift`) is the iPhone's picture; `SpotlightHero` has
  `dots` for it. `.phoneAnime` has the `.spotlight` row again: use `offersPicture` for
  "can be turned off". `hasPicture` still means iPad's layout. A layout saved by build
  245 gets the row in front.
- `DiscoveryRoute.search` is the anime catalog search. iPad's magnifier still opens the
  story search.
- `DiscoveryFeedEditor` keeps a new draft's name empty until one is typed (`named` is the
  draft with its suggestion). `DiscoveryFeed.init` fills in an empty name, so clear it
  after. A cancelled preview request changes nothing.
- The iPhone's feed editor opens from `PhoneReadingExplore`, not from its lazy row.

---

## Explore without the picture, and feeds inside For you (0.62.90, build 245)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `ExploreSurface.phoneAnime` and `.phoneReading` are the iPhone's own layouts; use
  `.animePage` / `.readingPage` for the one of this device. `startPhonePages()` copies
  added widgets and hidden rows from the shared layout once
  (`ExplorePreferences.phone`). Feed pins stay in `.reading`, for both devices.
- `PhoneReadingExplore.swift` is the iPhone's manga page; `MangaBakaExploreContent` is
  iPad only again. `ExploreView` draws both devices (`phone`).
- `PhoneExplore.swift` has the shared parts: `PhoneGreeting` (tiles), `PhoneKindCovers`
  (a title already on the page, a request only for a kind it has none of),
  `PhoneGenres`, `PhoneSeriesShelf`.
- `PhoneForYou`: `chosen` is a feed or nil for the picks. A new feed is selected when
  it appears. Without a MangaBaka account the first feed shows.
- `PhoneFeedForm` is the iPhone's body of `DiscoveryFeedEditor`, which keeps the draft,
  the preview request and saving.
- `MangaReadingState.byUse` orders sources by days a series was read (positions with
  pages), last 90 days first.
- `DiscoveryFilters(formats:)` asks AniList for several formats (`format_in`); choosing
  one format replaces them.
- `MangaBakaCover(sharp:)` puts `sharpCoverURL` over the small cover, for covers around
  150 points wide.

---

## Sharp manga and novel covers on Explore (0.62.89, build 244)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `MangaBakaSeries.coverURL` is only 350 pixels wide. `sharpCoverURL` (the x2 or x3 of
  the 350 size, then the original) is for a cover up to about 350 points wide;
  `MangaBakaCover(full:)` puts the original over the small one for a full picture.
- `SpotlightHero(dots:)` draws a glow, not a picture, behind a MangaBaka series;
  `PhoneSharpCover` (`PhoneExplore.swift`) is the cover, in the hero's `open` part.
- `PhoneFormatsAndGenres` and `PhoneReadingFoot` are the iPhone's. iPad keeps
  `ReadingFormatsAndGenres` and the two buttons (`tab == nil`).
- UI test: `PhoneReadingExploreUITests`.

---

## New Explore, My Library and Sources on iPhone (0.62.88, build 243)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `PhoneDesign.isOn` (`PhoneExplore.swift`) decides by device, not by width: an iPad in
  a narrow window keeps the iPad pages. A change to one of these pages needs a look at
  the other device's version.
- Explore: `PhoneExploreTab` picks what is shown; `ExploreView` draws All and Anime,
  `ReadingExploreView` Manga and Novels. `SpotlightHero(dots:)` is the picture with
  centered text. Rows still come from Customize Explore.
- My Library: `LibraryStyle` in the environment is `.wall` on iPad, `.shelves` on the
  iPhone's first page and `.list` on a page with one list. The four library views build
  a `LibraryLists` once, for the bar and for the shelves. `CoverWallTile` puts the
  words under the cover for `.shelf` and `.grid`.
- Options: `PhoneLibraryOptions`. Sources: `PhoneSourcesView`, `PhoneManageSources`,
  `PhoneAddSources`. They use the same saved settings as the iPad pages.
- `staysAboveKeyboard(_:text:)` (`KeyboardReveal.swift`): a field that appears and takes
  the keyboard in one step isn't scrolled into view by the system.

---

## Torrent searches no longer get stuck (0.62.87, build 242)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `SeanimeRunner` ran its worker in a web view that was in no window, and nothing
  told WebKit the page was still working once `begin` had returned. It now sits behind
  the app (1 by 1 point, `keepAwake`), and `begin` answers only when the work is over,
  so the open call keeps the page's process running. `halt()` ends that call.
- `accessibilityElement(children: .contain)` on the setup page's video player panel.

---

## Scrolling a page that slides up never presses its buttons (0.62.86, build 241)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `SheetTap(.plain)`, `SheetTap(.borderedProminent)` and so on (`LibraryControls.swift`)
  keep a button's system look and only answer a tap. Use it, or `SheetTapStyle`, for
  buttons in a `ScrollView` that can be inside a sheet, pages pushed in Settings too:
  on iOS 18 a plain `Button` there also fires when a scroll starts on it, with or
  without detents. `testScrollThatStartsOnASourceOrReleaseIsNotATap` covers it.
- `accessibilityElement(children: .contain)` on the setup page's adult choice and the
  Series news shelf, whose identifiers had replaced their buttons' own.
- UI tests: `enter(_:into:)` types and waits for the text; `--ui-catalog-loading-long`
  keeps Explore loading for 30 seconds.

---

## Covers in My Library count episodes like the list (0.62.85, build 240)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Covers in Anime and All use `.broadcast` for the airing progress; only "Behind
  first" sorting reads `store.airingProgressSource`.
- UI tests: `XCUIApplication.flip(_:to:)` for switches (only the thumb answers a tap
  on iPad), `openAnimeInfo()` for what moved to a series page's More Info tab.

---

## Fixes for the new design (0.62.84, build 239)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `SheetTapStyle` (`LibraryControls.swift`): on iOS 18 a `Button` in a scrolling
  sheet also fires when the finger that pressed it scrolls. Use this style for
  buttons in a `ScrollView` inside a sheet.
  `testScrollingTheControlsNeverPressesAButton` covers it.
- `SpotlightViewport.picture` follows its share on wide screens too.

---

## The new design: Home, Explore, My Library and Downloads (0.62.83, build 238)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `App/Spotlight.swift` is the shared kit: `SpotlightHero` (the picture),
  `SpotlightHeader`, chips, pills, panels and page color. Home (`HomeSpotlight`),
  Explore (`ExploreView`, `ReadingExploreView`) and `DownloadsView` use it.
- My Library: `LibraryPage` (frame and floating buttons), `LibraryBar` (part,
  statuses, search), `LibraryControls` (the sheet), `LibraryTiles` and
  `CoverWallView` (tiles). Caption words are in Core's `CoverCaption`.
- `DesignUpdate` runs once (`design.update.238`): Explore goes to Spotlight and My
  Library to covers. Arranged Home and Explore pages are left alone.
- Set an accessibility identifier before `.safeAreaInset`: after it, the inset's own
  buttons lose their names.
- `DesignTourUITests` takes real screenshots of every page. Run it with
  `show_screens=true` and read them with `scripts/read-screens.py`.
- Gone: `FeaturedAnimeCarousel`, `SpotlightLoop`, `SpotlightTitlePresentation`.

---

## Local without the search card (0.62.82, build 237)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `SavedSeriesLibraryView` no longer ends with a card that opened
  `MangaSearchRoute`. The one on the Sources page (`manga-discover-stories`) stays.
- Explore and My Library are being redesigned. The user picks from mockups first;
  every feature on both pages has to survive the redesign.

---

## Temple Scan and the listed extensions (0.62.81, build 236)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `listed_source_tests.rs` runs seven pinned extensions on
  `OwnedFixtures/listed-sources.json`. Add a case there before a new test file.
- Hidden extension pages sit in the window behind the app, under a black cover: a
  page outside any window gets no animation frames, and Temple Scan waits for them.
- The browser reports what a page loads itself as `"observed": true` requests, with
  no answer expected. `evaluate` with `"start": true` waits for the next page.
- `followRedirects(false)` travels as the `stay` field; the app then returns the
  3xx instead of following it.
- A website that redirects to its own check page is kept through
  `MangaWebsiteCheck.noteChallenge`, so the verifier opens that page.
- `LinkedSourceCard` is one button (`manga-source-menu`). Its old menu actions are
  `.page` and `.removeLink` in `LinkedSourcesSheet`. The card in
  `MangaBakaSourceLinkSection` keeps its menu: no sheet opens from there.
- Epsilon Scan ×2 stop at `WebView.getResources`: they need an Android virtual
  display and simulated touches. Don't stub it.
- `main` has a daily extension tracker (`docs/extension-tracker/README.md`) that
  may fix gaps by itself. Fetch `main` before runtime work.

---

## Websites verify by themselves (0.62.80, build 235)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `MangaAutoVerifier` opens a stopped source's website in a real `WKWebView`
  behind the root view, full size with a black cover, two at a time. The rules for
  when it passed or needs the person are `MangaWebsiteCheckWatch` in Core. It never
  touches the page. One automatic try per website in 10 minutes
  (`MangaWebsiteAttempts`), so a website that keeps asking can't loop.
- Pages use `.verifiesWebsite(source, needed:allowed:ask:retry:)`. Don't open the
  verification sheet straight from `needsVerification`.
- Checks an extension draws itself (`challengedPage` is nil, such as MangaCloud)
  aren't attempted; only the extension can show them.
- Migration keeps `blocked` sources with the session they had. When
  `searchRevision` changes, `askAgain` searches only those, after running searches.
- `SystemClock.elapsedRealtime` counts from the phone's start, through sleep.
  MangaFire signs requests with it and the website's `Date` header.
- UI tests: `--ui-check-passes` and `--ui-check-waits` put an owned check in front
  of Harbor Mirror.

---

## Bar polish, linked marks and a new weekly widget (0.62.79, build 234)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `AiringThisWeekView` draws two designs from `homeWidgetStyle`: `.featured` (Day
  by day, the default) and `.grid` (Classic, the user likes it: keep it). Use
  `HomeSection.title(of:)` for a style's name, never `style.title`.
- `SavedMark(saved:linked:)` marks source covers. The catalog and the source page
  both mean "linked for the connected account, through any of the sources".
- My Library's section is called Local on screen; the code still says `saved`.

---

## Simpler series pages and automatic MangaBaka updates (0.62.78, build 233)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- `SeriesActionBar` is the bottom bar of both series pages. On a MangaBaka page
  `LinkedSeriesBar` loads the chapters into a `MangaBookModel` from `SeriesBooks`,
  which the Chapters tab shares, so Read works before that tab is ever shown.
- Automatic updates are on unless `MangaProgressPolicy.choice(link)` is false.
  Never read that key with `bool(forKey:)`: a missing value means on.
- `SeriesStatusCard` is gone. `LinkedSourceCard` (MangaBaka page) and
  `SourceSelector` (source page) share the `manga-source-menu` identifier.

---

## iPad sidebar keeps open pages (0.62.77, build 232)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Never put a `TabView` in a `NavigationSplitView`: it empties the stack of each
  tab being left. The iPad sidebar is a list beside the tabs in an `HStack`; it
  folds to icons, and a compact window uses the tab bar.
- Build 222's open iPad notes (My Library without a navigation bar, Explore's
  search button doing nothing) may have had the same cause. Not rechecked yet.

---

## Reset theme and unlinking fixes (0.62.76, build 231)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- A `List` or `Form` row with more than one control needs
  `.buttonStyle(.borderless)` (or `.plain`) on its buttons. A default-style button
  there acts as a tap on the whole row and fires the row's other controls.
- An `.alert` on a view that is presenting a sheet closes that sheet. Hold it
  back while one is open, as `sheetOpen` does in `MangaTitleDetailView`.
- UI tests on one simulator share saved settings. A test that launches without
  `--ui-reset-content-preferences` must set what it relies on.
- A `Toggle` in a UI test: tap its inner switch
  (`toggle.descendants(matching: .switch).allElementsBoundByIndex.last`), then
  check its value. The outer element covers the row, where a tap may do nothing.

---

## Shortcuts page fix (0.62.75, build 230)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Never keep a `Binding` in an optional property of a view
  (`var saved: Binding<String>?`). SwiftUI doesn't refresh it, so the page saves
  but draws the old value. Use `@Binding`, with a `.constant` or a second
  initializer where there is no value.
- UI tests run on iOS 18 simulators, where the dock's `dock-tab-…` identifiers
  don't exist. Use `app.appTab("Home")`. Tests that measure the glass dock skip
  themselves below iOS 26. Leave Settings with `app.closeSettings()` and open it
  from My Library with `app.openLibrarySettings()`.

---

## Home redesign, edit mode and widget gallery (0.62.74, build 229)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Home's layout model is `HomePreferences.swift` in AnimeCore (version 7 JSON,
  tested in `HomeLayoutTests`). A new widget is a `HomeSection` case plus its
  `styles`, `supportsLayout`, `defaultCount` and `category`; the editor,
  gallery and settings read those, so nothing else lists widgets by hand.
- `HomeWidgetContent` is the only place a section becomes a view, for Home and
  Explore. It sets `homeWidgetStyle` and `homeWidgetLayout`. Build new widgets
  from `HomeWidgetKit.swift` (header, shelf, cover, pill, row panel, tile).
- `homeVisuals.width` is the space a widget has. Read it instead of the size
  class: on iPad a widget may share its line. `homeShelfInset` is how far a
  shelf may run past the widget to reach the screen's edge.
- `HomeSection.shortcuts` ("Your companion") is retired. It stays readable for
  Explore layouts that have it, which is why `allCases` is written out.
- The gallery's drawings (`HomeWidgetMiniature`) use covers already on the
  device and request nothing. Only the page for one widget shows it live.
- Pages opened from a list in edit mode use `navigator?.open { Page() }`, not
  `navigationDestination(isPresented:)`: links on such a page would open
  underneath it.
- Per-widget preferences outside the layout: `home.reading.showsSource.v1`,
  `home.community.filter.v1`, `home.columns.v1`, `home.headerArtwork.v1`. All
  are in `DeviceSync`.

---

## Sources in one sheet, MangaBaka linking and searchable settings (0.62.73, build 228)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Titles: `SeriesTitles.swift` in AnimeCore. `SeriesTitleCleaner` is for
  searching and matching only; never store or show its result as the title.
  `MangaReadingStore.titleOptions(for:)` builds the chips for a title, and
  `SeriesTitleSearchField` shows them. Use both for any new search by title.
- Matching: `MangaBakaMatcher.rank` for catalog results, `SeriesMatcher` for
  saved series. A reason that argues against a match is a caution
  (`isCaution`); covers alone never make a likely match.
- Comparing sources: `MangaSourceComparison` in AnimeCore holds every label and
  the series page's line (`hint(for:)`). Add rules there, with tests.
- `LinkedSourcesSheet` does nothing to its page itself: it reports a
  `SourceSheetAction`, and the page acts in `onDismiss`. Switching rebuilds the
  page, which would tear down a sheet still on it.
- Switching a source on the series page doesn't change the preferred one. From
  My Library's Compare, choosing a source does set it.
- Never put `SeriesGrid` or `SeriesList` inside a `LazyVStack`: the page can go
  blank after more titles load (seen on a source's page after Try next page).
  Use a plain `VStack`; the grid is lazy already.
- Settings: add new settings to `SettingsIndex` (AnimeCore, tested), with
  `.settingsAnchor` on the row, or search won't find them. Pages open through
  `SettingsRoute`.
- AnimeCore and its tests also compile on Linux with a Swift 6.2 toolchain
  (`swift test`). The app itself still compiles only in CI.

---

## Series page, chapter list, source search and card titles (0.62.72, build 227)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Which touches count as a tap in the reader: `ReaderTap` in
  `WebtoonScrollSpeed.swift`. The hold direction is
  `WebtoonPreferences.holdInverted`.
- The main button: `SeriesReadingAction` in AnimeCore. Give it the chapters in
  the groups being read (`preferredSequence`), not every version.
- Header colour: `PosterAccent.dominant` and `headerTint(dark:)` (tested for
  contrast), remembered per cover by `App/CoverPalette.swift`.
- `SeriesStatusCard` has a `manage` part for source pages. `LinkedSourcesBar`
  and `MangaSourceLinkControl` stay in it while the card is closed: they own
  the background check and the sheets, so don't put them inside `if open`.
- Chapter rows: `App/ChapterRows.swift`. The list looks up positions and
  indexes once per update; don't search `model.chapters` per row.
- Search over a grid: `.floatingSearch` in `App/FloatingSearchBar.swift`, with
  a `SeriesScrollTitleObserver` in the page's content to fold it. The field is
  a text field (`floating-search-field`), not a system search field.
- Card titles: `SeriesTitlePlacement`. `seriesCardChrome` puts
  `seriesTitleOverlaid` in the environment and the shared card parts follow it,
  so a new card made from them gets both styles. It syncs between devices.

---

## Reader gestures and scroll speed (0.62.71, build 226)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Rules, with unit tests: `WebtoonScrollSpeed.swift` in AnimeCore (levels and
  labels, `WebtoonHoldSpeed`, `WebtoonScrollPace`, `ReaderBackSwipe`). Speeds
  are stored in points per second. Show them only with
  `WebtoonScrollSpeed.label`.
- `App/ReaderGestures.swift`: `ReaderBackPan` fails itself early, because the
  page's scrolling waits for it. `ReaderTouchObserver` sits on the reader's
  root view and never recognizes or blocks anything.
- `WebtoonCanvas.Coordinator.suspended` decides when auto-scroll waits. Don't
  set `model.autoScroll = false` to pause it: that means the person turned it
  off, the chapter changed or ended, or the app was left.
  It checks what covers the page (`covered`) instead of a menu's
  `onAppear`/`onDisappear`, which SwiftUI doesn't call reliably on close.
- While a hold is on, the scroll view's own pan is disabled, so the finger
  sets the speed instead of dragging the page. `endHold` turns it back on.
- The hold speed label has its own observable object. Don't move it into the
  reader's state: that would redraw the reader for every finger movement.

---

## Choose categories when saving; publication status (0.62.70, build 225)

IPA link, CI and phone checks: see BUILD_STATUS.md.

- Every Save button calls `MangaReadingStore.beginSave` and presents what it
  returns with `.seriesSaveSheet($request)` (`App/SeriesSaveFlow.swift`).
  Don't call `save(_:saved:)` from a button. Categories are assigned before
  the series is saved, to every linked source.
- Ask or quick save, and the default categories: `SavedCategoryPreference`
  in AnimeCore, stored under `savedSeries.categoryPreference`.
- Publication status: `PublicationStatus` in AnimeCore (labels) and
  `App/PublicationStatusStyle.swift` (colours, `PublicationStatusLabel`,
  `SourceStatusLine`). Read `.publicationStatus` on a `SourceManga` or
  `MangaBakaSeries`. Never fall back to a source name or a media type.
  The person's own status is `TrackingStatusTone`; keep them apart.
- UI tests that save a series call `app.confirmSave()` after the tap.

---

## Back returns to the page you came from; Comix and NumberFormat (0.62.69, build 224)

IPA link, CI and phone checks: see BUILD_STATUS.md.

Navigation rules (`App/AppRoutes.swift`, `App/BackSwipeNavigation.swift`):

- Every stack is an `AppNavigationStack`. It registers all page routes once
  with `appRoutes()`. Never add `navigationDestination` for a shared route
  on a page; add new routes to `appRoutes()`.
- A button that opens a page uses `@Environment(\.stackNavigator)` and
  `navigator?.open(route)`. It pushes on the stack the button is in: a tab,
  an iPad column or a sheet. A sheet view that reads it outside its own
  `AppNavigationStack` gets the page that presented it, to open a page there
  after closing (see `LinkedSourcesSheet`).
- A page's own button never writes another tab's path, `app.mediaSection`
  or `selectedTab`. `AppNavigationStore` keeps only deliberate tab switches
  (Home's shortcuts, sidebar, My Library entry points).
- A page that can lead to other pages opens through a route, or through
  `PageLink { page } label: { }`. A plain `NavigationLink { page }` is only
  for pages that lead nowhere: in a stack with a path SwiftUI keeps such a
  page above every route opened after it.
- `.task(id:)` runs again whenever a page is returned to. Loads that start
  by clearing their content must first check whether it was already loaded
  for the same key (`loadedKey` in `RelatedMangaBakaView`).
- iPad side by side: a genre or search opened from a series opens in the
  detail column, over the series.
- UI tests: `NavigationContinuityUITests`.

Runtime:

- `number_format_compat.rs`: NumberFormat, DecimalFormat and
  DecimalFormatSymbols, with CLDR data per locale. `shared_gap_compat.rs`:
  the other calls the catalog check found missing in several packages.
- Comix 1.6.71 is pinned beside 1.6.54 (`comix_tests.rs`).
- `debug_unresolved_references` (ignored test, `MANGA_DEBUG_REFS=<file>`)
  prints which of a list of method references the runtime can't resolve.

## Stability and speed: cache-first Explore, MangaFire, Stacks, feed editor (0.62.68, build 223)

IPA link, CI, UI test results and before/after numbers: see BUILD_STATUS.md.

Measuring (no Instruments in the container):

- `Tests/AnimeCompanionUITests/StabilityAndPerformanceUITests.swift`
  holds the 10 tests that reproduce and measure this build's reports.
  Four are XCTest `measure` blocks over five fast swipes, five times:
  `XCTOSSignpostMetric.scrollingAndDecelerationMetric`, `XCTCPUMetric`
  and `XCTMemoryMetric`. Their numbers show in the CI log as
  `measured [...]` lines; simulator numbers compare only with other
  simulator runs. On the iOS 18.5 simulators the scroll metric reports
  only its duration (about 2.6 s, the length of the swipes), not hitch
  time or frame rate, so CPU time and memory are the useful numbers.
  Hitches need Instruments on a phone.
- Fixtures, all owned and offline (`App/PerformancePreview.swift`):
  `--ui-taxonomy-preview` (12 genres, 480 tags with Survival and Time
  Loop), `--ui-stacks-paging` (four overlapping Trending pages, 65 unique
  stacks, a request counter shown in DEBUG as `stacks-repeated-requests`),
  `--ui-seed-feeds` and `--ui-large-feeds` (six feeds), and
  `--ui-large-reading-library` (400 saved series),
  `--ui-persist-explore-cache` (keeps the saved catalog across a
  relaunch).
- To run them: a throwaway branch with `scripts/check-simulator.sh`'s
  `reader` scope narrowed to them (see `claude/uitest-223-baseline` and
  `claude/uitest-223-after`), dispatched with `run_ui_tests=true`. The
  four scrolling tests take 4 to 10 minutes each; with the PolishedDesign
  tests in the same run (about an hour on their own) the job hit its
  150-minute limit, so run those separately.

Cache-first startup:

- `ExploreCache.remembered(...)` (Core): catalogs read or saved this
  session, readable from any thread, so Anime Explore draws its last
  catalog on the first frame. The launch screen loads the current
  season's catalog and `MangaBakaHomeModel.restoreCached`.
- `AnimeShelfPlaceholder` (`App/CatalogPresentation.swift`): card-sized
  placeholders, identifier `explore-shelf-loading-<category>`. A shelf
  never shows a header without cards.
- `MangaBakaClient` (Core): the saved public cache loads lazily on the
  client's executor; responses are written in one batch 1.5 s later and
  on going to the background (`persistCache()`); an ordinary visit falls
  back to the saved copy (up to a day) when the network fails, pull to
  refresh still reports it; `cachedBrowse` and `cachedStacks` read saved
  pages without a request.
- Already cache-first before this build: discovery feeds
  (`DiscoveryFeedCache`), Home's news and season catalog, library
  stores, series details and covers.

MangaFire 1.6.44 (runtime, Rust):

- `Tools/MangaRuntime/src/duration_compat.rs`: `kotlin.time.Duration`'s
  inline-class `-impl` statics the bundled Kotlin may call
  (`getInWholeSeconds/Minutes/Hours/Days/Microseconds`, `toLong`,
  `toInt`, `toDouble`, `plus`, `times`, `div`, `getAbsoluteValue`,
  `isInfinite`, `isFinite`, `toIsoString`, `hashCode`, `equals`). A
  Duration is whole milliseconds in a long; `Long.MAX_VALUE` and
  `MIN_VALUE` are the infinities. Installed from `lib.rs`.
- `http_query_compat.rs`: `HttpUrl.encodedQuery()` returns null when the
  URL has no `?` (it returned ""). MangaFire signs `path + "?" + query`
  only when the query is non-null, so details and chapters were signed
  wrong.
- `runtimeSince` in `App/MangaCatalogCheck.swift` is 223: the runtime
  changed, so the catalog check checks earlier failures again.
- `mangafire_tests::v1_6_44`: the whole reading flow (popular, search,
  details, encrypted chapter list, pages) against owned fixtures in
  `Tests/MangaRuntimeTests/OwnedFixtures/mangafire-v2-*` with a scripted
  browser that posts synthetic keys. The pinned APK and its SHA are in
  `test-support/pinned-apks`, `scripts/test-manga-runtime.sh` and
  `support/compatibility-fixtures.json`.

Titles per row: `SeriesGridSizeMenu`'s label is one line at its own
width (`.lineLimit(1).fixedSize(horizontal: true, vertical: false)`), so
"Auto" never wraps on any page that uses it.

Stacks paging (`Sources/AnimeCore/MangaBakaStackPaging.swift`, tests in
`MangaBakaStackPagingTests`):

- `MangaBakaStackPaging`: one request at a time (`Ticket` with a
  generation), each page once, each stack once, in server order. A
  refresh or a list switch starts a new generation, so late answers are
  dropped. The end comes from the server (`hasNext`, `received`, the
  count before content filtering), after three pages with nothing new, or
  at page 500.
- `MangaBakaPage.received` keeps the server's count through `keeping`.
- `Error.isCancellation` (CancellationError, URLError.cancelled): never
  shown as an error.
- `MangaBakaStacksView`: draws the saved first page, keeps its pages when
  you come back (`loadedKey`), and its footer loads only when
  `paging.canLoadMore`.

Feed editor (`App/DiscoveryFeedEditor.swift`,
`App/DiscoveryFeedEditorPresenter.swift`):

- `DiscoveryFeedEditorRequest` (`.new(query, home:, explore:)`,
  `.edit(feed)`) and `.discoveryFeedEditor($request)`: the only way to
  open the editor. Used by the manager, pin pickers, Save as feed,
  Customize Home and Explore, the feed page and a feed's menu.
- Filters push inside the editor's stack:
  `MangaBakaFilterSheet(query:embedded: true)` applies each change to
  the draft at once and has Done (`discovery-filters-apply`) instead of
  Cancel and Show results. As a sheet (Discovery) it is unchanged.
- `hasChanges` compares the draft and pins with what the editor opened
  with: Cancel asks (`discovery-feed-cancel`), and
  `interactiveDismissDisabled` stops a swipe down.
- The manager's empty state: one action per List row
  (`discovery-feeds-build`, Open Discovery).
- The reported close on Tags did not happen on the iOS 18.5 simulators
  before the fix either (the baseline test got past Tags on both
  devices), so the fix removes the likely causes rather than a
  reproduced one: the filter sheet presented from inside the editor
  sheet, a List row with two actions, and several presenters. If it
  still closes on the phone (iOS 26, which uses the UIKit tab bar), look
  at `CompanionNativeTabs` (`App/CompanionDock.swift`): it reassigns
  every tab's `rootView` when the `CompanionTabEnvironment` stamp
  changes, and the stamp includes `animeBrowseViewportHeight` from the
  root GeometryReader (`App/AnimeCompanionApp.swift`), which the
  keyboard in the tag search can change. Not changed in this build.

Scrolling (feeds and stacks):

- `MangaBakaCatalogDetails.shared` (in `App/MangaBakaStore.swift`)
  holds the catalog records for slim series, changed once per batch.
  `MangaBakaStore.complete` reads it; cards and lists that show details
  observe it (`@ObservedObject private var details`). Before, each batch
  republished the whole store.
- `DiscoveryFeedLoader.slot(id)`: a per-feed `ObservableObject`.
  `DiscoveryFeedSection` and `DiscoveryFeedView` observe their slot only.
  `states` is no longer published.
- `DiscoveryFeedLibrary.make` returns its last answer while the
  library's IDs and titles are unchanged.
- `StackCollage` draws with `.drawingGroup()`.

Tests:

- UI tests that look at a sheet must scope their queries to it: the
  screen under a sheet stays in the accessibility hierarchy (on iPad
  it's visible), so `app.searchFields.firstMatch`, a "Back" button or a
  tag's name can match the page behind. The manager's "Try one" examples
  show a Survival chip, and Discovery has its own search field.
- `TabResponsivenessTests` calls `persistCache()` before it starts a
  second `MangaBakaClient` on the same folder: writes are batched now.
- PolishedDesign (from build 222) still fails on both simulators, for
  test reasons found in the after run:
  - cinematic details: `app.staticTexts["detail-title"]` matches more
    than one element; use `.firstMatch`.
  - airing details: the cinematic hero shows only the digits (now
    `detail-countdown-digits`); the "In 2d 4h" badge (`detail-countdown`,
    `DetailComponents.swift`) isn't on that screen. Read the digits, or
    rename them back.
  - featured and shelf genres: after coming back from a genre page,
    `explore-shelf-trending` isn't found. The test also runs 18 to 40
    minutes because `contentSurface` checks about 50 screens one by one
    (about 1.5 s each) on every scroll step.

Still open (not from this build): in the iPad sidebar layout with the
Home tab shown, Explore's floating search button does nothing and My
Library has no navigation bar (see build 222).

## One design for series cards, layouts, covers and Stacks (0.62.67, build 222)

IPA link, CI and UI test results: see BUILD_STATUS.md.

Layouts and cards:

- Core, `Sources/AnimeCore/SeriesCollectionLayout.swift` (tests in
  `SeriesCollectionLayoutTests`):
  - `SeriesCollection`: one case per page (`libraryAll`, `libraryAnime`,
    `libraryReading`, `saved`, `animeBrowse`, `mangaDiscovery`, `feeds`,
    `sources`, `search`, `stacks`) with its `layoutKey` and
    `columnsKey(regular:)`. `migrate` copies the older keys once.
    `syncedKeys` (layouts) are in `DeviceSyncPreferences.keys`.
  - `SeriesGridLayout`: `choices(width:)` (2 up to what fits, 64 pt
    covers, 150 pt at accessibility sizes, at most 10), `columns`,
    `automatic`, `cardWidth`, `pinched`.
  - `SeriesCardDetail.forWidth` (compact under 96 pt, standard under
    140, full) and `SeriesCardMetrics`.
- App, `App/LibraryGrid.swift`: `SeriesLayoutChoice`,
  `SeriesGridDensity`, `SeriesGrid` (sets `libraryCardWidth`, pinch),
  `SeriesList`, `SeriesLayoutPicker`, `SeriesGridSizeMenu`,
  `SeriesLayoutControl`, `SeriesControlsRow`, `SeriesCardCover`,
  `SeriesCardInfo`, `SeriesCardChips`, `SeriesTagRow`/`SeriesTagChip`,
  `.seriesCardChrome()`, `SeriesListRow`, `SeriesRowContent`,
  `SeriesListPosterWidth`. `App/SeriesCards.swift` holds the shared
  MangaBaka and source cards and rows (`MangaBakaListRow` takes a
  stack's `note` and `rank`).
- Identifiers: `<page>-layout` is the segmented Grid/List control
  (`segmentedControls[...]`, buttons "Grid" and "List"),
  `<page>-columns` the per-row button, `<page>-column-option-N` its
  choices (0 is Automatic). UI tests use `chooseLayout`, `showsLayout`
  and `chooseColumns` in `NavigationTestSupport.swift`.
- Swift gotcha met here: a plain `private var x = SomeDynamicProperty()`
  (not a property wrapper) makes the memberwise initializer
  file-private. Views built from another file need an explicit `init`.

Cover viewer (`App/AnimeImageViewer.swift`):

- `AnimeImagePreview` holds a web `url` with an optional `thumbnail`, or
  a `sourceCover` (`AnimeImagePreview.cover(of:)`), loaded through
  `MangaImagePipeline.covers` and `SourceCoverStore`.
  `seriesCovers(mangaBaka:sources:)` builds a linked series' gallery.
- `AnimeImageViewer(preview:gallery:)` draws a remembered copy first
  (`ArtworkPipeline.rememberedLargest`), then the full size;
  `.placeholderOnly` shows "Full size unavailable · Retry".
- Paging is the viewer's own pager (an offset `HStack` and one
  `DragGesture` that decides sideways, pull-down or neither from the
  first movement), not `TabView(.page)`: on iOS 18 a drag gesture inside
  a page TabView blocks its paging. `ZoomableAnimeArtwork` reports
  `zoomed`; while zoomed, drags pan the picture.
- Wired into `MangaTitleDetailView` (`manga-series-cover`),
  `MangaBakaDetailView` (`mangabaka-series-cover`) and the AniList pages
  that already used the viewer.

Genre shortcuts: `AppNavigationStore.openGenre` clears Explore's path
without animation, then appends the genre route 80 ms later. Replacing
the path in one step left the old top page (Explore search) on screen
over the genre page on iOS 18.

UI tests (results in BUILD_STATUS.md):

- A plain launch on a fresh simulator opens first-run setup; any `--ui-`
  flag skips it (`DiscoveryNavigationTests` passes `--ui-live-catalog`,
  a flag nothing else reads).
- iPad: the sidebar folds away once a page opens, and the top tab
  buttons report no selection, so tests can't read the selected tab
  there. `IPadLayoutTests` skip on iPhone (portrait-only app).
- Still to fix (tests, not app): PolishedDesign's featured-genres,
  airing-details and cinematic-details tests; see BUILD_STATUS.md.

Saved series and Explore:

- `LibrarySection` (`all`, `anime`, `written`, `saved`;
  `library.mediaSection`) in `App/MangaBakaExploreView.swift`. Saved is
  `MangaHubView(destination: .saved, inLibrary: true)`.
  `AppNavigationStore.openSavedSeries()` opens it from anywhere.
- `MangaReadingTiles`: "Your sources" (`explore-reading-sources`,
  `explore-reading-search`) and `explore-open-saved-library`.

Stacks:

- Core, `Sources/AnimeCore/MangaBakaStacks.swift` (tests in
  `MangaBakaStacksTests`): `MangaBakaStackShelf`, `MangaBakaStack`
  (lenient decoding; a malformed cover drops that cover),
  `MangaBakaStackDetail` (merged and deleted entries are counted as
  unavailable; ranked, de-duplicated), `MangaBakaSavedStacks`
  (`mangabaka.stacks.saved.v1`, up to 300, synced).
- `MangaBakaClient.stacksURL`, `stacks(...)` and `stack(id:)` use the
  public routes: `/v2/stacks?featured=true`, `/v2/stacks/search` with
  `sort_by`, `/v2/stacks/{id}` and `/v2/series/{id}/stacks`. A 404 means
  private, draft or deleted.
- `ExploreCatalogRow.stacks` sits after Your sources in the reading
  catalog (classic Manga Explore). The unified designs link to Stacks
  from their ⋯ menu.
- App, `App/MangaBakaStacksViews.swift`: routes, `StackCollage`,
  `MangaBakaStackCard`, `MangaBakaStackRow`, `MangaBakaStacksShelf`,
  `MangaBakaStacksView`, `MangaBakaStackView`, `MangaBakaSeriesStacks`.
- Fixtures: `LibraryCustomizationPreview.stacks` (stacks 901 to 903;
  `--ui-stacks-failure` answers 503). UI tests in
  `MangaBakaStacksUITests`.

## Discovery feeds and the chapter list toolbar (0.62.66, build 221)

IPA link, CI and UI test results: see BUILD_STATUS.md.

Discovery feeds, Core (`Sources/AnimeCore/DiscoveryFeeds.swift`, tests in
`DiscoveryFeedTests`):

- `DiscoveryFeedQuery` wraps the Discovery page's own `MangaBakaQuery`
  (genres, tags, exclusions, format, status, publisher, text, sort), so
  feeds use the same filters and API as Discovery. `suggestedName` and
  `chips` come from it.
- `DiscoveryFeed`: name, `symbol` (from `DiscoveryFeed.symbols`),
  `DiscoveryFeedAccent` (named, so feeds suit every theme), query,
  `DiscoveryFeedStyle` (carousel, grid, featured, compact), favorite,
  `excludeLibrary`. `DiscoveryFeed.examples(...)` gives the Try one feeds
  (Hidden Gems and Recently Released Manhwa always; Power & Progression
  and Dark Fantasy when the taxonomy has their tags).
- `DiscoveryFeeds` (UserDefaults `discovery.feeds.v1`, up to 40):
  add, update, remove, duplicate, setFavorite, move (favorites first in
  `arranged`).
- Pins aren't stored on the feed. They're entries in the existing
  layouts, so the existing customization screens place, hide and order
  them:
  - Home: `HomePreferences.slots` (`HomeSlot.section` /
    `HomeSlot.feed`), with `pinFeed` (after Reading), `unpinFeed`,
    `visibleSlots(feeds:)` and `moveSlots`. Old saved orders decode
    unchanged.
  - Explore: `ExploreRow.feed(UUID)` on the surfaces that accept feeds
    (`ExploreSurface.feedSurfaces`: Manga and both mixed designs).
    `DiscoveryFeedPins.setExplore` writes every one of those surfaces, so
    a pin follows the chosen Explore design.
  - Rows for deleted feeds are skipped (`visible(feeds:)`).
- `DiscoveryFeedResults`: `staleAfter` is 30 minutes, `previewLimit` is
  18. `visible(...)` applies the content settings and de-duplicates. With
  `excludeLibrary` it also leaves out the `DiscoveryLibrary`: MangaBaka
  IDs from saved series' links and the MangaBaka list, plus title keys
  for unlinked saves.
- `DiscoveryFeedCache`: one JSON file per feed under Caches/DiscoveryFeeds
  (2 MB cap). It isn't backed up; the feeds themselves are.
  `DiscoveryFeedQuery.signature` leaves the date out, so "recently
  released" feeds keep their cache from one day to the next.
- `DeviceSyncPreferences.keys` gains `discovery.feeds.v1`,
  `chapters.preferences.v1` and `episodes.newestFirst.v1` (backups and
  device sync).

Discovery feeds, App:

- `App/DiscoveryFeedStore.swift`: routes, `DiscoveryFeedPins`,
  `DiscoveryFeedActions` (save, update, delete, duplicate: one way for
  every screen) and `DiscoveryFeedLoader.shared`.
  - The loader shows the cached snapshot at once and refreshes it when
    stale or when asked. One task runs per feed and signature; a changed
    query cancels the old one. It loads 30 results.
  - `MangaBakaClient.feedPage` returns the items and the raw data for
    the cache.
  - `DiscoveryFeedLibrary.make` builds the library to exclude.
- `App/DiscoveryFeedViews.swift`:
  - `DiscoveryFeedSection`: the four styles, with the chips, the icon and
    View all. The featured style uses `DiscoveryFeedCollage`.
  - `DiscoveryFeedView`: the full feed, paged with
    `AutomaticPageFooter`, pull to refresh, and the cached results plus
    a notice when a refresh fails.
  - `DiscoveryFeedMenu`: the touch-and-hold items. Hosts that have their
    own context menu (Home widgets, Explore rows) pass `hostMenu: true`
    and include `DiscoveryFeedMenu` in their menu, because SwiftUI only
    shows the innermost context menu.
- `App/DiscoveryFeedEditor.swift`: the editor with a live preview (it
  loads the draft's query through the same loader). It is opened by
  Save as feed (`MangaBakaBrowseView`, `discovery-save-feed` and
  `discovery-save-feed-inline`), New feed, Edit feed and the
  Home/Explore pickers (`pinHome` and `pinExplore` set the starting
  pins).
- `App/DiscoveryFeedManager.swift`:
  - `DiscoveryFeedManagerView` (Favorites and the rest, reorder, swipe
    and context actions, Try one).
  - `DiscoveryFeedShortcuts` (the row at the top of Manga Explore).
  - `DiscoveryFeedPinPicker(place:)` (from Customize Home and Customize
    Explore).
  - `DiscoveryFeedStylePicker`.
- Home: `HomeWidgetFrame` and `HomeWidgetDropDelegate` work on
  `HomeSlot`. A feed's identifiers are "home-hide-feed-<name>",
  "home-drag-feed-<name>" and "home-options-feed-<name>".
  `HomeCustomizationView` lists slots, and `HomeWidgetPicker` has a
  Discovery feeds section. Pull to refresh reloads pinned feeds.
- Explore: the ⋯ menu opens `DiscoveryFeedManagerRoute` in classic Manga
  Explore and in `UnifiedExploreView` (the other designs).
  `ExploreCustomizationView` adds "Add a discovery feed" and feed rows. `ExploreRows` renders `.feed` rows, and
  `UnifiedExploreView`'s pull to refresh reloads the surface's pinned
  feeds.
- Hosted feeds keep their own "discovery-feed-<name>" identifier. Hosts
  use `accessibilityIdentifier(ifPresent:)` and only set theirs on
  non-feed rows.

Chapter list, Core (`Sources/AnimeCore/ChapterListOptions.swift`, tests
in `ChapterListTests`):

- `ChapterListOptions`: sort (`ChapterSortKey`: number, source, uploaded,
  name), descending, read filter, bookmarked and downloaded (tri-state),
  group mode (filter or priority), hidden groups, group priority.
  `activeFilterCount` counts priority mode as a filter. `general` drops
  the per-series group choices, and `withoutFilters` keeps the sort.
- `ChapterList.arrange` filters, then folds by group priority, then
  sorts. It returns the chapters, the alternates for each shown chapter
  and the total. In priority mode each chapter number shows once, from
  the best-ranked group that has it; chapters without a number aren't
  folded. Chapters without a group count as `ChapterList.noGroup`.
- `ChapterListPreferences` (`chapters.preferences.v1`): defaults plus
  per-series options keyed by `MangaTitleReference.id`, the 600 most
  recently changed. `applyEverywhere` replaces every series' general
  options and keeps their group choices. The legacy
  `manga.chaptersNewestFirst` switch becomes the default direction until
  something is saved.
- `EpisodeOrderPreferences` (`episodes.newestFirst.v1`, in
  `AnimeEpisodeFilter.swift`) lists the anime IDs that run newest first
  (500 most recent).

Chapter list, App:

- `App/ChapterListControls.swift`:
  - `StickyListHeader` pins a header while its list scrolls. It offsets
    the header inside an overlay `GeometryReader`, measured in the
    `StickyListSpace.name` coordinate space. `.stickyListSpace()` names
    that space on a container that starts below the navigation bar.
    It's applied in `MangaTitleDetailView` (on the ScrollView),
    `MangaBakaDetailView` and `AnimeDetailView` (after
    `ignoresSafeArea`, so the space starts where the visible area does).
  - `ChapterListToolbar`: the counts, search, the direction arrow and
    filters. It's opaque once stuck.
  - `ChapterListOptionsSheet`: the Filter and Sort tabs, groups,
    defaults and reset.
- `MangaTitleDetailView`:
  - `chapterSection` uses the toolbar and the sheet.
  - `readingSequence(for:)` gives the reader the source order with
    hidden groups removed and priority folding applied, so next and
    previous follow the list.
  - `jump(to:)` sets `filtersPaused` instead of changing saved filters.
  - Chapter rows have a "+N" versions menu (`manga-chapter-versions`).
  - Novels from sources use this page, so they get all of it.
- `AnimeEpisodesSection`: the same toolbar, `EpisodeListOptionsSheet`,
  and the order remembered per anime. Search now opens from the
  toolbar (`chapter-search-button`, then `anime-episode-search`).
- There are no manga chapter downloads, so the Downloaded filter is
  shown disabled with a footer. `ChapterList.arrange` takes a
  `downloaded` set for when they exist.

Tests and fixtures:

- `--ui-chapter-groups-preview`: the preview source's titles get 127
  chapters from three groups (Harbor Scans 1 to 60, Tide Team 1 to 40
  and 50 to 60, Lantern TL 30 to 45), newest first like a real source.
- `--ui-fresh-feeds-and-chapters` (DEBUG, in `FirstRunSetup.prepare`)
  clears feeds, chapter and episode settings and the Home layout.
- `ChapterListToolbarUITests`:
  - The arrow, priority mode ("60 shown" and the versions pill), the
    sticky bar below the navigation bar after scrolling, hiding a group
    ("111 shown"), settings after a relaunch, and Reset.
  - The Sort tab (A to Z, Z to A) and search.
- `DiscoveryFeedsUITests`:
  - Save as feed from Discovery with a name, a style and both pins.
    Then the feed on Explore and Home, View all, Home customization's
    feed controls, and the feed still there after a relaunch.
  - The manager's Try one, Duplicate, and opening a feed.
- `ChapterListToolbarUITests.testEpisodeToolbarFlipsSearchesAndRemembersOrder`:
  the episode list's arrow, search, options sheet, and the order kept for
  that anime after a relaunch.
- Two things the second UI run found:
  - `AnimeEpisodesSection` tagged the whole section `anime-episodes`
    without `.accessibilityElement(children: .contain)`. That tag replaced
    the search field's own (and the rows'), so `anime-episode-search`
    couldn't be found. It's a container now, like `discovery-feeds-empty`.
    Put `.contain` before any tag on a container.
  - The feed editor starts with the name suggested from the filters, with
    a Clear name button, so the test clears it before typing. The display
    styles are a lazy grid that only exists once scrolled near, so the
    test scrolls in short drags until a style is on screen.
- And the third:
  - A Home widget's drag handle (`home-drag-…`) is an image with a label,
    not a button; query it with `descendants(matching: .any)`.
  - `revealInContent` asks `contentSurface` first, which checks about 40
    screen titles. On Home that cost about a minute a step, so the feed
    test took 12 minutes and the iPad job ran out of time. The feed test
    now drags `home-dashboard` and `explore-scroll` directly.
- And the fourth: on iPad a pushed page's navigation bar also holds Show
  Sidebar (`ToggleSidebar`), and `navigationBars.buttons.firstMatch` can
  be that instead of Back. The feed test goes back through the page's own
  bar, skipping `ToggleSidebar`.
- And the fifth, on iPad (iOS 26 simulator, portrait): going from Manga
  Explore back to Home with the top tab bar's Home left the sidebar
  showing "Hide Sidebar" at x = −100, and Home's navigation bar (with
  `home-actions`) wasn't in the accessibility tree for 15 seconds. That's
  the app's iPad shell, not the feeds; it's worth a look on a real iPad.
  The feed test now relaunches to reach Home instead of switching tabs.
- Containers tagged `home-widget-…` (every Home widget but feeds) give
  that tag to all their children, as the iPad tree shows. Feeds have no
  frame tag, so their controls keep `home-hide-feed-…` and the rest.
- `--ui-classic-explore` (DEBUG, in `AppStore`): with
  `--ui-reset-content-preferences` and `--ui-unified-preview`, Explore
  starts in the classic design instead of discover. The feed tests use it
  with `openMangaExplore()`.
- Older tests that were already stale before this build. The first one
  failed at the tabs step on both devices in this build's first UI run;
  it wasn't changed beyond the line noted below and was left out of the
  later runs:
  - `LibraryDetailImprovementsUITests.testInlineTrackingTabsToolbarEditingPlaybackAndSwipeBack`
    looks for `segmentedControls["anime-detail-tabs"]`. Since early
    December that's a row of buttons (an Other element), and the tabs are
    "Episodes", "More Info" and "Similar" unless the style is classic. The
    line about episode search now taps `chapter-search-button` first.
  - `UnifiedExploreUITests.chooseDesign` taps `explore-designs` and
    `media-section-written`. Neither exists any more: the design is
    chosen in Settings → Appearance & layout → Explore settings → Explore
    design, and classic Explore switches catalogs with
    `explore-media-switch` (see `openMangaExplore()`).
- UI runs use the throwaway branch `claude/discovery-feeds-uitest` (other
  UI jobs off, the reader scope narrowed to these tests, the reader job's
  limit raised to 150 minutes), and `claude/discovery-feeds-uitest2` for
  the last run. Both can be deleted.

## Search all sources, series migration and the in-app browser (0.62.65, build 220)

IPA link, CI and UI test results: see BUILD_STATUS.md.

Core (`Sources/AnimeCore/MangaMigration.swift`, tests in
`MangaMigrationTests`):

- `MangaMigration.transfer(from:to:)` says what carries over to a new
  chapter list: read chapters and bookmarks matched by chapter number,
  where the person was, and whether the numbering is compatible
  (`MangaChapterNumbering.compatible` on the old list's whole numbers, or
  most known positions when the old list was never loaded, as after an
  import). `needsReview` when chapters are missing or none are listed.
- `MangaMigration.rank(_:for:)` ranks candidates with `SeriesMatcher`
  (covers off; the views add cover hashes once both covers are cached).
- `MangaReadingState.migrate(from:to:chapters:mode:preferNew:now:)` is
  all-or-nothing (works on a copy). It never deletes the old record:
  replace swaps the old ID for the new one in its linked group and leaves
  the old record unsaved with its positions; link adds the new source to
  the group (16-member limit checked first). Positions are only added.

App:

- `MangaReadingStore.migrate` returns the result and a
  `MangaMigrationSnapshot` (records and groups before); `restore(_:)`
  puts them back.
- `SeriesMigrator` (`App/SeriesMigration.swift`) applies a move: reading
  state, then categories (`SavedCategoryStore.merge`, remembering what
  was added) and, for replace, MangaBaka links (`setSource`, copying the
  automatic-progress consent to the new key, since
  `MangaProgressPolicy.consentKey` includes the title ID). `undo` reverses
  one or a batch (newest first).
- `MigrationBookCache` shares quiet chapter loads (10 minutes, keyed by
  title and search revision) between search results, Compare and the
  migration page. Quiet loads never open a website check.
- `SeriesSourceHealth` is only what's on the phone (not installed, turned
  off, removed, no chapters, quiet for 6+ months while "ongoing") or what
  the person's check found (failed, needs verification). It's shown,
  never acted on.
- `SeriesMigrationView` + `SeriesMigrationModel`
  (`App/SeriesMigrationView.swift`): choose, review, applying, done.
  Searches run one series at a time through `InstalledMangaSearchModel`
  (same search as everywhere else), excluding the series' own sources.
  `finished` tells a series page where its series went.
- `MigrationCompareView` (`App/SeriesMigrationCompare.swift`) is
  `MangaMigrationRoute(from:to:)`, registered in `MangaReadingNavigation`.
  `MangaSearchRoute` gained `origin`; with it, `InstalledMangaSearchView`
  puts each source's closest title first with a tag and chapter count,
  and its posters open the comparison.
- `SeriesWebBrowser` / `SeriesWebPage` (`App/SeriesWebBrowser.swift`): a
  sheet (`.seriesWebBrowser($page)`) with its own stack, so the series
  stack is untouched. Source pages use the source's website profile
  (`MangaWebsiteProfiles`) and saved cookies, and the same HTTPS-only
  policy as `MangaWebsiteBrowser` (now internal, not private). MangaBaka
  pages use their own profile.
- `MangaTitleDetailView`: `sourceMenu` (header chip) and `sourceActions`
  (also under ⋯ → Source). `MangaBakaDetailView`: ⋯ → Web and Reading
  source. `SavedSeriesLibraryView`: grid menu, context menu and selection
  bar ⋯ open the migration page.

Tests:

- `SeriesMigrationUITests` with `--ui-migration-preview`, which gives the
  owned preview package a second source, Harbor Mirror
  (`preview-mirror`, home `https://example.org`), returning the same
  titles. Covers migrating from a series page (the page follows), search
  all sources → compare → link → undo, the in-app browser's controls and
  Done, and bulk migration from Saved series with Undo migration.
- UI runs used the throwaway branches `claude/series-migration-uitest`,
  `claude/reader-baseline-uitest` (three reader tests on main, for
  comparison) and `claude/reader-fix-uitest`, each with the other UI jobs
  off and the reader scope narrowed. They can be deleted.
- Two reader test problems found on iPad and iPhone and fixed (the 3
  tests then passed on both, run 49969312267):
  - `manga-library-link-control` (the MangaBaka panel on a series page)
    had an identifier without `.contain`, which hid "Link to MangaBaka"
    (`manga-link-to-library`).
  - The failed-page fixture (`--ui-webtoon-failed-page`) fails one page
    once. On both devices a quiet bytes-only prefetch reached that page
    first and used up the failure, so no Retry button appeared. Quiet loads of that
    page (`MangaRuntime.quietSourceLoad`) now always fail without using it
    up; the first load on screen fails once.

## MangaBaka: linked versus tracked, list check, source navigation (0.62.64, build 219)

IPA link, CI and UI test results: see BUILD_STATUS.md.

Linked versus tracked (the model):

- `Sources/AnimeCore/MangaBakaTracking.swift`: `MangaBakaReadingList`
  (account id, checked date, series id → state and chapter),
  `MangaBakaTrackingState` (local, otherAccount, unchecked, notInList,
  tracked), `MangaBakaSyncRecord`/`MangaBakaSyncLog` (last chapter sync per
  link: pending, synced, failed), `MangaBakaTrackingCheck` (saved entries
  against the list; what an add sends), `MangaBakaAddOutcome` and
  `MangaBakaRunProblem` (sign-in, offline, busy: stops a run). Tests in
  `MangaBakaTrackingTests`.
- A `MangaSourceLink` is metadata only. Never treat a link as tracked; ask
  `MangaBakaStore.trackingState(_:)` / `tracking(memberIDs:byTitle:)`.
- `MangaBakaStore` keeps `readingList` per account in
  `Application Support/MangaBakaPrivate/<account>.list.json` and the sync
  log in `progress-sync.json` (removed with the account and on app reset;
  previews keep them in memory). `checkReadingList()` pages through
  `/v1/my/library` without touching the list on screen;
  `checkReadingListIfStale()` runs when Saved series appears (6 hours).
  A complete All-states library load replaces the list; `loadEntry`,
  `save`, `remove`, `progressEntry` and progress updates keep a checked
  list current (an unchecked list stays unchecked).
  `addToReadingList` reads the entry first and leaves an existing one
  alone, then POSTs status plus local chapter (no rating or note).
  `advanceChapterProgress` writes the sync log.

UI:

- `SeriesBadge(sources:tracking:syncFailed:)`: stack count, mint link for
  linked only, status symbol in `TrackingStatusTone` colour for tracked,
  orange mark for a failed sync; always on a dark capsule (`colorScheme`
  dark). `SeriesTracking` and `SeriesTrackingLine` in
  `SavedSeriesComponents.swift`; words in `SeriesTrackingText`.
- `MangaBakaTrackingCheckView` (sheet from Saved series' grid menu and its
  notice): check, select, status choice, private toggle, per-row preview,
  confirmation, sequential add with Stop, waits once when MangaBaka asks to
  slow down, stops on sign-in/offline, Try again.
- `SeriesStatusCard` on `MangaTitleDetailView` and on the MangaBaka page's
  Read tab of a linked series.
- Saved series filters `tracked` and `notInList` (raw values are stored in
  `savedSeries.filter`; the old values are kept).

Navigation (root cause of "Open in [source] reopens MangaBaka"):

- In a `NavigationStack(path:)` a page opened by a view-destination
  `NavigationLink { View }` stays above every route appended later. Saved
  series opened the MangaBaka page that way, so Open [source] page (a
  route) went underneath.
- Every manga page now opens through a route: `MangaTitleRoute`,
  `LinkedSeriesRoute`, `LinkedMangaRoute`, `MangaSearchRoute` and the new
  `MangaSourceBrowseRoute`, plus `SavedSeriesLink` for saved cards.
  `AppNavigationStack` registers them on every stack, sheets included
  (`mangaReadingNavigation()`); the duplicate registrations were removed.
  Don't add view-destination links to manga pages.

Tests:

- `MangaBakaTrackingUITests` (preview flag `--ui-tracking-preview` with
  `--ui-customization-preview` and `--ui-webtoon-preview`):
  `MangaTrackingPreview` saves and links three Glass House titles (73
  Reading, 75 Completed, 76 not in the list) and the preview transport
  accepts adds in memory. Covers the indicators and filter, the check and
  add, and Back order after Open [source] page.
- `ExplorePresentationUITests`: the dub link is scrolled to before the
  check, and the filter chips are scrolled to Airing status on iPhone
  (checked by frame: `isHittable` fails the test for an element past the
  screen edge).
- UI runs for this build used the throwaway branch
  `claude/mangabaka-tracking-uitest` (other UI jobs off, the reader scope
  in `scripts/check-simulator.sh` narrowed). It can be deleted.

Accessibility identifiers:

- An `.accessibilityIdentifier` on a stack (with a background or panel)
  replaces the identifiers of everything inside it. That hid the dub
  schedule link in the anime Information panel ("detail-information") and
  every control in the manga page's action block ("manga-primary-actions"),
  Status included. They now use `.accessibilityElement(children: .contain)`
  before the identifier; do the same for any new container identifier.
  Rows that read as one element (`.combine`) must not hold a button.

## Status colours, Explore badges and the dub filter (0.62.63, build 218)

[Unsigned IPA for build 218](https://github.com/goon-123/AnimeCompanion/actions/runs/49805057312/artifacts/17007245759)

CI on main passed (Core 838 tests, 0 failures). UI tests for this build
are in `ExplorePresentationUITests`; they were run on the throwaway branch
`claude/explore-consistency-uitest` (reader job scoped to that class), which
can be deleted. See BUILD_STATUS.md for the results.

Status palette:

- `TrackingStatusTone` (AnimeCore, `TrackingStatusTone.swift`) maps
  `LibraryStatus`, MangaBaka states and `CombinedLibraryStatus` to active,
  repeating, planned, paused, completed, dropped and untracked. Tests in
  `TrackingStatusToneTests`.
- `App/TrackingStatusStyle.swift` is the only place status colours and
  icons are defined: `StatusPalette` (yellow, green, red, orange, blue;
  light-mode shades checked for at least 4.5:1 contrast on white, system
  colours in dark mode), `TrackingStatusBadge`, `AnimeListStatusBadge`,
  `TrackingStatusDot` and the `showsListStatus` environment value.
- `DiscoveryLibraryBadge` (Explore, search, featured, Top 10, related)
  draws `TrackingStatusBadge`; the label keeps its
  `{prefix}-library-{id}` identifier as static text for the UI tests.
  `AiringCatchUpState.color` uses the palette's green and yellow.
- Library cards show `AnimeListStatusBadge` when `showsListStatus` is set:
  `LibraryView` when no status is selected, `CombinedLibraryView` for
  `.all`. `CompanionFilterChip` takes an optional `tone` (dot) and shares
  `CompanionFilterChipLabel` with See all's menu chips; Library's status
  tabs now use it.
- Details: `AnimeWatchlistStrip`, `CinematicAnimeHero` and
  `ProgressControl` colour the status; MangaBaka details, library rows and
  tiles colour the reading state.

Badges:

- The `posterArtworkBadgesEnabled` environment key is gone (Explore,
  unified Explore, `DiscoveryBrowseView` and Home turned badges off with
  it). Views that must stay clean pass `badgeStyle: .none` explicitly, as
  Home's progress cards, schedule rows and Airing Now already did.
- `DiscoveryPosterSummary` is gone; `AnimeCard` and Top 10 show the poster
  badges and `DiscoveryLibraryBadge` instead.
- New `AnimePosterBadgeStyle.tile`: standard badges, compact below
  `LibraryCard.isCompact` width. Used by `LibraryAnimeTile`,
  `DiscoveryAnimeTile` and `ExploreStoryCard` in grids; shelves and list
  rows stay `.compact`, as `LibraryAnimeRow` is.
- `RelatedAnimeCard` shows `DiscoveryLibraryBadge`;
  `RelatedSeriesShelf` adds `statusHeight` when signed in.

Dub filter:

- `DubFilterHeaderButton` (classic header with glass, unified header
  without) has the `explore-dub-filter-toolbar` identifier, so
  `openExploreControl` taps it directly. The classic ⋯ menu adds Dub
  filters, Browse seasons and Display options for anime (those sheets
  already existed in `ExploreView` but nothing opened them).
- `ActiveDubFiltersBar` (`explore-active-dub-filters`, Clear:
  `explore-clear-dub-filters`) shows in classic Explore's notices (an
  active filter now counts as a notice, so the spotlight doesn't run under
  the header) and replaces unified Explore's bordered notice.
- UI test: `ExplorePresentationUITests.testExploreHeaderDubFilterShowsWhatIsActiveAndClears`.

Not changed: the all-catalog search (`UnifiedExploreSearchView`) doesn't
apply the dub filter, so a typed search finds every title; "Browse anime"
from it does. The filter sheet's footer now says where it applies.

## Touch and hold, selection and duplicate matching (0.62.62, build 217)

[Unsigned IPA for build 217](https://github.com/goon-123/AnimeCompanion/actions/runs/49720038970/artifacts/16965275624)

Crash:

- Touch and hold on a saved series crashed every time. Reproduced on the
  216 code in the simulator; the crashing thread was
  `EnvironmentObject.error()` ← `MangaCover.key.getter` ←
  `MangaCover.body`: the `contextMenu(menuItems:preview:)` preview is hosted
  by UIKit outside the grid's view tree, so `@EnvironmentObject
  MangaExtensionStore` was missing. (The crash watcher now prints the
  crashing thread's frames to the job log.)
  `SavedSeriesLibraryView.cell` now uses `SavedSeriesPreview`
  (`SavedSeriesComponents.swift`): fixed 232 × 348 cover, no
  `GeometryReader`, given `.environmentObject(extensions)` and
  `keepsArtwork` explicitly. `MangaCover` guards a zero or non-finite
  display scale and size (`pixelScale`, `pixelWidth` clamped to 4000).
- `WebtoonReaderUITests.testSavedSeriesTouchAndHoldShowsItsActionsAndSelects`
  (reader scope) saves a title, touches and holds it, checks the app stays
  in the foreground, uses Select series and the floating bar, then opens
  Link with another series.

Reader UI tests: on the Intel simulators, `openFirstTitle` (used by the
other `WebtoonReaderUITests`) timed out waiting for `manga-read`, which
only appears once the preview chapters load. The new test saves from the
title header (`manga-save-title`) and doesn't depend on it. The others
weren't changed; check them before relying on the reader scope.

Selection:

- Select/Done is a `ToolbarItem(.topBarTrailing)` from
  `SavedSeriesLibraryView` (`saved-series-select`), beside the hub's ⋯
  menu, plus "Select series" in the context menu. The header no longer
  changes while selecting, and Continue reading and Discover stay (disabled,
  dimmed), so the scroll position holds.
- `selectionBar`: X (`saved-selection-done`), count and hint, Select all
  (`saved-selection-all`), and Link, Categories, Remove with
  `SelectionActionStyle` (Link is filled once it can run).
  `.sensoryFeedback(.selection, trigger: selection)`.

Matching (core, `Sources/AnimeCore/SeriesMatching.swift`):

- `CoverHash`: trims flat borders, averages into 9 × 8 cells and makes a
  64-bit difference hash; nil for flat pictures. Distance is the number of
  differing bits: 6 or less is the same cover, 12 or less similar.
- `SeriesFingerprint`: titles (source title, labelled alternative titles
  from the description, MangaBaka titles), creators (author and artist,
  placeholders dropped), catalog IDs (`mb:`, `al:`, `mal:`), cover hash.
- `SeriesMatcher.compare` scores: shared catalog ID +100, same provider
  with another ID −60; same title +60, alternative title +55, romanized
  +45, similar title +45/+30/+15; same cover +40, similar +22; shared
  creator +25, different creators −20. Very likely ≥ 85, likely ≥ 55,
  possible ≥ 35, so a cover alone (at most 40) is only possible.
  `matches(_:group:ignored:)` compares candidates from title, word,
  creator and ID buckets and every pair of covers, skips sources of one
  series and dismissed pairs, and ignores a cover shared by five or more
  series (placeholder art). Tests in `SeriesMatchingTests`.

Matching (app):

- `CoverFingerprints` (actor, `Caches/cover-fingerprints.json`) hashes
  covers already in `CoverArchive` (`SourceCoverStore.keptOrigin` /
  `keptData`), 60 per batch, never downloading; a new cover address is
  hashed again. `ofShownCover` hashes the cover just shown on a title page
  for the save prompt.
- `SavedCatalog` keeps fingerprints and `matches` (computed off the main
  actor, newest request wins), `pairs(in:)` for the review,
  `matches(for:cover:among:)` for the save prompt and link picker, and
  `ignore(_:)` for every member pair (`savedSeries.ignoredPairs`). The save
  warning only fires for likely matches or better.
- `DuplicateReviewViews.swift`: `DuplicateReviewList` (groups by
  confidence; Link all very likely excludes pairs with a caution and links
  connected pairs as one series, up to 16 sources), `SeriesMatchCard`,
  `MatchConfidenceLabel`, `MatchReasonChips`, `SavedSeriesDestination`.
  `DuplicateSaveSheet` shows the confidence and reasons from
  `DuplicateSaveRequest.details`; `LinkSeriesPicker` ranks with the same
  matcher across every source of the series.
- `MangaImagePipeline.rememberedAnySize` shows a decoded cover of another
  width while the right one loads.

Limits: a cover is only compared once it's kept on the phone (build 216
keeps them on Wi‑Fi, 60 per launch). Alternative titles come from what a
source puts in its description. MangaBaka lookups are the existing slow,
cached ones.

## Covers offline and pull to refresh (0.62.61, build 216)

[Unsigned IPA for build 216](https://github.com/goon-123/AnimeCompanion/actions/runs/49649626440/artifacts/16933338212)

Core:

- `CoverArchive` keeps a `CoverRecord` per cover in `records.json`
  (written two seconds after a burst of changes, or on `flush()`): `origin`
  (the address a source title's bytes came from), `etag`, `lastModified`
  and `checkedAt`. New key `key(source:title:)` keeps a source title's
  cover under the title, so it survives an address change.
- `ArtworkDataClient` stores the validators when it keeps a cover.
  `revalidate(_:olderThan:now:accept:)` sends `If-None-Match` and
  `If-Modified-Since` with `reloadIgnoringLocalCacheData`. 304 marks the
  cover checked. 200 with the same bytes marks it checked; new bytes
  replace the kept cover only if `accept` says they open. 404/410 keep the
  cover and mark it checked; other failures keep it and ask again next time.
  Tests in `CoverArchiveTests`.
- `LibraryListMerge.merging` updates a list in place during a refresh and
  drops entries that left only when the last page arrives
  (`LibraryListMergeTests`).

App:

- `DecodedImageMemory` (NSCache, sized from physical memory) backs
  `ArtworkPipeline.memory` and `MangaImagePipeline.covers.memory`.
  `ArtworkPhaseView` and `MangaCover` read it synchronously on the first
  frame (`remembered`). `ArtworkPhaseView` keeps the current picture while
  another size or a new revision of the same address loads. Decoding runs
  in static async functions, off the actors; reader pages still decode one
  at a time on `MangaImagePipeline.shared`.
- `ArtworkRevisions` (main actor) counts covers replaced this session;
  their revision is part of `ArtworkPhaseView`'s load ID.
  `ArtworkPipeline.revalidate` checks four covers at a time and drops the
  decoded bitmaps of changed ones.
- `SourceCoverStore` loads and keeps saved source covers under
  `key(source:title:)`, migrates covers kept under `key(source:imageURL:)`,
  falls back to the kept cover when a new address fails, and never records
  a fallback under the new address.
- `LibraryCoverKeeper` also keeps saved-series covers (two at a time,
  quiet source loads, 60 per launch, unmetered networks) and revalidates
  library covers older than a week. `LibraryNetwork` holds the path checks.
- `LibraryRefreshCenter` (`LibraryRefresh.swift`): `check(sources:covers:)`
  runs after a tab's list reloads. Sources not checked for five minutes
  load three at a time through `LinkedSourcesLoader.fetch` inside
  `MangaRuntime.$quietSourceLoad`; covers are revalidated if older than
  three days, on any network outside Low Data Mode. New chapters count once
  per series group. `LibraryRefreshStatus` (`.libraryRefreshStatus()`)
  shows progress and the summary, with a success haptic and a VoiceOver
  announcement.
- `MangaBakaStore.loadLibrary` refreshes a non-empty list in place
  (`refreshSeen`) instead of replacing it with page one.
  `libraryIsFresh(state:within:)` lets the Manga & Novels tab skip the
  network when the list completed under five minutes ago and nothing was
  saved since. `isRefreshingLibraryInPlace` hides the "Syncing the rest"
  line during such a refresh.
- The Anime and All tabs reload AniList with `silent: true` on pull.
  `SavedSeriesLibraryView` gained `.refreshable`.

## Linked sources and duplicates (0.62.60, build 215)

[Unsigned IPA for build 215](https://github.com/goon-123/AnimeCompanion/actions/runs/49644198105/artifacts/16929054966)

Core (`Sources/AnimeCore/MangaLinkedSources.swift`, tested in
`MangaLinkedSourcesTests`):

- `MangaSeriesGroup` in `MangaReadingState.groups` (optional, so older
  files decode) links up to 16 records as one series, with a preferred
  member and a `syncsProgress` switch. `link` merges overlapping groups and
  keeps the oldest group's ID and preferred source. `unlink` leaves the
  record saved on its own. `normalizeGroups` runs on load and after every
  update, dropping missing records and groups under two members.
- Each record keeps `chapterNumbers` (parallel to `chapterURLs`, −1 when
  unknown) and a `MangaChapterDigest` (count, latest number and name,
  latest upload, when checked). Set them with `setChapters`.
- `MangaChapterNumbering.compatible` decides whether two sources' numbers
  line up (most chapters numbered, no volume restarts, enough overlap,
  similar scale). Only then is progress shared: `mark` shares read and
  unread, `record(position:)` shares new completions, page positions and
  history are never shared. `reconcileLinkedProgress` is add-only.
- `MangaSourceComparison` gives each source's latest chapter, count,
  update date, missing ranges, how far behind, newest and whether it
  shares progress. `MangaDuplicateFinder` matches titles by folded keys,
  bigram similarity and MangaBaka/catalog IDs.
- `libraryEntries` gives one `MangaLibraryEntry` per series while any
  member is saved.
- Device sync and backups store groups as `book.group.<id>`. Older builds
  reject documents with these keys.
- `LibraryImportOptions.duplicates` (`link`, `separate`, `skip`) with
  per-item `duplicateChoices` replaces `includeDuplicates`. Twins inside
  one backup become `.duplicate` with `twinID`. `apply` links chosen pairs
  and reports them in `sourceLinks` and `joined`.

App:

- `LinkedSourcesViews.swift`: `SeriesBadge` (also behind `LinkedMark`),
  `LinkedSourcesBar` (selector and newer-chapters notice; checks other
  sources in the background at most every 6 hours), `LinkedSourcesSheet`
  (compare, switch, refresh all three at a time, unlink, sharing switch),
  `LinkSeriesPicker`, `DuplicateSaveSheet`, and `LinkedSourcesLoader`.
- `MangaTitleDetailView` is now a wrapper that can switch to another
  linked source. The page itself is `MangaTitleDetailContent`.
- Every save from a source page or a MangaBaka link goes through
  `MangaReadingStore.saveOrAsk`. Unsaving removes every source of the
  series (`unsaveSeries`). Linking merges categories
  (`SavedCategoryStore.merge`).
- `SavedSeriesLibraryView` works on `MangaLibraryEntry`. Selection,
  categories and removal apply to every member.
- The MangaBaka Read tab and the "Reading from" card show the group's
  preferred source. `MangaProgressSyncModel.completed` also tries the
  MangaBaka link of sources that share progress.
- `SavedCatalog` doesn't report sources of one series as duplicates.

## Library look, MangaBaka details and backup picker (0.62.59, build 214)

[Unsigned IPA for build 214](https://github.com/goon-123/AnimeCompanion/actions/runs/49604925278/artifacts/16914280441)

- `CombinedLibraryView` no longer has its own card. Anime items use
  `LibraryAnimeRow` and `LibraryAnimeTile` with dub progress loaded like
  `LibraryView`. Reading items use `MangaBakaLibraryRow` and
  `MangaBakaLibraryTile`, which now use the anime layout. `MangaBakaCover`
  takes `cornerRadius` and `fillsHeight` for that.
- `MangaBakaSeries.statusLabel` replaces raw `status.capitalized`. `isLean`
  marks records without a status, score or content rating.
  `MangaBakaSeriesFacts` shows the score and status.
- `recommendationPayload` looks up lean records through `/v1/series/batch`.
  The lookup is required when a content rating is missing and the filter
  needs it, and best-effort otherwise. `records()` now prefers the
  looked-up record for every field.
- `MangaBakaStore.needDetails` and `complete` fill in lean records shown on
  screen: library rows, cards, browse rows and cached For you items. They
  are batched 24 at a time without credentials, once per series per
  launch, and wait 60 seconds after a failure.
- The backup picker is `BackupFilePicker`: `UIDocumentPickerViewController`
  with `asCopy`, presented from the top view controller. `.fileImporter`
  inside the import sheet didn't return the chosen file on the phone.

## Tachimanga import and titles per row (0.62.58, build 213)

[Unsigned IPA for build 213](https://github.com/goon-123/AnimeCompanion/actions/runs/49579278205/artifacts/16902374695)

Backup reading (AnimeCore, tested on Linux):

- `BackupArchive.swift`: a zip reader (zip64 extras, data descriptors, CRC and
  size checks, no encrypted entries), chunked zlib inflate with output limits,
  and a minimal protobuf reader.
- `TachimangaBackup.swift`: the model and `TachimangaBackupReader`.
  `.tachibk` is gzip protobuf (Mihon `Backup`). `.tmb` is a zip holding
  `meta.json` and `contents.zip`, which holds `tachimanga.db`. The database
  is extracted to a 0700 temporary folder, opened read-only and immutable,
  and deleted afterwards.
- `TachimangaDatabase.swift` reads only the tables in `Table`. **Never add
  `Setting` or `SyncState`**: they hold the person's Tachimanga account email
  and token. A test fails if they are read. `ChapterSync` read marks and
  pages are merged into `Chapter`. Timestamps mix seconds and milliseconds,
  and `TachimangaBackup.date` handles both.
- `LibraryImport.swift`: `LibraryImportPlan` matches backup source IDs to
  installed runtime sources, then to catalog extensions, and decides add,
  update, duplicate (saved under the same title from another source) or
  unavailable. `apply` merges records without overwriting: blank fields are
  filled, positions use `merge` (read marks survive, newer page wins, ties
  keep the existing one), bookmarks are a union, and chapter URLs are set
  only when missing. Categories are matched by name, ignoring case and accents.
- Linux builds link SQLite through the `CSQLite` system library target.
  Apple platforms use `SQLite3`.
- Fixtures come from `scripts/make-tachimanga-fixtures.py`. They are made up
  and contain a fake token, which a test checks never leaks. Never commit a
  real backup.

App:

- `App/LibraryImportView.swift`: `LibraryImportModel` and the intro, preview,
  review, and done screens. `MangaReadingStore.importLibrary` returns
  `LibraryImportUndo` with every touched record's previous value, the category
  snapshot, and the MangaBaka links it created. MangaBaka trackers become
  source links only when MangaBaka is connected and no link exists.
- `MangaReadingRecord.bookmarks` is new. Device sync doesn't carry it, so
  `applyDeviceSync` keeps the local value. `MangaChapterFilter.bookmarked`
  filters on it.

Titles per row:

- `LibraryGridLayout` (in `SeriesAppearance.swift`) holds the column math.
  Tests are in `LibraryGridLayoutTests.swift`.
- `App/LibraryGrid.swift` has `LibraryGridDensity`, `LibraryPosterGrid`,
  `LibraryGridMenu`, `LibraryGridControls`, and `LibraryGridSettings`.
  - Each tab and size class has its own key, for example
    `library.grid.anime.columns.compact`. 0 means Automatic, which keeps the
    old adaptive grid sized by `library.shared.grid.minimum.v1`.
  - The old `library.columns` value moves to the Anime key once.
  - Tiles read `libraryCardWidth` and show only the cover and title below
    100 pt.

## Saved series redesign and combined build (0.62.57, build 212)

[Unsigned IPA for build 212](https://github.com/goon-123/AnimeCompanion/actions/runs/49552804431/artifacts/16892315120)

Merged `claude/0.62.6` (ChatGPT's build 211) into `main` (merge 356d593).
Its separate MangaBaka tab on the source page (`SavedMangaBakaTab`) was
removed. Linked series open `LinkedSavedStoryView` → `MangaBakaDetailView`
from every entry point. `MangaTitleDetailView` shows a `LinkedPill` back
to the series page when it is opened without `linkingTo`.

- `App/SavedSeriesLibraryView.swift` is the Saved series page. It replaces
  the saved code that lived in `MangaHubView`. The page holds the category
  strip, the filter and sort menu, and the grid menu. Columns are saved per
  size class in `savedSeries.columns.compact` and
  `savedSeries.columns.regular`, where 0 means automatic. Pinch changes
  them. Selection mode adds a bottom bar with Categories and Remove.
- `App/SavedSeriesComponents.swift` holds `LinkedMark`, `LinkedPill`,
  `LinkStyle.tint` (mint), `SavedGridSize` and `SavedSeriesCard`.
- `Sources/AnimeCore/SavedCategories.swift` is the pure model. Tests are in
  `Tests/AnimeCoreTests/SavedCategoriesTests.swift`.
- `App/SavedCategoryViews.swift` has `SavedCategoryStore` (JSON in
  Application Support/SavedSeries/categories.json), the editor, the picker
  and the per-series menu. The store is owned by `MangaReadingStore` and
  injected next to `SavedCatalog`. Categories are not synced to other devices.
- `MangaTitleRoute` and `LinkedSeriesRoute` (in `MangaReadingTiles.swift`)
  make navigation from menus work. `MangaBakaDetailView` registers
  `MangaTitleRoute` itself.

## Library covers and one linked-series page (0.62.56, build 211)

Two different builds were both numbered 211 on separate branches: this one
on main and the one below on `claude/0.62.6`. Build 212 combines them.

[Unsigned IPA for build 211](https://github.com/goon-123/AnimeCompanion/actions/runs/49469363679/artifacts/16845644366)

`Sources/AnimeCore/CoverArchive.swift` is an actor that stores covers on disk
under Application Support/CoverArchive, excluded from backup. It evicts the
least recently shown covers above 400 MB. `ArtworkDataClient` reads the
archive before the network, falls back to it when a request fails, and
stores covers when asked with `keep`. The `keepsArtwork` environment value
is set on the Library, MangaBaka library and Saved series grids.
`ArtworkPhaseView` and `MangaCover` keep any cover they show there. Source
covers use the key `source|<source id>|<image URL>`, so an archived cover
loads without calling the extension. `LibraryCoverKeeper` keeps every AniList
and MangaBaka library cover in the background, three at a time, off
cellular and Low Data Mode. App reset clears the archive.

`MangaBakaDetailView` no longer takes `opensChapters`. A linked series always
shows the Chapters tab and selects it first unless the person has picked
another tab. Library routes and `LinkedSavedStoryView` now open the same
page. New tests are in `Tests/AnimeCoreTests/CoverArchiveTests.swift`.

## Saved series and MangaKatana (0.62.56, build 211)

[Unsigned IPA for build 211](https://github.com/goon-123/AnimeCompanion/actions/runs/49133472122/artifacts/16686980817)

[Fixture-only CI](https://github.com/goon-123/AnimeCompanion/actions/runs/49133472122) passed.
Core had 774 tests with 12 skipped and zero failures. All 150 simulator
runtime tests passed. Saved series UI and live source behavior still need
phone verification.

Built on 210 for the requested release branch. SavedCatalog reads public
metadata through the shared throttled client. Positive results last seven
days and misses one day. Link state comes from the active account only.
Exact normalized aliases create possible matches. Shared provider IDs create
duplicates. Pair dismissals persist locally. Removal keeps reading progress.
The jsoup compatibility layer counts direct element children for MangaKatana.
Use the fixture_only manual workflow option for offline service checks.

## Reader recovery and Next (0.62.55, build 210)

[Unsigned IPA for build 210](https://github.com/goon-123/AnimeCompanion/actions/runs/49047842877/artifacts/16648667033)

All four reader UI tests passed on the iPhone simulator using local chapters.
They covered hold after scrubbing, auto-scroll after switching apps, Next
after a saved midpoint and scrolling across chapters in both directions.
All 150 runtime tests passed, including read-ahead after cache eviction.

The reader observes activation of its own UIWindowScene. Page jumps clear
reading intent and prioritize the requested image until it loads. A missing
end-of-edit callback can no longer disable gestures, position reports or
read-ahead. The image scheduler limits warm markers to the current range
and reserves a foreground slot during speculative downloads.

Forward chapter selection sets startAtBeginning for prepared, appended and
fresh page lists. Explicit selection creates a new canvas keyed by layoutID.
Continuous append retains that identity. The reported intermittent sequence
still needs confirmation on a phone using the original source.

Open bugs the user has reported are listed in [`KNOWN_BUGS.md`](KNOWN_BUGS.md). Check it before each build.

## Reader scrolling and chapter loading (0.62.54, build 209)

[Unsigned IPA for build 209](https://github.com/goon-123/AnimeCompanion/actions/runs/48888510562/artifacts/16579291452)

All three iPhone simulator checks passed with local chapters. They covered hold and release, auto-scroll at 480 pt/s into chapter two and swiping across chapters in both directions. All 150 runtime tests passed.

The custom reader host now receives the presenting scene phase at presentation and on lifecycle changes. Hold, auto-scroll and continuation all use this phase. The manual simulator run includes presented-reader checks for hold and release, auto-scroll into chapter two and manual chapter crossing in both directions.

## Shared main and webtoon reader fixes (0.62.53, build 208)

`main` contains the topic-branch history through 0.62.52. The reader saves
its viewport-top anchor independently from the page used by the counter and
scrubber. At the last scroll position, the display page is the final image.

The next page list is fetched after the first image displays. The opening
image warms in parallel. At the boundary, reading intent and the loaded tail
control append. A visible Retry blocks the transition. After crossing the
inline divider, the reader records the prior chapter as complete and starts
saving the new chapter's position. Auto-scroll stays active through append.

Read-ahead queues five image requests, with room for the next chapter's
opening image. Farther pages warm the bounded byte cache. Leaving the cell
window releases decoded tiles and only distant requests are canceled. Learned
image heights and the existing scroll offset are preserved across appends.

[Unsigned IPA for build 208](https://github.com/goon-123/AnimeCompanion/actions/runs/48865069698/artifacts/16567958108)

## Inline chapter breaks and continuation recovery — 0.62.52 (207)

The reader starts the next page-list request when the first page is displayed.
Its queue priority is above speculative source work and its UI deadline is
30 seconds, including time spent in the queue. A source session change
restarts an affected request once. The footer reflects the actual load state.

Chapter breaks are virtualized alongside page views. Page heights exclude
breaks, while scroll coordinates include them. An anchor preserves its place
inside an image or after its end when appending the next chapter.

## Continuous chapter scroll — 0.62.51 (206)

The source reader appends chapters to its existing scroll view, preserving
the live offset, cells and zoom. The strip maps global offsets back to local
page numbers. Progress is buffered per chapter and flushed in reading order.
Chapter prefetch and scrolling work independently of any individual page
failure. The footer shows loading, retry, or the end of the series.

## Directional reader caching — 0.62.50 (205)

Speculative image cache inserts preserve up to three recently displayed page
keys within the existing byte and bitmap budgets. The canvas uses page
movement to order window requests and nearby full-quality prefetch. It keeps
download-only prefetch for sampled targets farther away.

Next chapter metadata prepares early. Within one and a half screens of the
end, the canvas yields speculative work to the next chapter's opening
images. Opening requests are shared with the new chapter when it takes over.

## Scrubber image quality and scroll pagination — 0.62.49 (204)

The canvas uses one display-quality decode per width bucket. The download
cache serves both foreground loads and idle prefetch. Prefetch decodes nearby
pages and warms original bytes throughout the chapter within the existing
cache limits. Scrubber changes prioritize the latest page.

List footers reuse the discovery scroll observer and request each page
cursor once near the end. Retry actions remain available for failed pages.
The updated search fixture scrolls to results from both catalog providers.

Bulk search reports verification as a per-source state. The Verify action
opens the visible session sheet where the website can show a check. The
session revision causes a new search after saving. Successful results from
other sources come from the existing cache.

## Live scrubbing, reader exit and search entry points — 0.62.48 (203)

The reader canvas jumps during slider updates and suppresses progress reports
during dragging. Its bounded preview cache uses the full-image download cache
and a small decode budget. Foreground rendering takes priority over speculative
preview work. The UIKit reader presentation provides a driven horizontal
exit and restores the reader on cancellation.

Explore routes carry a catalog scope and activate the native search field
once per presentation. Bulk sources have four slots and a 12-second runtime
budget after queuing. Challenges surface as per-source verification status.

## Linked story routing and progressive episode details — 0.62.47 (202)

Saved Stories resolves source links by the active MangaBaka account and
the saved title identity. The MangaBaka page uses the existing chapter UI
with its normal reader, filters and progress. The saved source remains
available if the catalog lookup fails.

Episode metadata publishes partial pages from the first available provider,
then merges the other provider and optional video artwork. Provider pacing
is independent per host. Only the completed page replaces the disk snapshot.
A delayed transport fixture checks that episode titles arrive before the
additional metadata and stills.

## Installed-source search and MangaCloud request encoding — 0.62.46 (201)

The streaming JSON encoder now respects kotlinx's encodeDefaults setting for
strings, elements and buffered sinks. The MangaCloud 1.6.2 replay checks the
outgoing JSON and returned series across Popular, Latest and Search.

Bulk calls borrow compatible foreground VMs. Cold bulk calls run on their
caller threads and occupy no retained slots. The host queue admits two bulk
calls, orders calls for the same source and uses barriers for other operations.
Ordinary settings reads no longer restart search. Only the affected source's
VM is released on extension update, removal or website session change. Catalog checks
continue to use fresh VMs.

Cover thumbnails use a separate bounded cache keyed by source, package,
settings and website session. The reader prefetches the next chapter and up
to two page images at the canvas width. A prepared page list is installed
in place. Dismissal starts immediately and saves from the disappearance
handler.

Verify live MangaCloud title search, verification frequency and search latency
on a phone. Offline fixtures cannot establish the site's response or timings.

# Handoff: manga extension compatibility work (branch `claude/0.62.6`)

Written 2026-12-05 so another assistant can continue. Everything listed under
"Done" is committed and pushed on `claude/0.62.6`.

## 0.62.45 / build 200 (jsoup text selectors, notOffered, 0.62.44 catalog fixes)

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48440595476/artifacts/16353437474) (run 48440595476; every job passed, Swift manga runtime tests 140 of 140; Rust 421 passed, 6 ignored).

- `src/jsoup_compat.rs`: jsoup's `:containsOwn`, `:containsWholeText`,
  `:containsWholeOwnText`, `:matches`, `:matchesOwn`, `:matchesWholeText`,
  `:matchesWholeOwnText` become per-predicate marker attributes (the same
  mechanism as `[attr~=regex]` and `:containsData`); `:eq/:lt/:gt` become
  `:nth-child`. dom_query could not parse them, and an unparseable
  selector selected nothing (silently). `:contains` itself is still
  dom_query's (case-sensitive, unlike jsoup). `closest`, `is` and
  `Elements.not` go through the same rewrite. `Element.ownText` now
  follows jsoup (collapsed whitespace, `<br>` as a space, trimmed, `pre`
  kept). Text tests read at most 32 MB per selector and charge the budget.
  Tests `jsoup_text_selectors_match_own_whole_and_regex_text`,
  `own_text_collapses_whitespace_like_jsoup`.
- `src/diagnostics.rs` + `lib.rs`: `refused_by_extension`: an uncaught
  `UnsupportedOperationException`/`NotImplementedError` thrown by the
  extension's own source method (no " via " native, not a platform class)
  is kind `notOffered`. Swift: `MangaRuntimeIssue.searchNotOffered`, origin
  `.source`; the check's search step passes "The source doesn't offer
  search".
- `src/jsoup_xml_compat.rs`: text runs starting with a multibyte character
  (Hentai1.io panic at line 178).
- `src/json_serializer_compat.rs`: `PairSerializer` (Toonsutra filters).
- `src/message_digest_compat.rs` (new): `MessageDigest` subclasses keep
  their name and run their own `engine*` methods (J-Novel's BLAKE2b).
- `src/source_framework_compat.rs`: `FilterList(List)` given the
  extension's own `List` class reads it through `size()/get()` (Pixiv).
- `src/response_budget_compat.rs`: `PER_BYTE` 12 → 160 (Toonkotsu's
  292 KB Next.js page; unverified against the real page).
- Checked, not ours: "Read … Manga Online" NPE at `Generated.b` (reads fine
  with ordinary markup offline).
- `runtimeSince = 200`.

## 0.62.44 / build 199 (MangaMachina page drawing; verification queue)

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48393676132/artifacts/16333325832) (run 48393676132; every job passed, Swift manga runtime tests 141 of 141; one browser test failed its first try during simulator start-up, 18 s against its 5 s budget, and passed on the automatic retry).

- `src/graphics_compat.rs`: `Canvas.drawBitmap(Bitmap, Rect, Rect, Paint)`
  clips a source rectangle outside the bitmap and shrinks the destination
  by the same proportion (Skia's bitmap device). Test
  `rectangle_copies_clip_and_pixel_arrays_support_negative_stride`.
  `BitmapFactory.Options` has its 19 fields (`options_init` sets inScaled
  and inPremultiplied); decodeStream(InputStream, Rect, Options) and
  decodeByteArray with Options go through `decode_with`.
- `src/http_query_compat.rs`: `HttpUrl.fragment()` percent-decodes.
- `src/jsoup_xml_compat.rs` (new): `Parser.xmlParser()` returns a marker;
  `Jsoup.parse(..., parser)` with it builds the tree with a lenient XML
  tokenizer (own root elements, self-closing tags, entities) and delegates
  every other call to the HTML parse native captured at install.
- `src/canvas_text_compat.rs` (new): `android.graphics.Color`, the Paint
  Style/Join/Cap/Align enums with `values()`, text state appended to the
  Paint's fields (`TEXT_STATE` object; `paint_copy` detaches it,
  `image_filter_compat::set_color_filter` keeps it), `FontMetrics`,
  `RectF`, `Typeface.createFromFile/create/defaultFromStyle`, the static
  faces DEFAULT, DEFAULT_BOLD, SANS_SERIF, SERIF, MONOSPACE (fields
  `[null bytes, style]`: system font) with getStyle/isBold/isItalic;
  bold (style bit or FAKE_BOLD_TEXT_FLAG) strokes the outline by Skia's
  fake-bold width, italic leans -0.25. MangaMachina reads DEFAULT_BOLD
  when its font request is not successful. Canvas
  `drawText`, `drawRoundRect`, `drawRect`, `drawOval`, `drawCircle`,
  `scale`, `getWidth/getHeight`, with
  glyphs from ab_glyph =0.2.32 and coverage from ab_glyph_rasterizer
  =0.1.10. ab_glyph outline bounds keep min.y = y_max. The rasterizer
  sums one running total across its buffer, so lines are split at the box
  edges and clamped; raster width is box width + 3. Default font: system
  paths in `system_font()`; the iOS ones are unverified, and with none
  readable drawing throws UnsupportedOperationException (runtimeGap).
- `src/file_compat.rs`: `File.createTempFile(prefix, suffix)` calls the
  three-argument native with the source's `cache_root` (IOException
  without one). `read_font` needs a `ReadPath` grant.
- MangaMachina (`all.rawkumame` 1.6.4, `Lu1;` interceptor): image URL
  fragment `{"width","height","svg"}`; it saves `/media/_fonts/*.ttf` to
  a temp file, scales a width × height overlay onto the page and draws
  `rect` (rx, fill, stroke) and `text` (textLength, stroke) into it.
  Offline: probe with `cacheDirectory` set in MANGA_DEBUG_OP
  (`debug_source_probe` does not read MANGA_DEBUG_CACHE).
- `App/MangaSourceSessionView.swift`: `MangaWebsiteSite.sharing` (other
  session keys that receive the same cookies on Use session);
  `continuesWhenPassed`, `progress` and `onSkip`. The coordinator
  evaluates `MangaWebsiteBrowser.glance` every 700 ms (challenge /
  blocked / clear / loading; it reads, never clicks). `passed` is set
  when a challenge was seen and then two clear glances follow. With
  `onSkip`, saving does not dismiss: the queue shows the next website.
- `App/MangaCatalogCheck.swift`: `queued` plus `checkAgain(keys)`
  (queues behind a run; `busy` covers a run and its queue);
  `plan(for: [String])`; `VerifySite` and `verificationSites` (grouped by
  home host without `www.`; entries without sessionKey left out);
  `MangaCatalogVerifyQueueView`. Test
  `testVerificationGoesWebsiteByWebsiteWithOneSessionForSourcesOnTheSameSite`.

## 0.62.43 / build 198 (VIZ: bundled coroutines, body streams, array indices)

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48365115955/artifacts/16315728836) (run 48365115955; every job passed, Swift manga runtime tests 139 of 139).

- `src/coroutine_compat.rs`: `java.util.concurrent.Executor` as a marker
  interface. VIZ bundles kotlinx.coroutines (R8-minified; `Lg1;` is its
  CoroutineScheduler, `Lpa;.a` its launch/async builder, `Lk1;.q`
  resumeCancellableWith). `IntrinsicsKt.intercepted` is the identity in
  this runtime, so its builders resume the block directly on the guest
  thread and the scheduler never dispatches.
- `src/continuation_compat.rs`: `IntrinsicsKt.createCoroutineUnintercepted`
  (Function1 and Function2). A BaseContinuationImpl block answers
  `create(...)`; any other block gets
  `Lapp/animecompanion/SuspendFunctionStart;` (block, receiver, completion,
  has-receiver, started), which calls it on its first resume through
  `start_coroutine`.
- `src/okio_peek_compat.rs`: `inputStream()` on `Lokio/BufferedSource;`,
  `Lokio/RealBufferedSource;` and the peek source; it consumes what is left
  into a ByteArrayInputStream (`Lokio/Buffer;` keeps the interpreter's own,
  non-consuming one). VIZ's `Li4;.intercept` reads the EXIF ImageUniqueID
  key (`k:k:…`, 64 hex values) from `peek().inputStream()`, then decodes
  the page from `source().inputStream()`.
- `src/kotlin_collection_compat.rs`: `ArraysKt.getIndices` and
  `getLastIndex` for every primitive array and Object[].
- `src/debug_probe_tests.rs`: `MANGA_DEBUG_SAVE=path` writes the whole
  result (OK: is cut at 3,000 characters).
- Offline fixtures (scratch, not committed): series page with
  `section#series-intro` and `a.o_chapter-container[id^=ch-]` rows
  (`data-target-url`, locked ones as `javascript:…(id,'/path')`), reader page
  with `var pages = N;`, `get_manga_url` answer `{"ok":1,"data":{"1":url}}`,
  and a generated 800 × 1200 JPEG with the key in EXIF.
- Not changed: `Canvas.drawBitmap` throws for a source rectangle outside
  the bitmap; Android clips instead. Real VIZ keys stay inside.
- `runtimeSince = 198`.

## 0.62.42 / build 197 (string views, JSON equality, strict int)

IPA: in 0.62.43 (run 48361783664 was cancelled when 0.62.43's started).

- `src/string_view_compat.rs` overrides `String.length`, `charAt`,
  `codePointAt`, `substring` (both), `subSequence` and `indexOf` (char and
  string, with and without a start). Strings of 2 KB or more get a view:
  `Seen::Ascii` (bytes are units) or `Seen::Wide(Rc<[u16]>)`, kept in a
  thread-local list of 8 (16 MB of units, the newest always kept). The view is keyed by a
  token stored in a hidden field after the String class's declared fields;
  a collection replaces a freed object whole (token gone), and the view
  also checks the payload's address and length. The interpreter's natives
  converted the whole string per call (`u16(s)`), which made Toon Hub's
  flight-data parser (`Lc1;.a`) quadratic.
- `src/text_index_compat.rs` searches a String's view (ASCII byte search
  when case matters) and charges only the scanned stretch.
- `src/json_compat.rs`: `equals`/`hashCode` on JsonElement, JsonPrimitive,
  JsonObject, JsonArray and JsonNull compare content (objects as maps).
  `JsonElementKt.getInt/getLong` throw NumberFormatException for content
  that is not a whole number (interpreter returned 0). Tailspace `Ls2;.d`
  and DouDouDoujin `Generated.c` are turbo-stream resolvers.
- `src/kotlin_collection_compat.rs`: `CollectionsKt.filterNotNullTo`
  (Iterable) and `ArraysKt.filterNotNullTo` (array).
- Offline fixtures (scratch, not committed): Toon Hub page with
  `self.__next_f.push` chunks; Tailspace `browse.data` turbo-stream with and
  without `["D", ms]`; DouDouDoujin `series.data` pages (`{"series":
  {"items", "next"}}`) and a guessed single-fetch redirect body.
- `runtimeSince = 197`.

## 0.62.41 / build 196 (Filter.Select values, search step, AniNext-first catalog results)

IPA: [AniNext-unsigned-IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/48350142623/artifacts/16312355823) (run 48350142623; every job passed, Swift manga runtime tests 139 of 139).

- `src/filter_wire.rs` wraps the base `Filter$Select.<init>` (all three
  signatures) and `getValues`: the constructor keeps the values array in a
  hidden slot after the class's declared instance fields
  (`classes[class].instance_fields.len()`), and `getValues` returns that
  array, so its runtime class (`[Lc4;` in Atsumaru 1.6.29, from
  `toTypedArray()`) survives `Lx;.p`'s check-cast. Before, the keiyoushi
  native returned a fresh `Object[]`. The slot is a field, so the collector
  also keeps the array and every option alive (the interpreter's
  `Native::SFilter` does not trace `options`; latent, only matters if a
  young collection ran while options were otherwise unreachable).
- Atsumaru builds its filter list only with a cache folder (it reads and
  writes `filters.json.zst`); the probe needs `"cacheDirectory"` in
  MANGA_DEBUG_OP to reproduce (`{"op":"filters"}` was empty without it).
- `src/diagnostics.rs`: `ClassCastException` "java.lang.Object[] cannot be
  cast to [..." is `runtimeGap` (AniNext side), not `sourceError`.
- `MangaSourceCheck.Stage.search` after `.image`: `searchQuery(title)` (first
  word of 3+ letters or digits from the series it read, up to 20
  characters), `browse(mode: "search")`; errors fail, empty passes.
  `MangaCheckDebug.search`. The mock store answers "search" separately
  (`searched`, `searchError`, `searchFinds`).
- `MangaCatalogCheck`: `report(app:now:)` rewritten (AniNext and
  unclassified first with `details(for:)`, others one line with
  `diagnostic`), `Group` (read / verification / failed(origin)),
  `keys(in:)`, `details(for:)`, `aniNextSide(plan)`, `isAniNextSide`.
  View: result rows open `MangaCatalogCheckListView` in a sheet; sources
  open `MangaCatalogCheckEntryView` (sheets, so the parent's
  `onDisappear { stop() }` does not fire). `runtimeSince = 196`.

## 0.62.40 / build 195 (topPrivateDomain, verify from the catalog check)

IPA: run 48320946140, artifact 16297880464 (https://github.com/goon-123/AnimeCompanion/actions/runs/48320946140/artifacts/16297880464).

- `Tools/MangaRuntime/src/public_suffix_compat.rs` overrides
  `okhttp3.HttpUrl.topPrivateDomain()` (the interpreter's only stripped
  "www."). Rules from `support/public_suffix_list.dat` (Public Suffix List
  2026-12-07_11-29-04_UTC, commit f28627ad3c98a51859b832beaf45185a3da651ff,
  MPL 2.0, from the publicsuffixlist 1.1.2.20261208 wheel), parsed once:
  exceptions, then the longest exact or wildcard rule, else the last label;
  IP addresses and public suffixes give null. Atsumaru 1.6.29's interceptor
  (`Lg0;.intercept`, `h0.e`) compares registrable domains for
  Sec-Fetch-Site; cdn.atsu.moe blocked `cross-site` image requests.
- `MangaCatalogCheckEntry.sessionKey` (sha256 of the checked APK + ":" +
  source id, as `MangaRuntime` keys cookies) and `homeURL`.
  `MangaCatalogCheck.verificationKeys`, `website(for:)`,
  `plan(for:catalog:)`. `MangaSourceSessionView` takes
  `site: MangaWebsiteSite?` (key and front page) for sources that are not
  installed. The catalog view's Needs verification section opens it and
  re-checks the one source on Use session.
- Comix `JsonPrimitive.length` screenshot predates 0.62.38; offline checks
  with realistic data and a stress interpreter (young collection every
  callback, no slot reuse, use-after-free reporting in `Arena::get`) found
  nothing. The stress copy was a scratch build only, not committed.

## 0.62.39 / build 194 (catalog check for debugging)

IPA: run 48237576571, artifact 16254287272 (https://github.com/goon-123/AnimeCompanion/actions/runs/48237576571/artifacts/16254287272).

- `MangaCatalogCheckEntry` gains `build`, `apk`, `previous` (record without
  debug) and `previousBuild`. `MangaCatalogCheckHistory.load` keeps every
  entry (old files: the snapshot's build) and `isCurrent(entry)` replaces
  the drop-on-load rule. `unchecked(plan)`: no entry, new version, not
  final, or not read and not current. `notRead(plan)`, `keptRead(plan)`.
- `MangaCatalogCheck.run`: each check runs with `MangaRuntime.attended`
  false (`checkOnce`); `retries(record)` (failed, not package stage, not
  HTTP 4xx) runs it again after the pause, `merge` sets `attempts` and
  `firstTry`. `source:` lets tests supply the checked store.
- `MangaRequestTrail` (App/MangaRequestTrail.swift): TaskLocal
  `MangaRuntime.trail`, set by `MangaSourceCheck.run`, passed to
  `MangaRuntimeHTTP`, which notes each request and web view load. Addresses
  go through `MangaRequestTrail.address` (no user, password or fragment;
  secret-looking query values hidden).
- `MangaCheckDebug` on `MangaSourceCheckRecord.debug` (all optional):
  diagnostic kind/api/location/status (`MangaRuntimeIssue.debugAPI`,
  `debugLocation`), series/chapter/image, per-step milliseconds, the
  failing step's last 12 requests, attempts, firstTry.
- Report: shared summary, then kept-reads line, Changes since the previous
  check, Read on the second try, Slowest sources that read, Debug details
  (device, then AniNext side first).

## 0.62.38 / build 193 (one slot, one object)

IPA: run 48230231204, artifact 16252370852 (https://github.com/goon-123/AnimeCompanion/actions/runs/48230231204/artifacts/16252370852).

- Interpreter patch: `Arena` gains `on_free` (one flag per slot);
  `reclaim` returns whether the slot was live and never lists it twice;
  `alloc` clears the flag; `Arena::is_free`. `Vm::gc` skips slots already
  free and replaces dead objects with an empty `JObject` (as `gc_young`).
  The original collector re-listed free slots on every collection; any VM
  collected twice (kept sources: `session_cache::begin` plus
  `Context::call`) handed one slot to two objects. Fresh operations run
  bridge calls through `invoke_on`, which does not collect.
- `prepare-manga-interpreter.py`: new `PATCHED_VM_SHA256` and
  `PATCHED_OBJECT_SHA256`; `legacy_before_slots` migrates 0.62.37
  checkouts; `legacy_before_window` now names `BEFORE_SLOTS_OBJECT_SHA256`.
- Freed objects are now empty at once, so code that keeps an object id
  across a collection without rooting it fails at once instead of working
  until the slot is reused (`coroutine_compat` had such a test).
- `session_cache`: `stopped_by_runtime` (unsupportedAPI or runtimeGap, and
  not an `uncaught` guest exception) on a reused source runs the operation
  again on `load`; `Sessions::retried` counts it. `Command` and its input
  types derive `Clone`.
- `serialization_compat::begin_operation` clears `ABSENT_REQUIRED` from
  `perform`.

## 0.62.37 / build 192 (faster interpreter, large lists, 0.62.35 catalog fixes)

IPA: run 48147382662, artifact 16209559894 (AniNext-unsigned-IPA).

- Interpreter patch (`support/dexvm-core.patch`, now 14 files with
  `src/vm/object.rs`): `vm::trace_enabled()` (OnceLock) replaces every
  `DEXVM_TRACE` read in the patched files; per-step and per-invoke debug
  blocks in interpret.rs removed. `Vm::gc_young(from, extra)`: reclaims
  fresh slots ≥ `from` that no older object (all treated as roots), frame
  (`Frame::collect_refs`), static, interned string, monitor or `extra`
  reaches; payloads dropped at once; `Arena::free_from` skips already-free
  slots. `vm::YoungWindow` decides when (live grew by max(262,144, live/2)).
  `run_serializer`'s list branch decodes items one at a time and collects
  with the decoded items as roots.
- `prepare-manga-interpreter.py`: new SHA constants, `PATCHED_OBJECT_SHA256`,
  and legacy checks `legacy_before_trace_once` (0.62.29–0.62.36),
  `legacy_before_young` and `legacy_before_window` (this version's first two
  pushes; CI restores `target` by prefix, so every pushed state needs one).
- `kotlin_helpers_compat`: native sorts collect between comparisons
  (`Young`). `kotlin_collection_compat::LIMIT` is 1,000,000 (was 100,000)
  and shared.
- `response_budget_compat.rs` (new): responses grant 12 instructions per
  byte, capped at 600 million per operation, credited when HTTP natives
  return. `connect()` reports received bytes.
- `extension_gap_compat.rs` (new): keySet, Cookie.Companion,
  RequestBody.EMPTY, DecimalFormat.format(Object), decoder whole-number,
  char and null-mark reads. `serialization_compat::byte_array_descriptor`.
- `quickjs_compat`: `compile` overrides the interpreter's; its bytes are
  `COMPILED` (a marker) plus the script's UTF-8, so `execute` works on any
  engine (Mangago compiles in a `lazy` with an engine it closes). Old
  per-engine tokens still resolve through `host.scripts`.
- `extension_gap_compat`: `MapsKt.plus(Map, Pair)` and `plus(Map, Map)`
  override the interpreter's, which threw an NPE for anything but
  `Native::Map`; `JsonObject` arguments become string keys and element
  objects (Dynasty Scans).
- `lib.rs` `regex_find_all`: compact spans; `regex_compat`: `span_base`
  added to ranges and groups, `next_match`.
- App: `MangaRuntimeHTTP.responseLimit` 32 MB (was 16 MB) for one response;
  64 MB per operation unchanged.
- App: `MangaExtensionError.timeLimit` (AniNext side) replaces
  `URLError(.timedOut)` where AniNext's own step deadline ends a step:
  `checkCancellation`, the request semaphore when its wait was cut to the
  deadline, and the browser bridge's 5 s wait when less remained.
  `MangaExtensionError.stepSeconds` = 120 (was 60). Session timeouts 30 s
  idle / 120 s resource (were 20 / 25), per request `min(30, remaining)`,
  semaphore `min(122, remaining)`. A `URLError.timedOut` from URLSession
  itself is still website side.
- Note: `alloc_string` interns every runtime string for the VM's life
  (`runtime_strings` is a GC root), a remaining source of memory in long
  operations.

## 0.62.36 / build 191 (sources stay loaded between screens)

IPA: run 48131258471, artifact 16206525430 (AniNext-unsigned-IPA).

- Runtime `lib.rs`: `execute` is split into `check_command`, `cache_trim`,
  `prepare`, `connect`, `open` and `perform`; `ac_manga_execute` hands a
  `HostCall` to `session_cache::on_worker` when the command has
  `keepSession`, else runs it in place. New C call
  `ac_manga_release_sessions` (header, EMBEDDING.md).
- Runtime `session_cache.rs` (new): `Sessions { kept }`, worker thread
  "manga-runtime-sessions" (16 MB stack), `KEPT` 3, `IDLE` 600 s. Reuse needs
  the same slot (APK, source index, settings id) and key (plus sorted
  settings, locale, zone, UA, cache folder), and an empty frame stack.
  `keeps` drops sources after unsupportedAPI, executionLimit or runtimeGap
  errors. `begin` runs `vm.gc` rooted at the source instances, resets the
  budget, recursion depth and fatal site, the default locale and
  `browser_compat::begin_call`. `release` only queues a clear.
- Runtime `lock_wait_compat.rs` (new): `Condition.awaitNanos` sleeps (≤60 s,
  20 ms slices, `check_deadline` each slice) and returns 0.
- Probe: `MANGA_DEBUG_KEEP=N` runs the op N times on one kept source.
- App: `MangaRuntime.run` sets `keepSession` when `networking && attended`
  and a source id is given. `MangaRuntime.releaseKeptSources()` on memory
  warning (AnimeCompanionApp), reset (AppReset), install/update and removal
  (MangaExtensionStore) and `sourceSessionChanged`.
- Known drift, not from this change: `test_fixture_inventory_checksums…` in
  scripts/tests/test_manga_audit.py fails because nine pinned APKs
  (peppercarrot, toonlook, dcuniverseinfinite, infinitescan, leslievictims,
  onemangaco, schalescans, thedrawplay, toonz) have no record in
  support/compatibility-fixtures.json and WeebCentral 1.6.27's recorded
  digest is the older build's. Their exact release tags need checking
  before they are recorded. It runs only in the PR-triggered audit workflow.

## 0.62.35 / build 190 (site checks a source draws itself)

IPA: run 48077599955, artifact 16177488552 (AniNext-unsigned-IPA).

- Runtime `browser_compat::load`: a page that loads a captcha script and
  talks to one of the source's bridges (`hidden_captcha`) now loads with
  `"check": true` instead of failing; only a captcha provider's own address
  (`captcha_host`) is still refused. If the host cannot show it, the load
  fails with `HIDDEN_CAPTCHA` (a website check). Web field 7 marks a check
  page; root fields 6/7 hold the time spent on checks and when the open one
  appeared. `deadline_now` (used for every deadline comparison and for new
  `withTimeout` deadlines) stops while a check is open, 180 s at most in
  all; delays use real time. A `cancelled` event throws `CHECK_CLOSED`.
- Runtime `site_check_compat` (new): `registerActivityLifecycleCallbacks`
  calls created/started/resumed with one Activity per VM (static on the
  Activity class); `Activity.isFinishing/isDestroyed/getApplication`;
  `android.app.Dialog` (fields: content, cancel listener, dismiss listener,
  showing); WebView sizing calls (`getWidth` 390, `getHeight` 844, others
  no-ops). Natives are registered before `ensure_class_by_desc(Dialog)`:
  the VM only makes framework classes it has natives for.
- App: `MangaBrowserCommand.check`; `MangaRuntimeBrowser(showsChecks:onCheck:)`
  presents `MangaSiteCheckSheet` (App/MangaSiteCheckSheet.swift) with the
  session's own WKWebView, `isModalInPresentation`, Cancel inserts a
  `cancelled` event. `MangaRuntimeHTTP.deadline` leaves out sheet time (180 s
  cap). `MangaRuntime.attended` (TaskLocal, default true) is cleared by
  `MangaSourceBatchCheck.run`, so batch checks refuse check pages.
- Offline: MangaCloud 1.6.2 and Comix 1.6.69 `book` complete their own
  check flows with a scripted `token:` message (see BUILD_STATUS.md). Not
  yet seen on a phone: Turnstile inside the sheet's WKWebView (the page's
  fetch calls go through the runtime's request hook, as for other pages).

## 0.62.34 / build 189 (Comix verification page)

- `MangaWebsiteCheck.verificationPage(for:response:body:)` (App/MangaRuntime.swift):
  JSON captcha replies note the named check page (same host) or the front
  page as the challenged page, instead of the API URL.
  `MangaSourceSessionView.startPage` opens it.
- On the phone, 0.62.33 Comix: series reached the API, got
  `captcha_required` with `"challenge":"/@waf/challenge"`, and the sheet
  showed raw JSON. Expect the site's check page now. Not yet known: whether
  the API accepts the session cookies after the person passes it there.
- MangaCloud: verifying in the sheet and Use session still ends in "try
  again" (0.62.33). Fixed in 0.62.35 (its token only comes from its own
  check page). IPA: run 48071751806, artifact 16172962788.

## 0.62.33 / build 188 (Comix series: suspending Mutex)

- `java_compat::mutex_lock`: when the lock is held and the caller is a
  scheduled coroutine (`coroutine_event_compat::driving` and a non-null
  continuation), it schedules a `MUTEX` event whose target is a
  `MutexWaiter` (fields: mutex, owner) and returns COROUTINE_SUSPENDED.
  `coroutine_event_compat::ready` takes the lock for the waiter with
  `mutex_waiter_acquire` and resumes with Unit. Otherwise it pumps events
  until the lock is free. Tests:
  `suspend_mutex_lock_runs_inline_without_claiming_reentrancy` (now expects
  the clear no-releaser failure),
  `a_parked_lock_takes_the_mutex_once_its_holder_unlocks`.
- Repro: probe Comix 1.6.69 with `{"op":"book",…}`, not `details` (the app
  uses `book`; details and chapters run as two tasks). Before: "Mutex would
  suspend" at `p5.a`. After: completes with JSON fixtures. Single-task ops
  (popular, pages) fail offline with "Browser event limit exceeded" because
  the probe browser answers `idle` instantly; Popular works on the phone.
- MangaCloud: refused hidden Turnstile (0.62.32) means verification never
  helps it; next AniNext-side step is showing an extension's captcha page.
- IPA: run 47995006151, artifact 16139329161.

## 0.62.32 / build 187 (Comix series details)

- `browser_compat`: `hidden_captcha` refuses hidden loads of captcha hosts
  (`challenges.cloudflare.com`, `hcaptcha.com`, `recaptcha.net`), and HTML
  that includes a Turnstile, hCaptcha or reCAPTCHA script *and* names one of
  the WebView's registered JavaScript bridges. It throws
  `IOException(HIDDEN_CAPTCHA)`. Script-only HTML still loads, because
  many sources run fetched site pages that carry comment-form captchas. MangaCloud's page (same keiyoushi `turnstileBridge` code) is refused
  too. Test:
  `hidden_pages_never_render_captcha_widgets`. Never auto-solve these.
- `diagnostics`: `uncaught java.lang.Exception:` messages are also checked
  for website-check wording (Comix: "Open in WebView to pass the site's
  check").
- `response_body_compat`: a body's media type is kept in slot 1 of its
  fields (slot 0 stays the kept source), taken from `Content-Type` or
  `ResponseBody.Companion.create(…, MediaType)`. `contentType()` returns it.
  `Response.newBuilder()` seeds the builder with the response's body and
  prior responses. `Response.Builder.build()` keeps the body's media type.
  `MediaType.type`/`subtype` are lowercase and drop parameters. Tests:
  `a_body_takes_its_media_type_from_the_content_type_header`,
  `new_builder_keeps_the_body_and_its_media_type`,
  `a_created_body_keeps_its_media_type_through_a_built_response`.
- `request_tag_compat` (new): typed tags live in the fields of a Request or
  Builder as (class, value) pairs. They are copied by `build()`,
  `newBuilder()` and `redirect_compat`'s landed `Response.request()`.
  Untyped `tag(Object)` is filed under `Object`. Tests:
  `typed_tags_survive_build_and_new_builder`,
  `untyped_tag_is_filed_under_object`.
- Probe (`debug_probe_tests`, ignored): `MANGA_DEBUG_EVAL` (browser
  evaluate value), `MANGA_DEBUG_REDIRECT` (a key ending in `$` matches the
  URL's end), routes to `*.json` answer as JSON, any numeric dot part of a
  route file is its status (`captcha.403.json`).
- IPA: run 47986798175, artifact 16136079586.

## 0.62.31 / build 186 (Comix request signing)

- `http_query_compat`: `HttpUrl.querySize`, `queryParameterName(I)`,
  `queryParameterValue(I)`; `HttpUrl` `username`/`encodedUsername`/
  `password`/`encodedPassword`; the four `HttpUrl.Builder` credential
  setters (null throws like OkHttp); `ProtocolException` constructors with
  `IOException` as its superclass. Test:
  `indexed_query_access_and_credentials_match_okhttp`.
- `kotlin_helpers_compat`: `StringsKt.toLongOrNull(String,I)` and
  `toLong(String,I)`. Test: `long_parsing_with_a_radix_matches_kotlin`.
- `platform_compat`: `Random`/`Random$Default` `nextLong(J)` and
  `nextLong(JJ)`. Test: `random_long_ranges_stay_in_bounds`.
- `okio_compat` test `new_buffers_carry_a_raw_inflate_round_trip`: Comix's
  `j5.a` response decoder. `Buffer.<init>` resolves to `Object.<init>`
  (already gives a bare Buffer its payload), so the scan's flag on it is a
  false positive.
- Not added, unreachable: Comix's `v1` Cronet interceptor (and the `y2`
  follow-up interceptor it builds) is installed only when `java.vm.name` is
  `Dalvik` (ours is `dexvm`); `Connection.protocol` only runs when
  `Interceptor$Chain.connection()` is non-null (ours returns null).
- IPA: run 47976064750, artifact 16132490150 (rebuilt: run 47981419738,
  artifact 16133610651).

## 0.62.30 / build 185 (Comix on the phone)

- `kotlin_runtime_compat`: `Boxing.boxByte`, `boxShort` and `boxChar`
  (the VM's `boxChar` returned the raw int). Test:
  `coroutine_boxing_makes_byte_short_and_char_objects`.
- On the phone, Comix's hidden-browser key step returned a value, so the
  AndroidX `JS_INJECTION_IN_FRAME_AND_WORLD` path is not what blocks it
  there; keep that gap for Temple Scan and recheck Comix with this build.
- IPA: run 47963833395, artifact 16126961233.

## 0.62.29 / build 184 (Comix, cellular downloads)

- VM patch: `src/vm/native/okhttp/mod.rs` has `http_url_segments` (keeps
  empty segments), `http_url_percent_decode`, and separate natives for
  `pathSegments` (decoded) and `encodedPathSegments` (raw); `pathSize`
  counts the same segments. `prepare-manga-interpreter.py` has the new
  okhttp hash; older migrations use `PRE_SEGMENTS_HTTP_SHA256`, and
  `legacy_before_path_segments` migrates the 0.62.28 checkout. The test is
  `url_resolve_compat::path_segments_keep_empty_segments_like_okhttp`
  (the VM's own tests file is not in the patch's file list).
- Debugging tip: `DEXVM_TRACE=1` on the probe prints every call and the
  native that threw (`uncaught native-throw at … from native …`). It found
  this one in a few seconds; a request that never reaches the probe's
  printer failed in an interceptor.
- Comix's next step needs AndroidX WebKit `JS_INJECTION_IN_FRAME_AND_WORLD`
  (`WebViewProviderBoundaryInterface.getJavaScriptWorld` and
  `addJavaScriptOnEvent`, reached by reflection from
  `WebView.getWebViewClassLoader()`). Same family as Temple Scan.
- Swift: `OfflineDownloadConnection.cellularAllowed`, `current(...)`,
  `forTransfer(allowsCellular:)` and `OfflineDownload.allowsCellular`. The
  store's sessions allow cellular; each fresh request carries the setting.
  Tests: `testCellularDownloadsFollowTheSettingAndEachRequestKeepsItsRule`.
- IPA: run 47955734975, artifact 16123277700.

## 0.62.28 / build 183 (gaps from the 0.62.27 export)

- VM patch: `Vm::fatal_site` (cleared when `run_loop` starts) records the
  frame for any non-exception error, or the caller plus the native for a
  `NatErr::Fatal`. `Extension::describe_error` hands it to
  `take_last_throw_site`, and `failure_diagnostic` now attaches a location
  to `runtimeGap` as well as to uncaught exceptions. Changed files:
  `src/vm/interpret.rs` (`run_loop` wraps `run_frames`), `src/vm/mod.rs`,
  `src/keiyoushi.rs`. `prepare-manga-interpreter.py` has the new hashes;
  the older migrations use `PRE_FATAL_*`, and `legacy_before_fatal_sites`
  migrates the 0.62.27 checkout.
- Budget: `kotlin_collection_compat::charge_bytes(vm, len)` charges
  `len / 1024`. Use it for any work proportional to text or byte length;
  per-character charges ran large pages out of budget in 0.62.27.
  `file_compat` and `multipart_compat` keep their own scaled charges.
- `kotlin_helpers_compat`: `digitToIntOrNull`, `digitToInt(C, I)`.
  `serialization_compat::install_byte_array_instance`.
  `graphics_compat`: Typeface constants (lazy statics on the shim class),
  factories, `setTypeface`, `Layout$Alignment` (created with
  `kotlin_type_compat::marker` and turned into a final enum class).
  `response_body_compat`: `Response$Builder.<init>()V`.
- Swift: `MangaExtensionError.requestLimit` with its own message; the cap
  itself is `MangaExtensionError.maxRequestsPerStep` (256). A static with the
  same name as a case does not compile. The transfer cap is 64 MB.
- `lib.rs` has a test-only `TEST_VM_HOOK` to replace a native after every
  compat module is installed (see `a_fatal_native_error_names_where_it_stopped_the_run`).
- IPA: run 47942715950, artifact 16118032484.
- Open: text drawing (StaticLayout/Canvas text are stubs, so pages come out
  blank), VIZ's bundled coroutine scheduler, Coomer/Pawchive response size,
  Temple Scan.

## 0.62.27 / build 182 (gaps from the 0.62.26 export)

- VM patch (`support/dexvm-core.patch`) now also changes `src/vm/crypto.rs`
  (GCM `J0` for IVs that are not 12 bytes: `IV || pad || 0^64 || len64`)
  and `src/vm/native/serialization.rs` (`decode_map_key` runs JSON object
  keys through the key serializer; `collection_element` boxes primitive
  list items and map values). `prepare-manga-interpreter.py` checks both
  hashes and migrates the 0.62.26 and early 0.62.27 checkouts
  (`legacy_null_fatal`, `legacy_before_gcm`).
- Null receivers: `inv_virt` and `Vm::invoke_virtual(_args)` throw NPE
  instead of panicking or aborting; `platform_compat` registers
  `ComparisonsKt.compareValues` (null first).
- `kotlin_helpers_compat.rs`: `joinTo`/`joinTo$default`, the eight
  `replaceAfter/Before(Last)` forms, and a wrapper for `thread$default`.
  `text_index_compat.rs`: UTF-16 `indexOf`/`lastIndexOf` (J-Novel,
  Mangahere).
- `security_compat.rs`: ZeroBytePadding. `date_compat.rs`: `E` weekday
  patterns. `graphics_compat.rs`: `Paint`/`TextPaint` constructors.
  `jsoup_compat.rs`: element siblings on any node, in-tree `textNodes`.
  `coroutine_compat.rs`: VIZ's coroutine bridges.
- **Kotlin `$default` masks:** bits count value parameters, not the
  extension receiver. Several VM natives read the mask from the wrong
  argument or test the wrong bit; it only matters when the default is not
  0/null. `default_audit.py` in the scratchpad listed them; wrap the VM's
  native (store the original in a `OnceLock<NativeFn>`) rather than
  patching it.
- IPA: run 47909187670, artifact 16102087623.
- Open: `StaticLayout` text rendering (Broccoli Soup), VIZ details
  (bundled coroutine scheduler), Temple Scan (below). Comix/DeviantArt
  "No value present", Fanon/Madokami `IOException` not reproduced yet.

## 0.62.26 / build 181 (Keiyoushi's 7 December rebuild)

- Keiyoushi republished every extension at the same versions (index tag
  `c838d42`); core `keiyoushi.network.call` now awaits with
  `suspendCancellableCoroutine` + `Call.enqueue`. `cancellable_compat.rs`
  implements `CancellableContinuationImpl` with `continuation_compat`'s
  `safe_*` functions; `Throwable.setStackTrace` is a no-op.
- `continuation_compat::get_context` falls back to
  `coroutine_compat::current` for the host's uninitialised continuation.
- Pinned Weeb Central 1.6.27 replaced with the 7 December build.
- **Watch for this pattern:** a catalog check where nearly every source
  fails on the same API right after a check that worked usually means
  Keiyoushi rebuilt its shared code; compare `index.pb` and diff the
  scan of all packages against the previous download.
- `unsafe_compat.rs`: `sun.misc.Unsafe` for extensions that bundle
  kotlinx.coroutines (VIZ). An offset is the field's slot in
  `ObjectData.fields` (from `field_offsets`); `theUnsafe` is a static
  holding an opaque instance. Number fields still `Null` compare as 0.
- `scan_gaps_compat.rs` wraps `Json.encodeToString`/`encodeToJsonElement`:
  a null value encodes as `null`/`JsonNull` (our `getNullable` returns the
  same serializer, so the core encoder cannot tell). MangaCloud's captcha
  page needed it. A visible captcha view for extensions that ask for
  interaction (manual, by the user) is not built.
- IPA: run 47853918375, artifact 16079390858. The runtime CI job's limit
  is now 45 minutes (a slow runner hit 30 after passing every step).
- Open: Temple Scan (and probably Temple Scan ESP) needs AndroidX WebKit's
  `MULTI_PROFILE` + `CUSTOM_REQUEST_HEADERS` (see BUILD_STATUS). The glue is
  inside the extension (`WebViewGlueBridge`): `WebView.getWebViewClassLoader`
  → `Class.forName("org.chromium.support_lib_glue.SupportLibReflectionUtil")`
  → `createWebViewProviderFactory()` (an `InvocationHandler`) →
  `Proxy.newProxyInstance(WebViewProviderFactoryBoundaryInterface)` →
  `getSupportedFeatures`, `createWebView(webView).getProfile()` →
  `clearOriginMatchedHeader` / `addOriginMatchedHeader("X-Requested-With",
  "", origins)`. Only blank that header; throw for anything else (the
  extension catches and logs it).

## 0.62.25 / build 180 (gaps from the 0.62.24 export)

- Diagnostics: the VM records each exception's first throw site
  (`support/dexvm-core.patch`, kept across collections while the exception
  is reachable); `diagnostics::throw_location` reads the thrower in dotted
  form and the native in descriptor form. Host panics record file:line via
  a panic hook and `#[track_caller]` accessors. Swift `MangaRuntimeIssue`
  shows `location` only when it is a safe code name.
- `prepare-manga-interpreter.py` migrates the 0.62.24 generated checkout
  (`legacy_sites_cleared`).
- New modules: `proto_encode_compat.rs`, `date_parts_compat.rs`,
  `charset_compat.rs` (encoding_rs with the `alloc` feature),
  `response_body_compat.rs`, `scan_gaps_compat.rs`. `url_resolve_compat.rs`
  makes `HttpUrl.get` throw; `headers_compat.rs` adds `Headers.values`.
- `diagnostics::NO_PAGE_IMAGE`: an image-less page that the source refuses
  to resolve (UnsupportedOperationException or no `imageUrlParse`) is the
  source's failure.
- `App/MangaRuntime.swift` sends `localeID`; `Locale.getDefault()` uses it.
- Pinned Infinite-Scan, Pepper&Carrot, Leslie&Victims and DC Universe
  Infinite 1.6.2 with tests in `requested_source_tests.rs`.
- IPA: run 47760680872, artifact 16035143169.
- **Watch for this pattern:** a synthetic fixture that the source filters
  differently from the real site (KSBD's "Select" option) gives a misleading
  failure; read the source in the Keiyoushi clone before blaming the runtime.

## 0.62.24 / build 179 (gaps from the 0.62.23 export)

- New `platform_gap_compat.rs` (installed last): `String.CASE_INSENSITIVE_ORDER`,
  `InstantConversionsJDK8Kt`, kotlinx `InstantSerializer`, the
  `CoroutineStackFrame` marker, `KCallable`/`KFunction` markers on function
  references, `LinkageError` above `NoClassDefFoundError`/`NoSuchMethodError`,
  and stubs for Mihon's `ca.mpreg.imagedecoder` and Tachiyomi's
  `tachiyomi.decoder` companions that throw `NoClassDefFoundError`.
- `catalog_gap_compat.rs`: `FunctionReferenceImpl` gets `CallableReference`'s
  fields and storing constructors (as `AdaptedFunctionReference` had);
  `Duration.times-UwyO8pc`.
- `graphics_compat.rs`: `Bitmap.getConfig`; `compress` writes WebP losslessly.
- `jsoup_compat.rs`: `before(Node)` / `after(Node)` on Element and Node.
- `diagnostics.rs`: "no static field" names `owner.FIELD`, not the field type.
- Swift: `validURL` upgrades public `http://` (port 80) to `https://`, also on
  redirects; local/private hosts throw `MangaExtensionError.privateAddress`.
- Pinned Schale Scans 1.6.1 and ToonLook 1.6.2 with regression tests.
- IPA: run 47713637513, artifact 16015972597.
- **Watch for this pattern:** extensions that `catch (LinkageError)` around an
  optional library expect a missing class to be catchable; AniNext's VM treats
  class-not-found as fatal, so such libraries need throwing stubs.

## 0.62.23 / build 178 (MangaTaro)

- `json_serializer_compat.rs`: `JsonTransformingSerializer` gets the
  `KSerializer`, `SerializationStrategy` and `DeserializationStrategy`
  interfaces and a native `serialize` (encode inner, call
  `transformSerialize`, write the element). `runtimeSince = 178`.
- 0.62.22 never produced an IPA; this build includes its URI fix.
- IPA: run 47697957414, artifact 16009187649.

## 0.62.22 / build 177 (URI paths)

- `uri_compat.rs` replaces the pinned `URI.getHost/getPath` with an RFC 2396
  split. The rebuilt extensions' `setUrlWithoutDomain` uses `URI.getPath`;
  the old one kept the host, so 217 sources requested `hosthost/...` and
  got "hostname could not be found". `runtimeSince = 177`.
- **Watch for this pattern:** "Website side" counts that jump while Popular
  works on the same site usually mean a URL AniNext built, not the website.

## 0.62.21 / build 176 (Save to Files)

- `MangaCheckReportActions` (App/MangaSourceBatchCheck.swift) has Save to
  Files, Copy results and Share results. Saved reports go to
  Documents/Check results, which shows in the Files app.
- Same runtime as 175; `runtimeSince` stays 175.

## 0.62.20 / build 175 (Keiyoushi rebuild)

- **Cause of 0.62.19's "Read 0":** Keiyoushi re-released the whole catalog on
  2026-12-06 (release `2dab490`, same version numbers). The rebuilt source
  library calls `UpdateStrategy.values()`, `SManga.getInitialized()` and
  `URI.getQuery/getFragment`. These are now in `source_framework_compat.rs` and
  `uri_compat.rs`. `SManga.update_strategy` defaults to `ALWAYS_UPDATE`.
- **Watch for this pattern:** many sources failing at once with the same
  missing API, while AniNext's runtime hasn't changed. Compare the release tag
  in `index.pb` with the APKs you test, and re-download.
- **Share sheet:** `MangaCheckReportSharing.share` in
  `App/MangaSourceBatchCheck.swift` presents `UIActivityViewController` from
  the top-most view controller. `ShareLink` was removed from both check
  screens.
- **Catalog history:** `runtimeSince = 175`.

## 0.62.19 / build 174 (iPad share fix)

- Check results are shared as a `.txt` file (`MangaCheckReportFile` in
  `App/MangaSourceBatchCheck.swift`); the long string left the iPad share
  sheet empty.
- Same runtime as 173: catalog results from 173 carry over through
  `MangaCatalogCheckHistory.runtimeSince = 173`. **Raise it with the next
  runtime change**, or a new build will reuse old results again. An export
  from 174 may hold results checked on 173; that is intended.

## Codex checkpoint for Claude — 0.62.18 / build 173

The build 172 export improved from 285/715 to 377/715. Many rows repeat symptoms from build 171. Catalog history previously tracked only extension versions and the export stamped every result with the current app version. Build 173 scopes saved catalog results to the app build. Legacy records have unknown provenance and are excluded. Same-build resume still works. A simulator test writes all three history cases. See [the full grouped analysis, prior-fix status and phone checklist](docs/catalog-check-0.62.17.md).

Two APK stages reproduced offline. Toonz 1.6.8 calls Node.siblingIndex followed by Element.insertChildren. Both now work on same-document nodes, including text and comments. Cross-document adoption and Element.before(Node) remain open. The Draw Play 1.6.0 calls android.text.Html.escapeHtml for a hover caption. Its pages result now includes the image and escaped caption. Fixtures for both use published APKs and made-up responses. Manga Ball's existing exact-APK rating test remains the offline reference.

Ask for a fresh build 173 catalog export after the device checks. Start with Manga Ball details and chapters, Toonz Popular and The Draw Play pages. No live reading audit was run. For independent offline work, pick Element.before(Node) for PornhwaDB Reader or the Windows-31J decoder for DLsite. Use the fresh export to decide which earlier fixes need another trace.

## Previous checkpoint — build 172

- `0.62.17` / build 172 (see `BUILD_STATUS.md`) carries the fixes from the
  user's English *Check the catalog* export of 0.62.16. Offline probes
  (`debug_source_probe`, fixtures under the scratchpad) confirmed each fix:
  Coolmic page decryption, Kemono Café, Clown Corps, Pepper&Carrot eachCount,
  the Guya family, Pixiv details, PandaChaika, KillSixBillionDemons and
  Everia.club extra pages. Later commits on the same build: nullable members
  for bundled kotlinx-protobuf (Manga UP!/Manga Million/BookWalker; test
  `bundled_protobuf_reads_absent_nullable_members_as_null`), named
  missing-field errors, `Headers` as `Iterable<Pair>` (Comikey), AES/CTR
  `Okio.cipherSource` (Philia Scans). IPA: CI run 47568186362 on `bc5a728`, artifact 15954116125.
  - Nullability: `getNullable` returns its argument, except while
    `element_descriptor` lists `childSerializers()`; then it hands out marked
    copies, and the member's descriptor comes back as a copy whose serial
    name ends in `?` (`descriptor_nullable`, `base_name` in
    `serialization_compat.rs`).
- **Open from that export (runtime side):**
  - *Lunar Manga* reads pages through androidx.webkit: `addDocumentStartJavaScript`,
    `addWebMessageListener` and `JsReplyProxy`, reached via
    `WebView.getWebViewClassLoader()` and `java.lang.reflect.Proxy`. The bridge
    has none of these, so the reader script never reports back and the read
    times out. It needs a bridge feature: document-start scripts and a
    message channel in `App/MangaRuntimeBrowser.swift` plus the boundary
    interfaces in `browser_compat.rs`.
  - *Coomer*: the full `/api/v1/creators` list is larger than the 16 MB
    response cap (Swift `MangaRuntime.swift` and the Rust 16 MB limits in
    `okio_compat`, `okio_peek_compat`, `request_body_compat`, `lib.rs`).
    Raising it means raising all of them together and watching memory.
  - *Kemono*: with the n log n sort a 60,000-creator list fits; a
    100,000-creator list (19 MB) still runs out of the 30M instruction budget
    (most of it is guest comparator calls). The real list is under 16 MB.
  - *Pepper&Carrot* `ProtoBuf.encodeToByteArray`: the patched VM's
    `pb_encode_unsupported` and missing top-level list decoding; it is the
    only failing source that uses it.
  - *emaqi* GCM failure (RSA-OAEP key exchange, then AES-GCM through
    `cipherSource`) and *DLsite* `MS932` (no Shift_JIS decoder in the
    runtime; would need a new crate such as `encoding_rs`) are still open.
  - Not reproducible offline (need the site's real response): Infinite-Scan,
    Leslie&Victims, Mangack, MadaraDex, DC Universe Infinite, HNI-Scantrad.
    0.62.17 names the missing method or class in runtime gaps, so the next
    export should say what they need.
- **VM quirks found this round** (worked around from `src/`, not in the
  patched VM): `filled-new-array` stores a null element as `Int(0)`
  (`vararg_null_compat.rs` rewrites them in vararg collection builders); the
  primitive serializers return unboxed values from an `Object` method
  (`serialization_elements_compat.rs::box_contents` boxes decoded map and list
  contents); `CollectionsKt.sortedWith`/`sortWith` were insertion sorts
  (`kotlin_helpers_compat.rs` registers the merge sort); `LruCache` was a stub
  (`lru_cache_compat.rs`).

- `0.62.16` / build 171 was the previous checkpoint (see `BUILD_STATUS.md`); every
  CI job passed in [run 47543510951](https://github.com/goon-123/AnimeCompanion/actions/runs/47543510951)
  ([unsigned IPA](https://github.com/goon-123/AnimeCompanion/actions/runs/47543510951/artifacts/15942969268)). The
  user tested 0.62.15 on a phone: Check sources read 7 of 8; 無限動漫 failed
  "0話 has no pages" (fixed, below); MangaBall's **Popular** tab fails while
  Latest works.
- **MangaBall Popular is still open.** The app and runtime send the same
  request for both tabs except `sort_by=views`, and the extension parses
  realistic popular data offline (missing names, slugs, covers). The cloud
  gets a Cloudflare 403 from mangaball.net, so it cannot be reproduced here.
  Likely website-side (a slow "views" sort hitting the 20 s request limit, or
  a server error). Ask the user for the on-screen error or a Check sources
  export: 0.62.16 now reports the HTTP status / timeout instead of the
  generic "could not run" message.
- **QuickJS** (`src/quickjs_compat.rs`, overrides the pinned bridge):
  `evaluate`/`execute` return app.cash.quickjs's Java types (String, boxed
  Boolean/Integer/Double, arrays as `Object[]`, null otherwise), raise
  `QuickJsException` for script errors, and stop after 20 s. The old bridge
  turned every array into null, which broke ComicABC's page list. Test:
  `collection_extension_tests::comicabc_*` now reads pages.
- **Failure origins.** `src/diagnostics.rs::guest_failure` sorts uncaught
  extension exceptions into `runtimeGap` (NoSuchMethodError and similar,
  runtime crashes, other resolution errors), `httpStatus` (message
  "HTTP error N"), `network` (timeouts, DNS, TLS) and `sourceError`
  (everything else: exception class, plus a short reader-facing sentence only
  when it has no URL, query, token or long code). In Swift,
  `MangaFailureOrigin.of(_:)` (AnimeCore, `MangaRuntimeIssue.swift`) maps any
  error to aniNext / website / source / connection / unknown. The host now
  records website HTTP errors as `MangaRuntimeIssue(kind: "httpStatus")` and
  prefers them over the parse failure that follows, unless the runtime itself
  reported a gap. Check records store `origin`; reports group by it.
- **Sources page** (`MangaInstalledSourcesView`, `MangaSourceManagement.swift`):
  tabs are `read` and `extensions` (old stored values "manage"/"add" map to
  extensions). `MangaExtensionsPanel` is one list with filter chips and a
  Select mode; `MangaExtensionSelectionBar` sits in the page's bottom safe
  area. Store gained `remove(_ ids:)`, `setEnabled(_ ids:_:)`,
  `updateAll(includeAdult:only:)` and `bulkProgress`.
- **Check the catalog** (`App/MangaCatalogCheck.swift`): `store.temporaryPackage`
  downloads, verifies and inspects a catalog APK without saving it;
  `MangaTemporarySource` runs the reader's calls on it with default settings.
  Results live in `Application Support/manga-catalog-check.json`, keyed
  `package/sourceID`, and a source counts as checked only for the catalog's
  current version. The screen keeps the device awake while running. It never
  solves verification; those sources are marked.
- **Swift MangaRuntimeTests now finish** (133 tests in about 90 s) in the
  `Swift manga runtime tests` job, thanks to the per-test time limits. Run
  47539052550 found two stale fixtures (MangaBall still on mangaball.com,
  ProComic paging by 50 instead of 12), fixed in `f1a98de`.
  `BrowserExtensionRuntimeTests.testRealBrowserExtensionsReturnCatalogsThroughWebKitAndTheCBridge`
  is flaky on CI (WebKit process start); it passes on its retry.
- The UI suites (`reader`, `layout`, Explore) still fail on Home/Explore
  identifiers unrelated to manga; see the Codex checkpoint below.
- Jinmantiantang moved to 1.6.66. It is a rewrite on the app API: an
  AES-encrypted server list, `Token`/`Tokenparam` headers, and AES-ECB
  responses keyed by the request timestamp. The runtime fix it needed:
  `Cipher.init(mode, key, null)` threw a NullPointerException, so every
  extension using Keiyoushi's `aesEcb()` helper failed to decrypt
  (`src/security_compat.rs::cipher_init_spec`). Test:
  `java_kotlin_extension_tests::jinman_app_api_with_encrypted_server_list_and_responses`.
  The Swift test only checks settings now (a fixed response table cannot
  serve time-keyed encrypted answers).
- Mangapill 1.4.9 and Akuma 1.4.10 stay: they are dexvm's own fixtures for
  the classic 1.4 extension API (`tests::loads_both_extension_generations_*`).
  Their current versions are pinned beside them with their own tests:
  `network_extension_tests::mangapill_current_trending_details_chapters_and_reader`
  (1.6.1) and `network_extension_tests::akuma_current_csrf_search_details_and_lazy_reader`
  (1.6.11; CSRF token fetched inside an interceptor, OkHttp query encoding,
  lazy page images; the DDoS-Guard cookie path is deliberately not exercised).
- Requests leave the runtime in OkHttp's form (`lib.rs::network_url`): no
  fragment, and a bare `https://host` becomes `https://host/`. A check that
  logged every URL the Rust tests request (temporary `MANGA_LOG_URLS` hook in
  `execute`'s `set_http`, not committed) against every Swift fixture key found
  only these two mismatches (Dynasty Scans, Flame Comics), now fixed.
- Open: a `SwitchPreferenceCompat` with no key and only a change listener
  (Jinmantiantang's "立即签到" check-in button) is reported as
  `control: "unsupported"`, so the app cannot show it as a button.

## Codex checkpoint for Claude — 0.62.15 / build 170

Codex continued from `ce02e55` on `claude/0.62.6`. The test candidate
includes Claude's runtime changes and updated fixtures. The app and Safari
extension version stamps are aligned. The language picker from the earlier
work is already on this branch.

The build and native checks for `1342d51` run in
[GitHub Actions run 47488240305](https://github.com/goon-123/AnimeCompanion/actions/runs/47488240305).
The native runtime build, C-bridge tests, and IPA packaging passed. The
[unsigned IPA artifact](https://github.com/goon-123/AnimeCompanion/actions/runs/47488240305/artifacts/15921525905)
contains version 0.62.15 / build 170 for iPhone and iPad on iOS 17 or later.
Codex verified the GitHub ZIP digest, IPA integrity, and app metadata.
IPA SHA-256 is
`7f9cc0c6c4d913448c19545332fed6235be597201053c5a029f1a44aefb54331`.

The iPad reader and both layout simulator jobs timed out. Explore UI also
failed. The IPA is ready for a device test while simulator coverage remains
incomplete. Check the native fixture tests for request URL mismatches when
the Swift suites can finish. The follow-up audit test uses HentaiNexus
1.6.22, the current pinned APK. All 23 audit-script tests pass with that fixture.

The local runtime rerun passed 279 tests. Four opt-in probes stayed skipped.
The focused offline audit of catalog `84bc090` verified the nine updated
APKs, enumerated all 15 source IDs, and completed all 129 probes. Five
sources have exact-APK reading-flow evidence from owned fixtures.

On device, try MangaBall with English selected in the install prompt and
check that only the selected languages appear. Then try Toonily's Filters
Reset and use **Check sources** for the sources listed below. The next
runtime work is to update the remaining pinned fixtures and refresh the
offline catalog audit after CI passes.

## Goal and standing rules

- Goal: run every Keiyoushi (Tachiyomi/Mihon) manga extension on iOS through the
  on-device runtime in `Tools/MangaRuntime` (a Rust Dalvik VM, `dexvm`, plus
  compatibility natives). Keep the in-app compatibility badges current.
- The user tests on their phone. Keep a "what to test" list for them (below, and
  on the plan page: https://claude.ai/artifact/6smN7hvr7q4j27XzKKZiLa).
- At an IPA checkpoint, update this handoff with the build commit and
  workflow link, verification results, device test list, and next step.
- Do not open pull requests unless asked. Commit and push to `claude/0.62.6`.
- Never bypass Cloudflare, Turnstile or captchas. Since build 235 a website's
  check may run by itself in a real web view (`MangaAutoVerifier`); taps and
  puzzles stay the user's.
- Do not run the live reading audit (requests to real manga sites) without the
  user's explicit OK. It has not been given. Offline tests only.
- Do not edit `Tools/MangaRuntime/target/patched-dexvm` (generated by
  `scripts/prepare-manga-interpreter.py`). Override or add natives from the
  crate's own `Tools/MangaRuntime/src/*.rs` files instead.

## How to build and test

```sh
# Runtime (Linux works): fixtures must be present first
scripts/test-manga-runtime.sh            # prepares the VM, copies/validates fixture APKs, runs tests
cd Tools/MangaRuntime
MANGA_TEST_APK_DIR=$PWD/target/fixtures cargo test -q --lib
cargo fmt && cargo clippy --all-targets -- -D warnings

# Audit script tests
python3 -m unittest discover -s scripts/tests -p test_manga_audit.py

# iOS app, Swift runtime tests and UI tests: macOS only, so they run in CI
gh workflow run ios-build.yml --ref claude/0.62.6 -R goon-123/AnimeCompanion -f run_ui_tests=true
#   (a new dispatch cancels the run in progress; a push does not start one)

# Catalog audit that refreshes the badges (offline probes)
gh workflow run manga-compatibility-audit.yml --ref claude/0.62.6 -f catalog_ref=latest
```

Swift tests in `Tests/MangaRuntimeTests` cannot run on Linux. They mirror the
Rust tests but match request URLs exactly (query stripped), so check CI after
any change to URL handling.

## Done in this session

- `77d6c25` (0.62.14, build 169) **Check sources**: Sources tab card that reads a
  chapter end to end from each listed source, one at a time, with retry and a
  shareable report (`App/MangaSourceBatchCheck.swift`).
- `2a6f6bd` 48 test fixtures moved to the catalog's current APKs. Runtime gained
  `kotlin.comparisons.minOf`, `withTimeoutOrNull`, `Deferred.join`,
  TypeIntrinsics collection casts and `JsonTransformingSerializer`. The audit
  also lists each source's search filters.
- Latest commit (this handoff):
  - Moved to current versions, with tests and owned fixtures updated:
    Hiperdex 1.6.92 (single tRPC calls instead of batched), Komga 1.6.76
    (`POST /api/v1/series/list`), MangaFox.fun 1.6.41 (GraphQL at
    `$baseUrl/graphql`), HentaiNexus 1.6.22 (author and artist split),
    WeebCentral 1.6.27 (image `Host` header), Rawkuma 1.6.44
    (`section[data-image-data]`), ComicABC 1.6.2 (`.cu-card` markup),
    WebComics 1.6.14 (Nuxt payload), Toonily 1.6.81 (MadaraNoAjax archive pages).
  - New `src/url_resolve_compat.rs`: one RFC 3986 resolver for OkHttp
    `HttpUrl.resolve` / `newBuilder(String)` and jsoup `abs:` / `absUrl`. The VM
    dropped trailing slashes (`/serie/` became `/serie`), resolved `?page=2`
    against the directory, and turned `data:` URLs into paths.
  - `coroutineScope { }` now owns a job (`src/coroutine_compat.rs`): a failed
    `async` child cancels the scope, the scope rethrows the child's exception,
    and the caller's job is untouched. Before, a failure caught by the source's
    own `try`/`catch` still failed the enclosing `launch`.
  - `okio.BufferedSource.close()` (also InflaterSource, CipherSource) is a no-op
    native, so `source().buffer().use { }` works.
  - Together these make KeiSource's fetched filters work: the first sheet shows
    "Tap 'Reset' to load filters", the background fetch caches the genre list
    in the source's cache folder, and Reset shows Genres and Tags.
    Test: `filter_tests::keiyoushi_fetched_filters_show_a_hint_then_load_from_the_cache_on_reset`.
  - `scripts/move-manga-fixture-pin.py` moves one fixture to a newer APK.
  - Results: 279 Rust runtime tests pass, audit tests pass.

## Claude's original next steps

The Codex checkpoint above records the follow-through on items 1 and 2.

1. **Start a CI build for the latest commit** and check the Swift
   `MangaRuntimeTests`. The URL resolver now keeps trailing slashes and empty
   path segments as real OkHttp does. Any Swift fixture map keyed on the old,
   slash-less URL will miss (HTTP 404 from the fixture host). Fix such keys to
   the URL the source really requests. The Toonily keys are already updated.
   That check was in progress when the session stopped.
   CI run `47484763776` (commit `2a6f6bd`): the build and all non-UI jobs
   passed, including "On-device extension runtime regressions"; the UI jobs
   were still running. Check them with
   `gh run view 47484763776 -R goon-123/AnimeCompanion`.
2. Bump the version (`project.yml` MARKETING_VERSION/CURRENT_PROJECT_VERSION,
   `SafariExtension/Resources/manifest.json`, a `BUILD_STATUS.md` entry) to
   0.62.15 / 170 and build the IPA for the user, then update the plan page's
   stamp and test list.
3. Remaining fixtures on old versions (the newest APKs differ too much for the
   current tests):
   - Mangapill and Akuma: done (classic 1.4 pins kept, 1.6 pins added).
   - Jinmantiantang: done (1.6.66).
   - Comix 1.6.54: 1.6.68 is a rewrite with a signed and encrypted API behind
     Turnstile. Keep the old pin. Do not automate the verification.
   Source code: `https://raw.githubusercontent.com/keiyoushi/extensions-source/main/src/<lang>/<name>/src/eu/kanade/tachiyomi/extension/<lang>/<name>/<File>.kt`
   (shared bases: `lib-multisrc/<name>/src/eu/kanade/tachiyomi/multisrc/<name>/`,
   KeiSource: `core/src/main/kotlin/keiyoushi/source/KeiSource.kt`). APKs:
   GitHub releases of `keiyoushi/extensions`.
4. Run the compatibility audit workflow to refresh the badges and evidence once
   CI is green.
5. Deferred: Epsilon Scan (its module needs virtual display capture and touch
   input).

## Things that are easy to get wrong

- New Keiyoushi APKs are R8-minified. Only methods that override the
  Tachiyomi API (`HttpSource`, `getFilterList()`, ...) keep their names.
  KeiSource helpers such as `getFilterList(JsonElement)` are renamed. Call
  the public API.
- The VM resolves methods along the class chain only, not through interfaces.
  An object whose class lacks a native (for example `close()` on
  `okio.BufferedSource`) stops on the abstract interface method.
- To wrap a VM native, read the original with
  `vm.natives.get(&(class, name, sig))` and keep it under an alias name before
  registering yours (see `url_resolve_compat::wrap`).
- Compat modules are installed in order in `src/lib.rs` (the block of
  `*_compat::install` calls). Later installs override earlier natives.
- zstd (`com.squareup.zstd.okio.OkioZstd`) is an identity pass-through. That is
  fine for a source's private cache.
- The file sandbox only allows the per-source cache folder the app passes as
  `cacheDirectory`. Tests use a temp folder (`filter_tests::run`).

## What the user should test on the phone (0.62.16 / build 171)

- **Sources page**: two tabs, *Sources* and *Extensions*. In Extensions, try
  the filter chips, then **Select** a few installed extensions and use
  Turn off, Turn on and Remove from the bottom bar (Remove asks first).
- **Check the catalog** (Extensions tab): pick a language, start, stop after
  a few sources, then Continue. Share the results; failures are grouped by
  AniNext side / Website side / Source side / Your connection.
- **Check sources** on the Sources tab: each failure now names who can fix it.
- **無限動漫 (ComicABC)**: open a chapter; pages load.
- **MangaBall Popular**: note the exact error shown (or run Check sources on
  MangaBall and share it). It should now say an HTTP status or a timeout.
- Jinmantiantang 1.6.66, Mangapill 1.6.1, Akuma 1.6.11 read a chapter.
- **Filters**: Toonily's first open says "Tap 'Reset' to load filters"; Reset
  shows Genres and Tags.
