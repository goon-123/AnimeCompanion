import Foundation

/// Every page in Settings that a search result can open.
public enum SettingsPage: String, CaseIterable, Hashable, Sendable {
    // The directory.
    case appearance, reader, library, discovery, sources, storage, accounts
    // Pages inside them.
    case gridDensity, seriesAppearance, navigation, tabletLayout, pageDesigns
    case libraryDefaults, watchTracking
    case homeSections, explore, content, community
    case stremio, torrentExtensions, torBox, player, readingExtensions, safari
    case downloads, sync, importLibrary
    case switchAccount, aniList, mangaBaka, about

    public static let categories: [SettingsPage] = [.appearance, .reader, .library, .discovery, .sources, .storage, .accounts]

    public var title: String {
        switch self {
        case .appearance: return "Appearance & layout"
        case .reader: return "Reader"
        case .library: return "Library & tracking"
        case .discovery: return "Discovery & Home"
        case .sources: return "Sources & playback"
        case .storage: return "Storage & performance"
        case .accounts: return "Accounts & about"
        case .gridDensity: return "Grid density"
        case .seriesAppearance: return "Anime series appearance"
        case .navigation: return "Navigation"
        case .tabletLayout: return "iPhone & iPad view"
        case .pageDesigns: return "Page designs"
        case .libraryDefaults: return "Library defaults"
        case .watchTracking: return "Watch tracking"
        case .homeSections: return "Home sections"
        case .explore: return "Explore settings"
        case .content: return "Content preferences"
        case .community: return "Community sources"
        case .stremio: return "Stremio & AIOStreams"
        case .torrentExtensions: return "Torrent extensions"
        case .torBox: return "TorBox"
        case .player: return "Video player"
        case .readingExtensions: return "Reading extensions"
        case .safari: return "Safari → VidHub"
        case .downloads: return "Downloads"
        case .sync: return "Sync & backup"
        case .importLibrary: return "Import from Tachimanga"
        case .switchAccount: return "Switch account"
        case .aniList: return "AniList"
        case .mangaBaka: return "MangaBaka"
        case .about: return "About & data sources"
        }
    }
    /// The category a page belongs to; nil for a category itself.
    public var category: SettingsPage? {
        switch self {
        case .appearance, .reader, .library, .discovery, .sources, .storage, .accounts: return nil
        case .gridDensity, .seriesAppearance, .navigation, .tabletLayout, .pageDesigns: return .appearance
        case .libraryDefaults, .watchTracking: return .library
        case .homeSections, .explore, .content, .community: return .discovery
        case .stremio, .torrentExtensions, .torBox, .player, .readingExtensions, .safari: return .sources
        case .downloads, .sync, .importLibrary: return .storage
        case .switchAccount, .aniList, .mangaBaka, .about: return .accounts
        }
    }
}

/// One row that Settings can point at and highlight.
public enum SettingsAnchor: String, Hashable, Sendable {
    case theme, cardTitles
    case readerDisplay, readerAnimation, readerNextChapter, readerHold, readerAutoScroll, readerAwake
    case libraryStart, saveCategories, airingCatchUp, autoComplete
    case adultAnime, mangaRatings, unrated
    case homeColumns, homeHeader
    case imageCache
    case resetApp, setupGuide
}

/// A setting that search can find: its name, what it does, and other words for it.
public struct SettingsItem: Identifiable, Hashable, Sendable {
    public let title: String
    public let detail: String
    public let keywords: String
    /// The page it opens.
    public let page: SettingsPage
    /// The row to scroll to and highlight there.
    public let anchor: SettingsAnchor?
    /// Shown only on iPad.
    public let tabletOnly: Bool
    public var id: String { page.rawValue + (anchor.map { "." + $0.rawValue } ?? "") + "/" + title }
    /// Where it lives, such as "Appearance & layout › Navigation".
    public var path: String {
        var names = [page.category?.title].compactMap { $0 }
        if anchor != nil || page.category == nil { names.append(page.title) }
        return names.joined(separator: " › ")
    }
    init(_ title: String, _ detail: String, _ keywords: String, _ page: SettingsPage, _ anchor: SettingsAnchor? = nil, tabletOnly: Bool = false) {
        self.title = title; self.detail = detail; self.keywords = keywords; self.page = page; self.anchor = anchor; self.tabletOnly = tabletOnly
    }
}

/// Finds settings by name, description and the other words people use for them.
public enum SettingsIndex {
    public static let items: [SettingsItem] = [
        // Appearance & layout
        .init("Series title placement", "Titles below covers or on them, in every grid", "card cards cover covers grid overlay classic poster name text position below under on top library explore stacks feeds", .appearance, .cardTitles),
        .init("Theme", "Light, dark or matching your device", "appearance dark mode light mode system night colour color scheme", .appearance, .theme),
        .init("Accent color", "The color of buttons and highlights", "colour tint theme custom highlight", .appearance, .theme),
        .init("Background & cards", "The app's background style", "canvas black oled amoled surface theme color colour", .appearance, .theme),
        .init("Grid density", "Titles per row and cover size", "columns grid per row card cover size poster width layout compact density library explore pinch", .gridDensity),
        .init("Navigation", "Choose and reorder the tabs in the dock", "dock tab tabs bar bottom hide reorder order", .navigation),
        .init("iPhone or iPad view", "Use either device's pages on this one", "switch phone tablet layout design style mode", .tabletLayout),
        .init("Manga & Novels page", "The iPhone's or the iPad's", "iphone ipad style design switch explore manga novels page picture formats", .tabletLayout),
        .init("My Library layout", "Shelves or a wall of covers", "iphone ipad style design switch phone tablet", .tabletLayout),
        .init("Source page", "Source header, clean, new and popular, or the earlier page", "style design switch manga source browse toolbar search layout", .pageDesigns),
        .init("Season tiles", "Winter, spring, summer and fall on Explore", "style design switch seasons anime kinds colors covers explore tiles", .pageDesigns),
        .init("Manga on Home's picture", "A sharp cover, a cover beside the text, or full screen", "style design switch blurry spotlight cover novel home picture", .pageDesigns),
        .init("iPad navigation", "At the top or on the left, and side-by-side pages", "tablet sidebar left top split view columns tabs layout", .tabletLayout, tabletOnly: true),
        .init("Anime series appearance", "How anime pages look", "details hero poster banner spotlight artwork layout page", .seriesAppearance),
        // Reader
        .init("Page background", "Black, charcoal or paper", "reader colour color white dark theme webtoon manga", .reader, .readerDisplay),
        .init("Side padding", "Space at the sides of pages", "reader margin width gap border webtoon", .reader, .readerDisplay),
        .init("Play animated images", "Animated pages and covers", "gif webp apng motion reader", .reader, .readerAnimation),
        .init("Load next chapter automatically", "Keep reading without stopping", "continuous infinite chapters endless reader", .reader, .readerNextChapter),
        .init("Hold to scroll", "Hold a finger on the page to scroll, slide to change speed", "gesture press slide speed haptic vibration reader direction", .reader, .readerHold),
        .init("Auto-scroll speed", "How fast pages scroll by themselves", "automatic hands free reader autoscroll", .reader, .readerAutoScroll),
        .init("Keep screen awake", "Stops the screen from locking while reading", "sleep dim lock display always on reader", .reader, .readerAwake),
        // Library & tracking
        .init("Open library on", "The list each library starts with", "default status start watching reading library first", .libraryDefaults, .libraryStart),
        .init("Ask for categories when saving", "Choose categories each time you save a series", "category folder collection save bookmark default", .libraryDefaults, .saveCategories),
        .init("Airing catch-up comparison", "Compare progress with original or dub episodes", "caught up behind dub sub anime tracking progress green yellow", .watchTracking, .airingCatchUp),
        .init("Complete at the final episode", "Moves a finished anime to Completed", "automatic completion watched tracking anilist finish", .watchTracking, .autoComplete),
        .init("Reading progress sync", "Send chapters read here to MangaBaka", "tracking tracker automatic manga chapter list linked", .mangaBaka),
        // Discovery & Home
        .init("Home sections", "Choose and reorder what Home shows", "widgets dashboard rows start page customize feeds edit size style shortcuts quick access", .homeSections),
        .init("Home columns", "Widgets side by side on wide screens, or one column", "single column two columns ipad grid landscape home layout", .homeSections, .homeColumns, tabletOnly: true),
        .init("Color from the picture", "Home and Explore take the color of the picture on top", "home explore header artwork background gradient colour dynamic banner tint page", .homeSections, .homeHeader),
        .init("Explore settings", "Explore's design, rows and filters", "discover browse shelves spotlight featured poster rows layout dub filter season", .explore),
        .init("Adult anime (18+)", "Show or hide adult anime", "nsfw explicit mature hentai filter content", .content, .adultAnime),
        .init("Manga & novel ratings", "Which content ratings are shown", "nsfw explicit mature erotica pornographic suggestive safe adult filter content", .content, .mangaRatings),
        .init("Show unrated titles", "Titles without a content rating", "unknown rating filter content", .content, .unrated),
        .init("Community sources", "Where discussions come from", "comments reddit forum discussion threads", .community),
        // Sources & playback
        .init("Reading extensions", "Install and update manga sources", "manga manhwa webtoon source sources extension keiyoushi tachiyomi mihon", .readingExtensions),
        .init("Stremio & AIOStreams", "Streaming add-ons", "addon add-on manifest streaming streams", .stremio),
        .init("Torrent extensions", "Seanime providers", "seanime torrent nyaa provider", .torrentExtensions),
        .init("TorBox", "Cloud account and files", "debrid cloud api key webdav", .torBox),
        .init("Video player", "The player videos open in", "vidhub outplayer infuse external playback resume watched threshold", .player),
        .init("Safari → VidHub", "Play videos from websites", "safari extension browser website video", .safari),
        // Storage & performance
        .init("Downloads", "Offline videos and the Downloads tab", "offline storage save wifi cellular dock episodes", .downloads),
        .init("Clear image cache", "Frees space used by covers and pages you've viewed", "storage memory space covers pages cache performance slow", .storage, .imageCache),
        .init("Sync & backup", "Backups on this device and sync between devices", "icloud github gist export import restore device transfer save copy file daily automatic", .sync),
        .init("Import from Tachimanga", "Library, progress and categories from a backup", "tachibk tmb mihon tachiyomi backup restore migrate", .importLibrary),
        // Accounts & about
        .init("Switch account", "Your connected libraries", "profile login user anilist mangabaka", .switchAccount),
        .init("AniList", "Your anime account", "login sign in out connect anime tracking tracker account", .aniList),
        .init("MangaBaka", "Your manga and novel account", "login sign in out connect manga novel tracking tracker account", .mangaBaka),
        .init("Setup guide", "Connect services step by step", "onboarding tutorial help start introduction", .accounts, .setupGuide),
        .init("Reset app", "Erase everything on this device and start over", "delete data logout sign out factory clear erase", .accounts, .resetApp),
        .init("About & data sources", "Version, licenses and credits", "license credits attribution privacy version build", .about)
    ]

    /// Settings matching every word of `query`, names before descriptions and other words.
    public static func search(_ query: String, tablet: Bool = false) -> [SettingsItem] {
        let words = fold(query).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !words.isEmpty else { return [] }
        let phrase = words.joined(separator: " ")
        var found: [(item: SettingsItem, score: Int, order: Int)] = []
        for (order, item) in items.enumerated() where tablet || !item.tabletOnly {
            let title = tokens(item.title), detail = tokens(item.detail), other = tokens(item.keywords + " " + item.path)
            var score = title.joined(separator: " ").hasPrefix(phrase) ? 6 : 0
            var matched = true
            for word in words {
                if title.contains(word) { score += 10 }
                else if title.contains(where: { $0.hasPrefix(word) }) { score += 8 }
                else if other.contains(word) { score += 5 }
                else if other.contains(where: { $0.hasPrefix(word) }) { score += 4 }
                else if detail.contains(where: { $0.hasPrefix(word) }) { score += 3 }
                else { matched = false; break }
            }
            if matched { found.append((item, score, order)) }
        }
        return found.sorted { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }.map(\.item)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
    private static func tokens(_ text: String) -> [String] {
        fold(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }
}
