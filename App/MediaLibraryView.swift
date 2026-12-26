import SwiftUI
import AnimeCore

/// My Library's parts. Local holds what is saved on this device from
/// installed sources; the others follow AniList and MangaBaka.
enum LibrarySection: String, CaseIterable, Identifiable {
    case all, anime, written, saved
    static let storageKey = "library.mediaSection"
    var id: String { rawValue }
    var title: String {
        switch self { case .all: return "All"; case .anime: return "Anime"; case .written: return "Manga & Novels"; case .saved: return "Local" }
    }
    /// For the bar, where the lists need the room.
    var shortTitle: String { self == .written ? "Manga" : title }
}

struct MediaLibraryView: View {
    @EnvironmentObject private var navigation: AppNavigationStore
    @AppStorage(LibraryLook.storageKey) private var look = ""
    var body: some View { LibrarySections(page: navigation.libraryPage).environment(\.libraryStyle, PhoneDesign.shelves(look) ? .shelves : .wall) }
}

/// The part being shown, its controls, and what they open.
struct LibrarySections: View {
    @ObservedObject var page: LibraryPageState
    /// The part one list belongs to, on a page of its own.
    var fixed: LibrarySection? = nil
    @EnvironmentObject private var navigation: AppNavigationStore
    @AppStorage(LibrarySection.storageKey) private var mode = LibrarySection.all.rawValue
    @AppStorage(LibraryScope.anime.defaultStatusKey) private var animeDefault = LibraryScope.anime.initialStatus
    @AppStorage(LibraryScope.reading.defaultStatusKey) private var readingDefault = LibraryScope.reading.initialStatus
    @AppStorage(LibraryScope.combined.defaultStatusKey) private var combinedDefault = LibraryScope.combined.initialStatus
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.stackNavigator) private var navigator
    @Environment(\.libraryStyle) private var style
    @State private var settings = false
    @State private var sheet: Sheet?
    private enum Sheet: String, Identifiable {
        case display, torBox, sources, connect
        var id: String { rawValue }
    }
    private var section: LibrarySection { fixed ?? LibrarySection(rawValue: mode) ?? .all }

    var body: some View {
        ZStack {
            switch section {
            case .all: CombinedLibraryView(page: page)
            case .anime: LibraryView(page: page)
            case .written: MangaBakaLibraryView(page: page)
            case .saved: SavedSeriesLibraryView(page: page)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .appSettingsSheet(isPresented: $settings)
        .sheet(isPresented: $page.controls, onDismiss: controlsClosed) {
            if style != .wall { PhoneLibraryOptions(page: page, section: section, regular: sizeClass == .regular) }
            else { LibraryControls(page: page, section: section, regular: sizeClass == .regular, switchesLater: rebuildsPane) }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .display: DisplayOptionsView(scope: .library)
            case .torBox: TorBoxFilesView()
            case .sources: MangaExtensionSheet()
            case .connect:
                AppNavigationStack { MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } } }
            }
        }
        .onChange(of: page.request, initial: true) { _, request in if let request { answer(request) } }
        .onChange(of: mode) { _, value in
            guard fixed == nil else { return }
            if let account = TrackingAccount.allCases.first(where: { $0.librarySection == value }) {
                UserDefaults.standard.set(account.rawValue, forKey: TrackingAccount.storageKey)
            }
            page.endSearch()
            let state = navigation.library
            state.path = NavigationPath(); state.detailPath = NavigationPath()
            state.animeID = nil; state.column = .sidebar; state.visibility = .all
        }
        // A new "Opens on" shows at once, as it will the next time.
        .onChange(of: animeDefault) { _, _ in if fixed == nil { page.anime = LibraryStatus(rawValue: LibraryScope.anime.openingStatus()) } }
        .onChange(of: readingDefault) { _, _ in if fixed == nil { page.reading = LibraryScope.reading.openingStatus() } }
        .onChange(of: combinedDefault) { _, _ in if fixed == nil { page.combined = CombinedLibraryStatus(rawValue: LibraryScope.combined.openingStatus()) ?? .active } }
    }
    /// Beside a detail pane only Anime keeps two columns, so changing parts builds this page anew.
    private var rebuildsPane: Bool { PhoneDesign.wide && navigation.tabletLayout == .sideBySide }
    private func controlsClosed() {
        if let look = page.nextLook {
            page.nextLook = nil; page.endSearch()
            UserDefaults.standard.set(look.rawValue, forKey: LibraryLook.storageKey)
        }
        if let next = page.nextSection { page.nextSection = nil; mode = next.rawValue }
        if let pending = page.pending { page.pending = nil; page.request = pending }
        if let opens = page.opens {
            page.opens = nil
            navigator?.open { PhoneLibraryList(section: .all, list: opens.list, query: opens.query) }
        }
    }
    /// What isn't about one part's own list is answered here.
    private func answer(_ request: LibraryRequest) {
        switch request {
        case .displayOptions: sheet = .display
        case .torBox: sheet = .torBox
        case .manageSources: if PhoneDesign.isOn { navigator?.open { PhoneManageSources() } } else { sheet = .sources }
        case .connectReading: sheet = .connect
        case .settings: settings = true
        case .history: navigator?.open(MangaReadingDestination.history)
        case .sources: navigator?.open(MangaReadingDestination.sources)
        case .searchSources: navigator?.open(MangaSearchRoute(titles: []))
        case .sync, .select, .categories, .checkList, .migrate, .importLibrary: return
        }
        page.request = nil
    }
}
