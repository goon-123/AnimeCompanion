import SwiftUI
import AnimeCore

// The sliders button's sheet: covers per row, order, what covers say and the
// tools of one part of My Library. It covers the lower part of the screen, so
// every change shows on the wall above it at once.

struct LibraryControls: View {
    @ObservedObject var page: LibraryPageState
    /// The library's window is iPad-wide; the sheet itself may not be.
    let regular: Bool
    /// Switching parts rebuilds the pane this sheet belongs to, so it waits until the sheet closes.
    let switchesLater: Bool
    @AppStorage(LibrarySection.storageKey) private var mode = LibrarySection.all.rawValue
    @State private var section: LibrarySection
    @State private var detent = Self.half
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var underline
    static let half = PresentationDetent.fraction(0.74)
    init(page: LibraryPageState, section: LibrarySection, regular: Bool, switchesLater: Bool) {
        self.page = page; self.regular = regular; self.switchesLater = switchesLater
        _section = State(initialValue: section)
    }

    var body: some View {
        AppNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    LibraryColumnsControl(collection: section.collection, regular: regular)
                    order
                    if section == .saved { SavedFilterControl() }
                    LibraryCoverControl(collection: section.collection)
                    ControlsGroup(title: "Layout") {
                        MangaBakaFlowLayout(spacing: 8) {
                            ControlsChip(title: "Wall of covers (iPad)", selected: true) {}.accessibilityIdentifier("library-look-wall")
                            ControlsChip(title: "Shelves (iPhone)", selected: false) { page.shelves.wrappedValue = true }.accessibilityIdentifier("library-look-shelves")
                        }
                    }
                    LibraryMoreControls(section: section, page: page)
                }.id(section).padding(.horizontal, Spotlight.margin).padding(.top, 22).padding(.bottom, 34)
                    .frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            // Before the heading joins it, so the heading's buttons keep their own names.
            .accessibilityIdentifier("library-controls-page")
            .safeAreaInset(edge: .top, spacing: 0) { heading }
            .background(Theme.surface.ignoresSafeArea())
            .navigationTitle("Library controls").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .navigationBar)
        }
        .presentationDetents([Self.half, .large], selection: $detent).presentationDragIndicator(.visible).presentationCornerRadius(30)
        .presentationBackgroundInteraction(.enabled(upThrough: Self.half)).presentationContentInteraction(.scrolls)
        .presentationBackground(Theme.surface)
        .onChange(of: mode) { _, value in if !switchesLater, let value = LibrarySection(rawValue: value), value != section { section = value } }
    }
    @ViewBuilder private var order: some View {
        switch section {
        case .all: ReadingOrderControl(scope: .combined)
        case .anime: AnimeOrderControl()
        case .written: ReadingOrderControl(scope: .reading)
        case .saved: SavedOrderControl()
        }
    }
    private var heading: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("My Library").narrowText(32, relativeTo: .title).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                Button { page.controls = false } label: {
                    Text("Done").font(.callout.weight(.semibold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 20).frame(minHeight: 44)
                        .background(Theme.accent, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(SheetTapStyle()).accessibilityIdentifier("library-controls-done")
            }.padding(.horizontal, Spotlight.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) { ForEach(LibrarySection.allCases) { tab($0) } }.padding(.horizontal, Spotlight.margin - 10)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.top, 24).frame(maxWidth: 740).frame(maxWidth: .infinity)
        .background(alignment: .bottom) { Theme.surface.overlay(alignment: .bottom) { Spotlight.line.frame(height: 1) }.ignoresSafeArea(edges: .top) }
    }
    private func tab(_ value: LibrarySection) -> some View {
        let selected = value == section
        return Button {
            withAnimation(AppMotion.catalogSwitch(reduceMotion)) { section = value }
            if switchesLater { page.nextSection = value } else { mode = value.rawValue }
        } label: {
            Text(value.title).narrowText(21, relativeTo: .body).lineLimit(1).fixedSize()
                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.55))
                .padding(.horizontal, 10).frame(minHeight: 44)
                .overlay(alignment: .bottom) {
                    if selected { Capsule().fill(Theme.accent).frame(height: 3).padding(.horizontal, 10).matchedGeometryEffect(id: "tab", in: underline) }
                }.contentShape(Rectangle())
        }.buttonStyle(SheetTapStyle()).accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier("library-controls-" + value.rawValue)
    }
}

extension LibrarySection {
    /// Where this part keeps its own layout, covers per row and cover details.
    var collection: SeriesCollection {
        switch self { case .all: return .libraryAll; case .anime: return .libraryAnime; case .written: return .libraryReading; case .saved: return .saved }
    }
}

// MARK: Parts

/// A button in a sheet that scrolls. On iOS 18 a normal button there also fires
/// when a finger that lands on it scrolls the sheet, so this one waits for a
/// real tap: a finger that moves is scrolling.
struct SheetTapStyle: PrimitiveButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled ? 1 : 0.4)
            .onTapGesture { if enabled { configuration.trigger() } }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            .accessibilityAction { if enabled { configuration.trigger() } }
    }
}

/// The same for a button that keeps a system look, such as `.borderedProminent`:
/// the button is drawn and read aloud as usual, and a clear layer takes the tap.
struct SheetTap<Look: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let look: Look
    @Environment(\.isEnabled) private var enabled
    init(_ look: Look) { self.look = look }
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration).buttonStyle(look).overlay {
            if enabled {
                Color.clear.contentShape(Rectangle()).onTapGesture { configuration.trigger() }.accessibilityHidden(true)
            }
        }
    }
}

/// A heading, sometimes with a link beside it, over the choices it names.
struct ControlsGroup<Link: View, Content: View>: View {
    let title: String
    @ViewBuilder let link: () -> Link
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).narrowText(20, relativeTo: .headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                link()
            }.frame(minHeight: 36)
            content()
        }
    }
}
extension ControlsGroup where Link == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) { self.init(title: title, link: { EmptyView() }, content: content) }
}

private struct ControlsLink: View {
    let title: String
    let symbol: String
    var body: some View {
        Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1).fixedSize()
            .frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// One choice. Several can be on where it shows a check mark.
struct ControlsChip: View {
    let title: String
    var count: Int? = nil
    let selected: Bool
    var checks = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if checks && selected { Image(systemName: "checkmark").font(.footnote.weight(.bold)).accessibilityHidden(true) }
                Text(title)
                if let count { Text(count, format: .number.grouping(.never)).fontWeight(.regular).opacity(0.62) }
            }
            .font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(selected ? Theme.onAccent : Color.primary)
            .padding(.horizontal, 15).frame(minHeight: 44)
            .background(selected ? Theme.accent : Color.primary.opacity(0.085), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }.buttonStyle(SheetTapStyle()).accessibilityLabel(title).accessibilityValue(count.map { "\($0)" } ?? "").accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ControlsRow: View {
    let title: String
    let symbol: String
    var value: String? = nil
    var opens = true
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 18, weight: .regular)).foregroundStyle(Theme.accent).frame(width: 26).accessibilityHidden(true)
            Text(title).font(.body).foregroundStyle(.primary).multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail) }
            if opens { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
        }.frame(minHeight: 51).overlay(alignment: .bottom) { Spotlight.line.frame(height: 1) }.contentShape(Rectangle())
    }
}

// MARK: Covers per row

/// How many covers stand in a row, or a list instead.
private struct LibraryColumnsControl: View {
    private var layout: SeriesLayoutChoice
    private var density: SeriesGridDensity
    private let collection: SeriesCollection
    @ObservedObject private var widths = SeriesGridWidths.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(collection: SeriesCollection, regular: Bool) {
        self.collection = collection
        layout = SeriesLayoutChoice(collection); density = SeriesGridDensity(collection, regular: regular)
    }
    var body: some View {
        ControlsGroup(title: layout.isGrid ? "Covers per row" : "Shown as a list") {
            Button { change { layout.mode = layout.isGrid ? .list : .grid } } label: {
                ControlsLink(title: layout.isGrid ? "Show as a list" : "Show covers", symbol: layout.isGrid ? "list.bullet" : "square.grid.2x2")
            }.buttonStyle(SheetTapStyle()).accessibilityIdentifier("library-layout-switch")
        } content: {
            let counts = [0] + Array(density.choices(width: widths.widths[collection]))
            if counts.count <= 6 { HStack(spacing: 8) { ForEach(counts, id: \.self) { tile($0).frame(maxWidth: .infinity) } } }
            else { MangaBakaFlowLayout(spacing: 8) { ForEach(counts, id: \.self) { tile($0).frame(width: 66) } } }
        }.sensoryFeedback(.selection, trigger: density.preferred).sensoryFeedback(.selection, trigger: layout.mode)
    }
    private func tile(_ count: Int) -> some View {
        let selected = layout.isGrid && density.preferred == count
        return Button { change { if !layout.isGrid { layout.mode = .grid }; density.set(count) } } label: {
            VStack(spacing: 7) {
                if count == 0 { Image(systemName: "square.grid.2x2").font(.system(size: 17, weight: .medium)).frame(height: 24) }
                else { LibraryColumnsPicture(count: count).frame(width: 34, height: 24) }
                Text(count == 0 ? "Auto" : "\(count)").font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? Theme.onAccent : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(selected ? Theme.accent : Color.primary.opacity(0.085), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }.buttonStyle(SheetTapStyle()).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityLabel(count == 0 ? "Automatic covers per row" : "\(count) covers per row")
            .accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier("\(prefix)-column-option-\(count)")
    }
    private var prefix: String {
        switch collection { case .libraryAll: return "combined-library"; case .libraryReading: return "reading-library"; case .saved: return "saved-series"; default: return "library" }
    }
    private func change(_ action: () -> Void) { withAnimation(.snappy(duration: reduceMotion ? 0.12 : 0.32), action) }
}

/// Little covers, as many as the choice puts in a row.
private struct LibraryColumnsPicture: View {
    let count: Int
    var body: some View {
        let rows = count > 3 ? 2 : 1
        VStack(spacing: 2.5) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 2.5) { ForEach(0..<count, id: \.self) { _ in RoundedRectangle(cornerRadius: count > 5 ? 1 : 2).frame(maxWidth: .infinity) } }
            }
        }.accessibilityHidden(true)
    }
}

// MARK: Order

private struct AnimeOrderControl: View {
    @AppStorage(AnimeLibrarySort.storageKey) private var saved = AnimeLibrarySort.airing.rawValue
    @AppStorage(AnimeLibrarySort.reversedKey) private var reversed = false
    private var sort: AnimeLibrarySort { AnimeLibrarySort(rawValue: saved) ?? .airing }
    var body: some View {
        LibraryOrderControl(orders: AnimeLibrarySort.allCases.map(\.rawValue), chosen: sort.rawValue, direction: sort.directionLabel(reversed: reversed)) {
            saved = $0; reversed = false
        } turn: { reversed.toggle() }
    }
}

private struct ReadingOrderControl: View {
    let scope: LibraryScope
    @AppStorage private var saved: String
    @AppStorage private var ascending: Bool
    init(scope: LibraryScope) {
        self.scope = scope
        let key = scope == .combined ? "combined.library" : "mangabaka.library"
        let usual: ReadingLibrarySort = scope == .combined ? .title : .updated
        _saved = AppStorage(wrappedValue: usual.rawValue, key + ".sort")
        _ascending = AppStorage(wrappedValue: usual.defaultAscending, key + ".ascending")
    }
    private var sort: ReadingLibrarySort { ReadingLibrarySort(rawValue: saved) ?? (scope == .combined ? .title : .updated) }
    var body: some View {
        LibraryOrderControl(orders: ReadingLibrarySort.allCases.filter { scope != .combined || $0 != .volumes }.map(\.rawValue),
                            chosen: sort.rawValue, direction: sort.directionLabel(ascending: ascending)) {
            saved = $0; ascending = ReadingLibrarySort(rawValue: $0)?.defaultAscending ?? false
        } turn: { ascending.toggle() }
    }
}

private struct SavedOrderControl: View {
    @AppStorage(SavedSeriesOrder.storageKey) private var order = SavedSeriesOrder.recent
    @AppStorage(SavedSeriesOrder.reversedKey) private var reversed = false
    var body: some View {
        LibraryOrderControl(orders: SavedSeriesOrder.allCases.map(\.rawValue), chosen: order.rawValue, direction: order.directionLabel(reversed: reversed)) {
            order = SavedSeriesOrder(rawValue: $0) ?? .recent; reversed = false
        } turn: { reversed.toggle() }
    }
}

private struct LibraryOrderControl: View {
    let orders: [String]
    let chosen: String
    let direction: String
    let choose: (String) -> Void
    /// The other way round.
    let turn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ControlsGroup(title: "Order") {
            Button { withAnimation(AppMotion.content(reduceMotion), turn) } label: { ControlsLink(title: direction, symbol: "arrow.up.arrow.down") }
                .buttonStyle(SheetTapStyle()).accessibilityLabel("Direction").accessibilityValue(direction).accessibilityHint("Turns the order around")
                .accessibilityIdentifier("library-order-direction")
        } content: {
            MangaBakaFlowLayout(spacing: 8) {
                ForEach(orders, id: \.self) { order in
                    ControlsChip(title: order, selected: order == chosen) {
                        guard order != chosen else { return }
                        withAnimation(AppMotion.content(reduceMotion)) { choose(order) }
                    }.accessibilityIdentifier("library-order-" + order)
                }
            }
        }.sensoryFeedback(.selection, trigger: chosen + direction)
    }
}

// MARK: Which saved series

private struct SavedFilterControl: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @EnvironmentObject private var preferences: AppStore
    @AppStorage(SavedSeriesFilter.storageKey) private var filter = SavedSeriesFilter.all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let library = SavedLibrary(reading: reading, account: account, links: links, showMature: preferences.mangaBakaContent.allowsMatureSources)
        ControlsGroup(title: "Show") {
            MangaBakaFlowLayout(spacing: 8) {
                ForEach(SavedSeriesFilter.allCases) { value in
                    ControlsChip(title: value.rawValue, count: value == .duplicates ? catalog.pairs(in: library.entries).count : library.count(value), selected: filter == value) {
                        withAnimation(AppMotion.content(reduceMotion)) { filter = value }
                    }.accessibilityIdentifier("saved-filter-" + value.rawValue)
                }
            }
        }.sensoryFeedback(.selection, trigger: filter)
    }
}

// MARK: What covers say

private struct LibraryCoverControl: View {
    private let collection: SeriesCollection
    private var layout: SeriesLayoutChoice
    private var posters = PosterPreferences(.library)
    @AppStorage private var saved: String
    init(collection: SeriesCollection) {
        self.collection = collection
        layout = SeriesLayoutChoice(collection)
        _saved = AppStorage(wrappedValue: "", CoverDetails.key(collection))
    }
    private var details: CoverDetails { CoverDetails(collection, saved: saved) }
    var body: some View {
        if layout.isGrid {
            ControlsGroup(title: "On each cover") {
                MangaBakaFlowLayout(spacing: 8) {
                    ForEach(CoverDetails.offered(collection)) { detail in
                        ControlsChip(title: CoverDetails.title(detail, in: collection), selected: details.shows(detail), checks: true) {
                            var next = details
                            next.set(detail, !next.shows(detail)); saved = next.saved
                        }.accessibilityIdentifier("library-cover-" + detail.rawValue)
                    }
                }
            }.sensoryFeedback(.selection, trigger: saved)
        } else {
            ControlsGroup(title: "Cover width in lists") {
                HStack(spacing: 14) {
                    Slider(value: posters.$listWidth, in: 60...240, step: 4).tint(Theme.accent).accessibilityLabel("Cover width in lists")
                    Text("\(Int(posters.listWidth)) pt").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 54, alignment: .trailing)
                }.frame(minHeight: 44)
            }
        }
    }
}

// MARK: More

private struct LibraryMoreControls: View {
    let section: LibrarySection
    @ObservedObject var page: LibraryPageState
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var categories: SavedCategoryStore
    @AppStorage(LibraryViewPresets.storageKey) private var presets = ""
    @Environment(\.stackNavigator) private var navigator

    var body: some View {
        ControlsGroup(title: section == .saved ? "Tools" : "More") {
            VStack(spacing: 0) {
                Spotlight.line.frame(height: 1)
                switch section {
                case .all: all
                case .anime: animeRows
                case .written: books_
                case .saved: saved
                }
                row("Display options", "rectangle.grid.2x2", .displayOptions).accessibilityIdentifier("library-display-options")
                row("Account and settings", "gearshape", .settings).accessibilityIdentifier("library-settings")
            }
            footnote.font(.footnote).foregroundStyle(.secondary).padding(.top, 14)
        }
    }
    @ViewBuilder private var all: some View {
        Button { navigator?.open { LibrarySavedViewsPage(page: page) } } label: {
            ControlsRow(title: "Saved views", symbol: "bookmark", value: LibraryViewPresets(saved: presets).items.count.formatted())
        }.buttonStyle(SheetTapStyle()).accessibilityIdentifier("library-saved-views")
        LibraryOpensOnRow(scope: .combined)
        ratings
        if anime.isSignedIn || books.connected {
            row(!books.connected ? "Sync with AniList" : anime.isSignedIn ? "Sync both lists" : "Sync with MangaBaka", "arrow.clockwise", .sync).accessibilityIdentifier("library-sync")
        }
    }
    @ViewBuilder private var animeRows: some View {
        LibraryOpensOnRow(scope: .anime)
        row("TorBox files", "folder", .torBox).accessibilityIdentifier("library-torbox-files")
        if anime.isSignedIn { row("Sync with AniList", "arrow.clockwise", .sync, value: ago(anime.savedAt)).accessibilityIdentifier("library-sync") }
    }
    @ViewBuilder private var books_: some View {
        LibraryOpensOnRow(scope: .reading)
        ratings
        if books.connected { row("Sync with MangaBaka", "arrow.clockwise", .sync, value: ago(books.librarySyncedAt)).accessibilityIdentifier("library-sync") }
        else { row("Connect MangaBaka", "person.crop.circle.badge.plus", .connectReading) }
    }
    @ViewBuilder private var saved: some View {
        let library = SavedLibrary(reading: reading, account: books, links: links, showMature: anime.mangaBakaContent.allowsMatureSources)
        let missing = library.count(.notInList)
        row("Select series", "checkmark.circle", .select).disabled(library.entries.isEmpty)
        row("Edit categories", "folder", .categories, value: categories.categories.isEmpty ? nil : "\(categories.categories.count)")
            .accessibilityIdentifier("saved-series-edit-categories")
        row("Reading history", "clock.arrow.circlepath", .history).accessibilityIdentifier("saved-series-history")
        row("Installed sources", "puzzlepiece.extension", .sources, value: "\(sourceCount)").accessibilityIdentifier("saved-series-sources")
        row("Search installed sources", "magnifyingglass", .searchSources).accessibilityIdentifier("saved-series-search-sources")
        row("Manage sources", "square.stack.3d.up", .manageSources).accessibilityIdentifier("saved-series-manage-sources")
        row("Check MangaBaka list", "link", .checkList, value: missing > 0 ? "\(missing) missing" : nil).accessibilityIdentifier("saved-series-check-list")
        row("Migrate series", "arrow.left.arrow.right", .migrate).accessibilityIdentifier("saved-series-migrate")
        row("Import from Tachimanga", "square.and.arrow.down", .importLibrary).accessibilityIdentifier("saved-series-import-tool")
    }
    private var ratings: some View {
        Button { navigator?.open { MangaBakaContentSettingsView().toolbar(.visible, for: .navigationBar) } } label: {
            ControlsRow(title: "Content ratings", symbol: "eye", value: anime.mangaBakaContent.summary)
        }.buttonStyle(SheetTapStyle()).accessibilityIdentifier("library-content-ratings")
    }
    private var sourceCount: Int {
        let mature = anime.mangaBakaContent.allowsMatureSources
        return extensions.state.installations.filter { $0.enabled && (mature || !$0.descriptor.adult) }.map(\.activeSources.count).reduce(0, +)
    }
    @ViewBuilder private var footnote: some View {
        switch section {
        case .all: Text("Anime progress syncs with AniList. Reading progress syncs with MangaBaka.")
        case .anime: Text("Yellow is behind the original broadcast, green is caught up. Countdowns use the original broadcast. Dub means English audio is out.")
        case .written: Text("Reading progress syncs with MangaBaka.")
        case .saved: Text("Local holds the series saved on this device from your installed sources.")
        }
    }
    private func row(_ title: String, _ symbol: String, _ request: LibraryRequest, value: String? = nil) -> some View {
        Button { page.ask(request) } label: { ControlsRow(title: title, symbol: symbol, value: value) }.buttonStyle(SheetTapStyle())
    }
    private func ago(_ date: Date?) -> String? {
        guard let date else { return nil }
        return Date().timeIntervalSince(date) < 60 ? "Just now" : date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

/// The list this part of the library opens on.
private struct LibraryOpensOnRow: View {
    let scope: LibraryScope
    @AppStorage private var saved: String
    init(scope: LibraryScope) {
        self.scope = scope
        _saved = AppStorage(wrappedValue: scope.initialStatus, scope.defaultStatusKey)
    }
    var body: some View {
        Menu {
            ForEach(scope.statuses) { status in
                MenuChoice(title: status.id == "all" ? "Everything" : status.label, selected: chosen?.id == status.id) { saved = status.id }
                    .accessibilityIdentifier("library-default-choice-" + scope.rawValue + "-" + status.id)
            }
        } label: { ControlsRow(title: "Opens on", symbol: "house", value: chosen.map { $0.id == "all" ? "Everything" : $0.label }) }
            .buttonStyle(.plain).accessibilityIdentifier("library-default-" + scope.rawValue)
    }
    private var chosen: LibraryScope.Status? { scope.statuses.first { $0.id == saved } ?? scope.statuses.first { $0.id == scope.initialStatus } }
}
