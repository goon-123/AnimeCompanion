import SwiftUI
import AuthenticationServices
import UIKit
import AnimeCore

@MainActor
final class AppStore: ObservableObject {
    let aniList: AniListClient
    let episodeMetadata = AnimeEpisodesClient()
    let seriesArtwork: SeriesArtworkClient = {
        #if DEBUG
        if SpotlightPolishPreview.active { return SeriesArtworkClient(transport: SpotlightPolishPreviewTransport(), cache: HomeContentCache(directory: nil)) }
        #endif
        return SeriesArtworkClient()
    }()
    let exploreCache: ExploreCache
    let visuals: AnimeVisualsClient
    let dubs = DubClient()
    let exploreDubs = ExploreDubStore()
    let news: NewsClient
    private let authentication = AuthSession()
    private var token: OAuthToken?
    private var generation = UUID()
    private var restored = false
    let homeContentCache = HomeContentCache()
    let readingExplore = MangaBakaHomeModel()
    lazy var homeCatalog = HomeCatalogClient(api: aniList, cache: homeContentCache)
    lazy var homeCommunity = HomeCommunityClient(api: aniList, cache: homeContentCache)
    private let libraryCache = AniListLibraryCache()
    private var libraryRevision = 0
    private var reloadingLibrary = false
    private var lastLibraryFetch: Date?
    private var lastLibraryAttempt: Date?
    @Published var viewer: Viewer?
    @Published var entries: [LibraryEntry] = []
    @Published var isSignedIn = false
    @Published private(set) var restoring = true
    @Published var connecting = false
    @Published var loadingLibrary = false
    @Published var libraryError: String?
    @Published var accountError: String?
    @Published var savingMedia = Set<Int>()
    @Published var savedAt: Date?
    @Published var includeAdult = UserDefaults.standard.bool(forKey: "content.includeAdult") {
        didSet { UserDefaults.standard.set(includeAdult, forKey: "content.includeAdult") }
    }
    @Published var mangaBakaContent = MangaBakaContentFilter(
        saved: UserDefaults.standard.string(forKey: MangaBakaContentFilter.storageKey),
        legacyIncludeAdult: UserDefaults.standard.bool(forKey: "content.includeAdult")) {
        didSet {
            UserDefaults.standard.set(mangaBakaContent.saved, forKey: MangaBakaContentFilter.storageKey)
            // Compatibility for old app versions/backups; the current UI reads
            // only the shared manga rating selection.
            UserDefaults.standard.set(mangaBakaContent.allowsMatureSources, forKey: "manga.showMatureSources")
        }
    }
    @Published var automaticallyComplete = UserDefaults.standard.object(forKey: "tracking.automaticallyComplete") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automaticallyComplete, forKey: "tracking.automaticallyComplete") }
    }
    @Published var airingProgressSource = AiringProgressSource(rawValue: UserDefaults.standard.string(forKey: "library.airingProgressSource") ?? "") ?? .broadcast {
        didSet { UserDefaults.standard.set(airingProgressSource.rawValue, forKey: "library.airingProgressSource") }
    }
    private struct UndoRecord { let previous: LibraryEntry?; let confirmed: LibraryEntry }
    @Published private var undoRecords: [Int: UndoRecord] = [:]
    @Published var trackingMessages: [Int: String] = [:]
    @Published var lastTrackedAnime: Anime?

    init() {
        // Retire the old website-metadata preference; all native tracking uses AniList.
        UserDefaults.standard.removeObject(forKey: "metadata.source")
        // Apply the requested immersive default once; subsequent display choices stay saved.
        if !UserDefaults.standard.bool(forKey: "explore.poster.immersive-v2") {
            UserDefaults.standard.set(true, forKey: "explore.poster.fillScreen")
            UserDefaults.standard.set(false, forKey: "explore.poster.balanced")
            UserDefaults.standard.set(true, forKey: "explore.poster.immersive-v2")
        }
        #if DEBUG
        NewsPreview.resetIfNeeded()
        news = NewsPreview.active ? NewsClient(transport: NewsPreviewTransport(), directory: nil) : NewsClient()
        let discoveryPreview = ProcessInfo.processInfo.arguments.contains("--ui-discovery-preview")
        let phaseTwoPreview = ProcessInfo.processInfo.arguments.contains("--ui-phase2-preview")
        // Older native journeys intentionally exercise the retained Classic UI.
        if !UnifiedExplorePreview.active && (discoveryPreview || phaseTwoPreview || ProcessInfo.processInfo.arguments.contains("--ui-library-preview")) {
            UserDefaults.standard.set(ExploreDesign.classic.rawValue, forKey: ExploreDesign.storageKey)
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-reset-content-preferences"),
           !ProcessInfo.processInfo.arguments.contains("--ui-keep-ipad-layout") {
            UserDefaults.standard.set(TabletLayout.fullWidth.rawValue, forKey: TabletLayout.preferenceKey)
            for key in [DeviceView.storageKey, LibraryLook.storageKey, ReadingPageLook.storageKey, SourcePageLook.storageKey,
                        SeasonTilesLook.storageKey, SeasonTilesLook.shownKey, HomePictureLook.storageKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-ipad-split-preview") {
            UserDefaults.standard.set(TabletLayout.sideBySide.rawValue, forKey: TabletLayout.preferenceKey)
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-redesign-preview") {
            if ProcessInfo.processInfo.arguments.contains("--ui-reset-content-preferences") {
                for key in [HomePreferences.storageKey, HomeColumns.storageKey, HomePageColor.storageKey, HomeReadingWidget.sourceKey, HomeCommunityWidget.filterKey] {
                    UserDefaults.standard.removeObject(forKey: key)
                }
                UserDefaults.standard.removeObject(forKey: LibraryViewPresets.storageKey)
            }
            UserDefaults.standard.set(TabletLayout.sidebar.rawValue, forKey: TabletLayout.preferenceKey)
            UserDefaults.standard.set(ProcessInfo.processInfo.arguments.contains("--ui-redesign-dark") ? AppAppearance.dark.rawValue : AppAppearance.light.rawValue, forKey: AppAppearance.storageKey)
        }
        if DesignTourPreview.active { aniList = AniListClient(transport: DesignTourAnimeTransport(), minimumRequestInterval: 0) }
        else if UnifiedExplorePreview.active { aniList = AniListClient(transport: UnifiedAnimePreviewTransport(), minimumRequestInterval: 0) }
        else if phaseTwoPreview { aniList = AniListClient(transport: PhaseTwoPreviewTransport(), minimumRequestInterval: 0) }
        else { aniList = discoveryPreview ? AniListClient(transport: DiscoveryPreviewTransport(), minimumRequestInterval: 0) : AniListClient() }
        exploreCache = PerformancePreview.persistExplore ? ExploreCache(directory: PerformancePreview.cacheDirectory())
            : discoveryPreview || phaseTwoPreview ? ExploreCache(directory: nil) : ExploreCache()
        visuals = phaseTwoPreview
            ? AnimeVisualsClient(transport: VisualGalleryPreviewTransport(), directory: nil, minimumRequestInterval: 0)
            : AnimeVisualsClient(galleryTransport: LiveChartPageTransport())
        if ProcessInfo.processInfo.arguments.contains("--ui-reset-content-preferences") {
            if ProcessInfo.processInfo.arguments.contains("--ui-library-design-preview") {
                UserDefaults.standard.set("list", forKey: "library.layout")
                UserDefaults.standard.set("list", forKey: SeriesCollection.libraryAnime.layoutKey)
                UserDefaults.standard.set(2, forKey: "library.columns")
                UserDefaults.standard.set("Last updated", forKey: "library.sort")
                // Exercise upgrading the old thumbnail defaults in native layout tests.
                let pad = UIDevice.current.userInterfaceIdiom == .pad
                for (scope, legacy) in [("library", pad ? 140 : 76), ("explore", pad ? 140 : 90)] {
                    UserDefaults.standard.set(legacy, forKey: "\(scope).poster.list")
                    UserDefaults.standard.removeObject(forKey: "\(scope).poster.list.fullHeight.v1")
                }
            }
            // `--ui-classic-explore` keeps the classic design with the unified fixtures.
            let classic = ProcessInfo.processInfo.arguments.contains("--ui-tab-performance") || ProcessInfo.processInfo.arguments.contains("--ui-classic-explore")
            UserDefaults.standard.set((UnifiedExplorePreview.active && !classic ? ExploreDesign.discover : .classic).rawValue, forKey: ExploreDesign.storageKey)
            UserDefaults.standard.set("list", forKey: "schedule.airing.layout")
            includeAdult = false; automaticallyComplete = true
            mangaBakaContent = .init()
            UserDefaults.standard.set(mangaBakaContent.saved, forKey: MangaBakaContentFilter.storageKey)
            for scope in LibraryScope.allCases {
                UserDefaults.standard.removeObject(forKey: scope.defaultStatusKey)
            }
            for key in ["library.reversed", "mangabaka.library.sort", "mangabaka.library.ascending", "combined.library.sort", "combined.library.ascending"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
            airingProgressSource = .broadcast
            // Property observers do not run for assignments during initialization.
            UserDefaults.standard.set(false, forKey: "content.includeAdult")
            UserDefaults.standard.set(true, forKey: "tracking.automaticallyComplete")
            UserDefaults.standard.set(AiringProgressSource.broadcast.rawValue, forKey: "library.airingProgressSource")
            UserDefaults.standard.set("All", forKey: "schedule.releaseType")
            UserDefaults.standard.set(false, forKey: "schedule.libraryOnly")
            UserDefaults.standard.set("continuous", forKey: "schedule.weekly.mode")
            UserDefaults.standard.set("Airing Now", forKey: "schedule.page")
            UserDefaults.standard.set("list", forKey: "schedule.weekly.layout")
            UserDefaults.standard.set(StreamAudioFilter.all.rawValue, forKey: "playback.audioFilter")
            UserDefaults.standard.set(TorrentSort.seeders.rawValue, forKey: "playback.torrentSort")
            UserDefaults.standard.set(TorBoxWebDAVSort.newest.rawValue, forKey: "torbox.files.sort")
        }
        if phaseTwoPreview && !ProcessInfo.processInfo.arguments.contains("--ui-phase2-keep-display") && !ProcessInfo.processInfo.arguments.contains("--ui-library-design-preview") {
            for key in ["library.layout", "library.sort", "discovery.layout", "explore.poster.fillScreen", "explore.poster.balanced",
                        SeriesCollection.libraryAnime.layoutKey, SeriesCollection.animeBrowse.layoutKey, SeriesLayoutDefaults.phoneAnimeKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        #else
        news = NewsClient()
        aniList = AniListClient()
        exploreCache = ExploreCache()
        visuals = AnimeVisualsClient(galleryTransport: LiveChartPageTransport())
        #endif
        // Freeze the migration once so later AniList changes cannot change MangaBaka.
        UserDefaults.standard.set(mangaBakaContent.saved, forKey: MangaBakaContentFilter.storageKey)
        UserDefaults.standard.set(mangaBakaContent.allowsMatureSources, forKey: "manga.showMatureSources")
    }

    func setAdultContentEnabled(_ enabled: Bool) {
        includeAdult = enabled
        mangaBakaContent.setAdultContentEnabled(enabled)
    }
    func isVisible(_ anime: Anime) -> Bool { includeAdult || anime.isAdult != true }
    var visibleEntries: [LibraryEntry] { entries.filter { $0.media.map(isVisible) ?? true } }
    var watching: [LibraryEntry] { visibleEntries.filter { $0.status == .watching || $0.status == .rewatching } }
    func entry(for mediaId: Int) -> LibraryEntry? { entries.first { $0.mediaId == mediaId } }

    func restore() async {
        guard !restored else { return }; restored = true
        defer { restoring = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-phase2-preview") {
            if AccountSwitcherPreview.active && !AccountSwitcherPreview.aniListConnected { return }
            if ProcessInfo.processInfo.arguments.contains("--ui-library-detail-dub-preference") { airingProgressSource = .dub }
            isSignedIn = true
            do {
                entries = try DesignTourPreview.active ? DesignTourPreview.library() : PhaseTwoPreviewTransport.library(); savedAt = Date()
                if AccountSwitcherPreview.active { viewer = try AccountSwitcherPreview.viewer() }
            }
            catch { libraryError = error.localizedDescription }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-library-preview") {
            if ProcessInfo.processInfo.arguments.contains("--ui-airing-preview") {
                UserDefaults.standard.set("list", forKey: "library.layout")
                UserDefaults.standard.set("list", forKey: SeriesCollection.libraryAnime.layoutKey)
                UserDefaults.standard.set("Airing schedule", forKey: "library.sort")
            }
            await loadPreviewLibrary()
            return
        }
        #endif
        do {
            guard let stored = try KeychainTokenStore.load() else { return }
            guard !stored.isExpired else { try KeychainTokenStore.delete(); accountError = "Your AniList connection expired. Please sign in again."; return }
            token = stored
            let attempt = generation
            if let cached = await libraryCache.load(credential: stored.accessToken), generation == attempt {
                viewer = cached.viewer; entries = cached.entries; savedAt = cached.savedAt; lastLibraryFetch = cached.fetchedAt
            }
            guard generation == attempt else { return }
            isSignedIn = true; restoring = false
            if lastLibraryFetch.map({ Date().timeIntervalSince($0) < 300 }) != true {
                await reloadLibrary(silent: savedAt != nil)
            }
        } catch { accountError = error.localizedDescription }
    }
    #if DEBUG
    /// Simulator UI fixture: public metadata with synthetic progress, no credentials or server writes.
    private func loadPreviewLibrary() async {
        isSignedIn = true; loadingLibrary = true
        defer { loadingLibrary = false }
        do {
            let media = try await aniList.media(ids: [1, 5, 199, 205])
            let records: [[String: Any]] = try media.enumerated().map { index, anime in
                var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(anime)) as! [String: Any]
                // Deterministic future release ONLY for artwork-sizing UI tests.
                // This is not a provider date and never appears in Release builds.
                if ProcessInfo.processInfo.arguments.contains("--ui-layout-preview"), anime.id == 1 {
                    object["nextAiringEpisode"] = ["episode": 9, "airingAt": Int(Date().addingTimeInterval(86400).timeIntervalSince1970)]
                }
                if ProcessInfo.processInfo.arguments.contains("--ui-detail-airing-preview"), anime.id == 1 {
                    object["status"] = "RELEASING"
                    object["nextAiringEpisode"] = ["episode": 9, "airingAt": Int(Date().addingTimeInterval(86400).timeIntervalSince1970)]
                }
                return ["id": 900000 + index, "mediaId": anime.id, "status": anime.id == 5 ? "COMPLETED" : "CURRENT",
                        "progress": anime.id == 1 ? 8 : (anime.id == 5 ? 1 : 0), "updatedAt": 1700000000 + index, "media": object]
            }
            entries = try JSONDecoder().decode([LibraryEntry].self, from: JSONSerialization.data(withJSONObject: records))
            if ProcessInfo.processInfo.arguments.contains("--ui-content-preview") {
                let fixture = Data(#"{"id":990001,"mediaId":990001,"status":"CURRENT","progress":2,"media":{"id":990001,"title":{"english":"Adult content setting fixture"},"isAdult":true}}"#.utf8)
                entries.append(try JSONDecoder().decode(LibraryEntry.self, from: fixture))
            }
            if ProcessInfo.processInfo.arguments.contains("--ui-airing-preview") {
                let next = Int(Date().addingTimeInterval(86400).timeIntervalSince1970)
                let records: [[String: Any]] = [
                    ["id": 990101, "mediaId": 990101, "status": "CURRENT", "progress": 4,
                     "media": ["id": 990101, "title": ["english": "Airing preview · behind"], "status": "RELEASING", "episodes": 12,
                               "nextAiringEpisode": ["episode": 7, "airingAt": next]]],
                    ["id": 990102, "mediaId": 990102, "status": "CURRENT", "progress": 6,
                     "media": ["id": 990102, "title": ["english": "Airing preview · caught up"], "status": "RELEASING", "episodes": 12,
                               "nextAiringEpisode": ["episode": 7, "airingAt": next]]],
                    ["id": 990103, "mediaId": 990103, "status": "CURRENT", "progress": 2,
                     "media": ["id": 990103, "title": ["english": "Finished preview"], "status": "FINISHED", "episodes": 12]],
                ]
                entries.insert(contentsOf: try JSONDecoder().decode([LibraryEntry].self, from: JSONSerialization.data(withJSONObject: records)), at: 0)
            }
            savedAt = Date()
        } catch { libraryError = error.localizedDescription }
    }
    #endif
    func connect() async {
        guard !connecting else { return }
        guard let clientID = AppConfiguration.clientID else { accountError = "Configure the AniList app ID in Settings first."; return }
        connecting = true; accountError = nil
        defer { connecting = false }
        let attempt = generation
        do {
            let candidate = try await authentication.signIn(clientID: clientID)
            let profile = try await aniList.viewer(token: candidate.accessToken)
            guard generation == attempt else { return }
            try KeychainTokenStore.save(candidate)
            generation = UUID(); libraryRevision += 1; reloadingLibrary = false
            entries = []; savedAt = nil; lastLibraryFetch = nil; lastLibraryAttempt = nil
            undoRecords = [:]; trackingMessages = [:]; lastTrackedAnime = nil
            token = candidate; viewer = profile; isSignedIn = true
            await reloadLibrary()
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
            if generation == attempt { accountError = error.localizedDescription }
        }
    }
    func prepareForAppReset() {
        readingExplore.cancel()
        generation = UUID(); libraryRevision += 1
        authentication.cancel()
        token = nil; viewer = nil; entries = []; isSignedIn = false
    }
    func disconnect() {
        do { try KeychainTokenStore.delete() }
        catch { accountError = error.localizedDescription; return }
        if let old = token { Task { await libraryCache.clear(credential: old.accessToken) } }
        libraryRevision += 1; reloadingLibrary = false; lastLibraryFetch = nil; lastLibraryAttempt = nil
        generation = UUID(); token = nil; viewer = nil; entries = []; isSignedIn = false
        savedAt = nil; libraryError = nil; savingMedia = []; loadingLibrary = false
        undoRecords = [:]; trackingMessages = [:]
        lastTrackedAnime = nil
    }
    private func validToken() throws -> OAuthToken {
        guard let token, !token.isExpired else { throw ServiceError.unauthorized }
        return token
    }
    func reloadLibrary(preserveUndo: Bool = false, silent: Bool = false) async {
        guard !reloadingLibrary, savingMedia.isEmpty else { return }
        let attempt = generation; let revision = libraryRevision
        reloadingLibrary = true; loadingLibrary = !silent; libraryError = nil; lastLibraryAttempt = Date()
        defer { if generation == attempt { loadingLibrary = false; reloadingLibrary = false } }
        do {
            let token = try validToken()
            let profile: Viewer
            if let viewer { profile = viewer } else { profile = try await aniList.viewer(token: token.accessToken) }
            let collection = try await aniList.library(userId: profile.id, token: token.accessToken)
            guard generation == attempt, libraryRevision == revision, savingMedia.isEmpty else { return }
            viewer = profile
            entries = collection.sorted { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
            if preserveUndo {
                undoRecords = undoRecords.filter { id, record in entries.contains { $0.mediaId == id && $0.hasSameTracking(as: record.confirmed) } }
                trackingMessages = trackingMessages.filter { undoRecords[$0.key] != nil }
                if let anime = lastTrackedAnime, undoRecords[anime.id] == nil { lastTrackedAnime = nil }
            } else {
                undoRecords = [:]; trackingMessages = [:]; lastTrackedAnime = nil
            }
            savedAt = Date(); lastLibraryFetch = savedAt
            await persistLibrary()
        } catch {
            guard generation == attempt, libraryRevision == revision else { return }
            if error is CancellationError { return }
            if (error as? ServiceError) == .unauthorized { disconnect(); accountError = error.localizedDescription }
            else { libraryError = error.localizedDescription }
        }
    }
    func refreshLibraryIfNeeded(now: Date = Date()) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-library-preview") || ProcessInfo.processInfo.arguments.contains("--ui-phase2-preview") { return }
        #endif
        guard isSignedIn, lastLibraryFetch.map({ now.timeIntervalSince($0) >= 300 }) ?? true,
              lastLibraryAttempt.map({ now.timeIntervalSince($0) >= 60 }) ?? true else { return }
        await reloadLibrary(preserveUndo: true, silent: savedAt != nil)
    }
    /// UI updates only after the server confirms; failed writes preserve confirmed progress.
    func save(anime: Anime, progress: Int, status: LibraryStatus) async throws {
        try await save(anime: anime, edit: TrackingEdit(progress: LibraryEntry.clampedProgress(progress, total: anime.episodes), status: status))
    }
    func markNextWatched(anime: Anime) async throws {
        let existing = entry(for: anime.id)
        guard anime.episodes.map({ $0 <= 0 || (existing?.progressValue ?? 0) < $0 }) ?? true else {
            throw ServiceError.message("All known episodes are already marked watched.")
        }
        try await save(anime: anime, edit: .next(entry: existing, total: anime.episodes, automaticallyComplete: automaticallyComplete))
    }
    func markWatched(anime: Anime, through episode: Int) async throws {
        let entry = entry(for: anime.id)
        let edit = try TrackingEdit.watched(through: episode, entry: entry, total: anime.episodes, automaticallyComplete: automaticallyComplete)
        guard edit.progress > (entry?.progressValue ?? 0) else { return }
        try await save(anime: anime, edit: edit)
    }
    func markUnwatched(anime: Anime, from episode: Int) async throws {
        let existing = entry(for: anime.id)
        guard let existing, episode <= existing.progressValue else { return }
        let edit = try TrackingEdit.unwatched(from: episode, entry: existing, total: anime.episodes)
        try await save(anime: anime, edit: edit)
    }
    func canUndo(_ mediaID: Int) -> Bool { undoRecords[mediaID] != nil }
    func save(anime: Anime, edit: TrackingEdit, rememberUndo: Bool = true) async throws {
        guard !savingMedia.contains(anime.id), !loadingLibrary else { throw ServiceError.message("AniList is syncing. Try again when it finishes.") }
        guard savedAt != nil else { throw ServiceError.message("Refresh your AniList library before editing progress.") }
        let edit = try edit.validated(total: anime.episodes)
        let credential = try validToken()
        let existing = entry(for: anime.id)
        let attempt = generation
        libraryRevision += 1
        savingMedia.insert(anime.id)
        defer { if generation == attempt { savingMedia.remove(anime.id) } }
        do {
            let saved = try await aniList.save(mediaId: anime.id, entryId: existing?.id,
                progress: edit.progress, status: edit.status, token: credential.accessToken,
                scoreRaw: edit.scoreRaw, notes: edit.notes, repeatCount: edit.repeatCount)
            guard generation == attempt else { throw CancellationError() }
            entries.removeAll { $0.mediaId == anime.id }; entries.insert(saved, at: 0); savedAt = Date()
            if rememberUndo {
                undoRecords[anime.id] = UndoRecord(previous: existing, confirmed: saved)
            } else { undoRecords.removeValue(forKey: anime.id) }
            trackingMessages[anime.id] = rememberUndo ? "Saved to AniList" : "Change undone in AniList"
            lastTrackedAnime = anime
            await persistLibrary()
        } catch {
            if (error as? ServiceError) == .unauthorized, generation == attempt { disconnect(); accountError = error.localizedDescription }
            throw error
        }
    }
    func undo(anime: Anime) async throws {
        guard let record = undoRecords[anime.id], let current = entry(for: anime.id),
              current.hasSameTracking(as: record.confirmed) else {
            throw ServiceError.message("Refresh your library before undoing this change.")
        }
        if let previous = record.previous {
            // Restore the previous confirmed values; no completion normalization on Undo.
            try await restoreTracking(anime: anime, previous: previous)
        } else { try await remove(anime: anime); trackingMessages[anime.id] = "Addition undone in AniList" }
    }
    private func restoreTracking(anime: Anime, previous: LibraryEntry) async throws {
        guard !savingMedia.contains(anime.id), !loadingLibrary else { throw ServiceError.message("AniList is syncing. Try again when it finishes.") }
        let credential = try validToken(); let attempt = generation
        libraryRevision += 1
        savingMedia.insert(anime.id)
        defer { if generation == attempt { savingMedia.remove(anime.id) } }
        let saved = try await aniList.save(mediaId: anime.id, entryId: entry(for: anime.id)?.id,
            progress: previous.progressValue, status: previous.status ?? .planning, token: credential.accessToken,
            scoreRaw: Int((previous.score ?? 0).rounded()), notes: previous.notes ?? "", repeatCount: previous.repeatCount ?? 0)
        guard generation == attempt else { throw CancellationError() }
        entries.removeAll { $0.mediaId == anime.id }; entries.insert(saved, at: 0); savedAt = Date()
        undoRecords.removeValue(forKey: anime.id); trackingMessages[anime.id] = "Change undone in AniList"
        await persistLibrary()
    }
    func remove(anime: Anime) async throws {
        guard !savingMedia.contains(anime.id), !loadingLibrary, let existing = entry(for: anime.id) else {
            throw ServiceError.message("Refresh your library before removing this entry.")
        }
        let credential = try validToken(); let attempt = generation
        libraryRevision += 1
        savingMedia.insert(anime.id)
        defer { if generation == attempt { savingMedia.remove(anime.id) } }
        try await aniList.delete(entryId: existing.id, token: credential.accessToken)
        guard generation == attempt else { throw CancellationError() }
        entries.removeAll { $0.mediaId == anime.id }; savedAt = Date()
        undoRecords.removeValue(forKey: anime.id); trackingMessages[anime.id] = "Removed from AniList"
        await persistLibrary()
    }
    private func persistLibrary() async {
        guard let viewer, let token, let savedAt else { return }
        let snapshot = AniListLibrarySnapshot(viewer: viewer, entries: entries, savedAt: savedAt, fetchedAt: lastLibraryFetch ?? savedAt)
        await libraryCache.save(snapshot, credential: token.accessToken)
    }
}
