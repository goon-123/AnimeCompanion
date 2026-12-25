import SwiftUI
import AnimeCore

@MainActor
private final class MangaProgressAuthorization {
    let permits: () -> Bool
    init(_ permits: @escaping () -> Bool) { self.permits = permits }
}

@MainActor
final class MangaBakaStore: ObservableObject {
    let api: MangaBakaClient
    private let keychain: MangaBakaAccountKeychain
    private let cacheDirectory: URL?
    private var accounts = MangaBakaAccounts()
    private let previewAccounts: Bool
    init(api: MangaBakaClient? = nil, keychain: MangaBakaAccountKeychain? = nil, cacheDirectory: URL? = nil) {
        self.cacheDirectory = cacheDirectory
        #if DEBUG
        let usePreviewAccounts = api == nil && LibraryCustomizationPreview.active
        previewAccounts = usePreviewAccounts
        self.keychain = keychain ?? MangaBakaAccountKeychain(service: usePreviewAccounts
            ? "com.animecompanion.mangabaka.owned-preview" : "com.animecompanion.mangabaka")
        self.api = api ?? (DesignTourPreview.active
            ? MangaBakaClient(transport: DesignTourReadingTransport(), directory: nil, minimumRequestInterval: 0)
            : MangaBakaAccountsPreview.active
            ? MangaBakaClient(transport: LibraryCustomizationTransport(), directory: nil, minimumRequestInterval: 0)
            : UnifiedExplorePreview.active
            ? MangaBakaClient(transport: UnifiedReadingPreviewTransport(), directory: nil, minimumRequestInterval: 0)
            : LibraryCustomizationPreview.active
            ? MangaBakaClient(transport: LibraryCustomizationTransport(), directory: nil, minimumRequestInterval: 0)
            : MangaBakaClient())
        if usePreviewAccounts && ProcessInfo.processInfo.arguments.contains("--ui-reset-content-preferences") {
            try? self.keychain.save(.init())
        }
        #else
        previewAccounts = false
        self.keychain = keychain ?? MangaBakaAccountKeychain()
        self.api = api ?? MangaBakaClient()
        #endif
        if !previewAccounts, let data = try? Data(contentsOf: syncLogFile),
           let log = try? JSONDecoder().decode(MangaBakaSyncLog.self, from: data) { syncLog = log }
    }
    @Published private(set) var savedAccounts: [MangaBakaAccountIdentity] = []
    @Published private(set) var activeAccountID: UUID?
    @Published private(set) var connected = false
    @Published private(set) var restoring = true
    @Published private(set) var connecting = false
    @Published private(set) var profile: MangaBakaProfile?
    @Published private(set) var revision = UUID()
    @Published private(set) var recommendationState = MangaBakaRecommendationsState()
    @Published private(set) var recommendationCacheNotice: String?
    @Published private(set) var library: [MangaBakaLibraryEntry] = []
    @Published private(set) var entries: [Int: MangaBakaLibraryEntry] = [:]
    @Published private(set) var loadingLibrary = false
    @Published private(set) var hasMoreLibrary = false
    @Published private(set) var libraryTotal: Int?
    @Published private(set) var saving = Set<Int>()
    @Published var accountError: String?
    @Published var libraryError: String?
    @Published var notice: String?
    @Published private(set) var catalogGenres: [MangaBakaGenre] = []
    @Published private(set) var catalogTags: [MangaBakaTag] = []
    @Published private(set) var loadingTaxonomy = false
    @Published private(set) var taxonomyError: String?
    private var tagsByName: [String: MangaBakaTag] = [:]
    private var credential: MangaBakaCredential?
    private struct CredentialRefresh { let id = UUID(); let task: Task<MangaBakaCredential, Error> }
    private var refreshTasks: [UUID: CredentialRefresh] = [:]
    private var recommendationTask: Task<Void, Never>?
    private var recommendationCache = MangaBakaRecommendationCache()
    private var recommendationSnapshot: MangaBakaRecommendationSnapshot?
    @Published private(set) var connectionID = UUID()
    private var libraryGeneration = UUID()
    private var restored = false
    private var libraryState: String?
    private var libraryPage = 0
    /// Entries seen so far by a refresh of the list on screen. Nil when no such refresh is running.
    private var refreshSeen: Set<Int>?
    private var libraryCompletedAt: Date?
    private var completedRevision: UUID?
    func resolvedTag(_ tag: MangaBakaTag) -> MangaBakaTag {
        tagsByName[tag.name.lowercased()].map { tag.withMetadata($0) } ?? tag
    }
    func loadTaxonomy(refresh: Bool = false) async {
        guard !loadingTaxonomy, refresh || catalogTags.isEmpty || catalogGenres.isEmpty else { return }
        loadingTaxonomy = true; taxonomyError = nil
        defer { loadingTaxonomy = false }
        var failures: [String] = []
        do { catalogGenres = try await api.genres(refresh: refresh).sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending } }
        catch { failures.append("Genres: " + error.localizedDescription) }
        do {
            let values = try await api.tags(refresh: refresh).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            tagsByName = Dictionary(values.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
            catalogTags = values
        } catch { failures.append("Tags: " + error.localizedDescription) }
        taxonomyError = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }
    private func cache(for id: UUID? = nil) -> MangaBakaRecommendationCache {
        if let cacheDirectory { return MangaBakaRecommendationCache(directory: cacheDirectory, accountID: id) }
        return MangaBakaRecommendationCache(accountID: id)
    }
    private var contentFilter: MangaBakaContentFilter {
        MangaBakaContentFilter(saved: UserDefaults.standard.string(forKey: MangaBakaContentFilter.storageKey),
            legacyIncludeAdult: UserDefaults.standard.bool(forKey: "content.includeAdult"))
    }
    private func activate(_ value: MangaBakaAccounts, snapshot: MangaBakaRecommendationSnapshot? = nil) {
        // Invalidate responses before cancelling work or publishing another identity.
        connectionID = UUID()
        clearLibrary(); accounts = value; savedAccounts = value.identities
        activeAccountID = value.selectedID; credential = value.selected?.credential
        profile = value.selected?.profile; connected = credential != nil
        accountError = nil; notice = nil
        readingList = activeAccountID.flatMap { storedList($0) }
        recommendationCache = cache(for: activeAccountID)
        if let credential {
            let scoped = try? recommendationCache.load(credential: credential)
            // The old file is still encrypted with this exact connection. Retry
            // migration if a previous launch stopped after migrating Keychain.
            if let stored = snapshot ?? scoped ?? (try? cache().load(credential: credential)),
               (try? recommendationState.restore(stored, account: connectionID, contentFilter: contentFilter)) == true {
                recommendationSnapshot = stored
                if snapshot != nil || scoped == nil {
                    saveRecommendationCache(stored, credential: credential)
                    if recommendationCacheNotice == nil { try? cache().clear() }
                }
            }
        }
        revision = UUID()
    }
    func restore() async {
        guard !restored else { return }; restored = true
        defer { restoring = false }
        #if DEBUG
        if previewAccounts {
            if AccountSwitcherPreview.active && !AccountSwitcherPreview.mangaBakaConnected { return }
            do {
                var saved = try keychain.load()?.accounts ?? .init()
                if saved.sessions.isEmpty {
                    let credential = try MangaBakaCredential(kind: .apiKey, secret: "owned-preview-not-a-real-credential")
                    let first = saved.add(profile: try AccountSwitcherPreview.profile(), credential: credential)
                    if MangaBakaAccountsPreview.active {
                        saved.add(profile: try MangaBakaAccountsPreview.secondProfile(), credential: try MangaBakaCredential(kind: .apiKey, secret: "owned-preview-second-account"))
                        try saved.select(first)
                    }
                    try keychain.save(saved)
                }
                activate(saved)
                library = try LibraryCustomizationPreview.library().filter {
                    !MangaBakaAccountsPreview.active || $0.id == (profile?.id == "owned-reader-two" ? 74 : 73)
                }
                libraryTotal = library.count
                if ProcessInfo.processInfo.arguments.contains("--ui-home-library-delay") { library = []; libraryTotal = nil }
            } catch { accountError = error.localizedDescription }
            return
        }
        #endif
        do {
            guard let saved = try keychain.load() else { return }
            activate(saved.accounts); restoring = false
            await refreshProfile()
        } catch { accountError = error.localizedDescription }
    }
    private func refreshProfile() async {
        guard let id = activeAccountID, connected else { return }
        let attempt = connectionID
        do {
            let profile = try await api.profile(validCredential())
            guard attempt == connectionID else { return }
            var next = accounts
            let resolved = try next.updateProfile(profile, for: id)
            try keychain.save(next)
            if resolved != id {
                let retained = recommendationSnapshot
                activate(next, snapshot: retained); try? cache(for: id).clear()
            } else {
                accounts = next; savedAccounts = next.identities; self.profile = profile; revision = UUID()
            }
        } catch is CancellationError {} catch {
            if attempt == connectionID { accountError = error.localizedDescription }
        }
    }
    func connect(apiKey: String) async {
        guard !connecting, saving.isEmpty else { return }; connecting = true; accountError = nil; notice = nil
        let attempt = connectionID
        defer { connecting = false }
        do {
            // Do not replace an unreadable or newer registry with an empty list
            // merely because restoring it failed earlier in this launch.
            _ = try keychain.load()
            let candidate = try MangaBakaCredential(kind: .apiKey, secret: apiKey)
            let profile = try await api.profile(candidate)
            guard connectionID == attempt else { return }
            // Reload immediately before the transaction. Keychain may have
            // recovered since launch, or another session may have renewed.
            var next = try keychain.load()?.accounts ?? .init()
            // Reconnecting the same person rotates their credentials, not their cache age.
            let old = next.sessions.first { $0.profile?.id == profile.id }
            let retained = old.flatMap { try? cache(for: $0.id).load(credential: $0.credential) }
            next.add(profile: profile, credential: candidate)
            try keychain.save(next)
            activate(next, snapshot: retained)
        } catch is CancellationError {} catch { accountError = error.localizedDescription }
    }
    func selectAccount(_ id: UUID) {
        guard id != activeAccountID, !connecting, saving.isEmpty else { return }
        do {
            var next = accounts; try next.select(id)
            try keychain.save(next); activate(next)
            let attempt = connectionID
            Task { if attempt == connectionID { await refreshProfile() } }
        } catch { accountError = error.localizedDescription }
    }
    func removeAccount(_ id: UUID) {
        guard !connecting, saving.isEmpty, accounts.sessions.contains(where: { $0.id == id }) else { return }
        do {
            var next = accounts; next.remove(id)
            try keychain.save(next)
            refreshTasks.removeValue(forKey: id)?.task.cancel()
            if id == activeAccountID { activate(next) }
            else { accounts = next; savedAccounts = next.identities }
            try? cache(for: id).clear()
            try? FileManager.default.removeItem(at: listFile(id))
        } catch { accountError = error.localizedDescription }
    }
    func prepareForAppReset() {
        connectionID = UUID()
        refreshTasks.values.forEach { $0.task.cancel() }; refreshTasks.removeAll()
        recommendationTask?.cancel(); recommendationTask = nil
        credential = nil; connected = false; accounts = .init(); savedAccounts = []; activeAccountID = nil
        clearLibrary(); readingList = nil; syncLog = MangaBakaSyncLog()
    }
    func disconnect() { if let id = activeAccountID { removeAccount(id) } }
    private func clearLibrary() {
        recommendationTask?.cancel(); recommendationTask = nil
        recommendationState.reset()
        recommendationSnapshot = nil; recommendationCacheNotice = nil
        libraryGeneration = UUID(); library = []; entries = [:]; libraryState = nil; libraryPage = 0; refreshSeen = nil; libraryCompletedAt = nil
        loadingLibrary = false; hasMoreLibrary = false; libraryTotal = nil; libraryError = nil
        listCheck?.cancel(); listCheck = nil; checkingList = false; listCheckError = nil; listCheckProblem = nil
        listCheckLoaded = 0; listCheckTotal = nil
    }
    private func validCredential() async throws -> MangaBakaCredential {
        guard let current = credential else { throw MangaBakaError.unauthorized }
        guard current.needsRefresh() else { return current }
        let attempt = connectionID
        guard let id = activeAccountID else { throw MangaBakaError.unauthorized }
        let work: CredentialRefresh
        if let existing = refreshTasks[id] { work = existing }
        else {
            work = CredentialRefresh(task: Task { try await api.refresh(current) })
            refreshTasks[id] = work
        }
        defer { if refreshTasks[id]?.id == work.id { refreshTasks[id] = nil } }
        let renewed = try await work.task.value
        guard let saved = accounts.sessions.first(where: { $0.id == id }) else { throw CancellationError() }
        if saved.credential == current {
            // Finish rotation for its owning account even if it is no longer
            // visible. Discarding a rotated refresh token would lose that login.
            var next = accounts; try next.updateCredential(renewed, for: id)
            try keychain.save(next); accounts = next
            if activeAccountID == id {
                credential = renewed
                if let snapshot = recommendationSnapshot { saveRecommendationCache(snapshot, credential: renewed) }
            } else if let snapshot = try? cache(for: id).load(credential: current) {
                try? cache(for: id).save(snapshot, credential: renewed)
            }
        } else if saved.credential != renewed {
            // A separate sign-in replaced this session while renewal was open.
            throw CancellationError()
        }
        guard connectionID == attempt else { throw CancellationError() }
        return renewed
    }
    // MARK: Catalog details for slim records

    /// Full public catalog records for series that a feed (For you, the reading
    /// library) sent without their status, score or content rating. They live
    /// in their own object, so a batch redraws the cards that show them, not
    /// every screen that watches the account.
    let details = MangaBakaCatalogDetails.shared
    var catalogDetails: [Int: MangaBakaSeries] { details.records }
    private var pendingDetails = Set<Int>()
    private var requestedDetails = Set<Int>()
    private var detailFlush: Task<Void, Never>?
    private var detailsPausedUntil = Date.distantPast

    /// The fullest record known for this series.
    func complete(_ series: MangaBakaSeries) -> MangaBakaSeries { details.complete(series) }

    /// Asks for the catalog record of a slim series shown on screen. Requests
    /// are gathered for a moment and sent 24 at a time to the public batch
    /// lookup, without account credentials, once per series per launch.
    func needDetails(_ series: MangaBakaSeries) {
        guard series.isLean, catalogDetails[series.id] == nil, !requestedDetails.contains(series.id) else { return }
        pendingDetails.insert(series.id)
        guard detailFlush == nil else { return }
        let wait = max(0.3, detailsPausedUntil.timeIntervalSinceNow)
        detailFlush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            await self?.flushDetails()
        }
    }
    func needDetails(_ series: [MangaBakaSeries]) { series.forEach { needDetails($0) } }

    private func flushDetails() async {
        defer { detailFlush = nil }
        while !pendingDetails.isEmpty, !Task.isCancelled {
            let chunk = Array(pendingDetails.sorted().prefix(24))
            pendingDetails.subtract(chunk)
            requestedDetails.formUnion(chunk)
            do {
                let records = try await api.details(ids: chunk)
                details.add(records)
            } catch {
                // Offline or refused: try these again a minute from now, when they are shown.
                requestedDetails.subtract(chunk)
                pendingDetails.removeAll()
                detailsPausedUntil = Date().addingTimeInterval(60)
                return
            }
        }
    }

    func loadRecommendations(contentFilter: MangaBakaContentFilter, refresh: Bool = false) async {
        guard connected, !Task.isCancelled else { return }
        guard let attempt = recommendationState.begin(account: connectionID,
            contentFilter: contentFilter, refresh: refresh) else {
            await recommendationTask?.value
            return
        }
        recommendationTask?.cancel()
        // The account owns this work. A disappearing screen must not cancel a
        // request that the next screen appearance will reuse.
        let work = Task {
            defer {
                if recommendationState.isCurrent(attempt) {
                    recommendationState.finish(attempt); recommendationTask = nil
                }
            }
            do {
                let payload = try await api.recommendationPayload(validCredential(), contentFilter: contentFilter)
                let result = try payload.records()
                var status: MangaBakaRecommendationStatus?
                if result.isEmpty {
                    // Readiness is supplementary: an unavailable status endpoint
                    // must not erase a successful recommendation response.
                    status = try? await api.recommendationStatus(validCredential())
                }
                try Task.checkCancellation()
                let snapshot = MangaBakaRecommendationSnapshot(payload: payload, status: status)
                if recommendationState.complete(result, for: attempt, status: status, now: snapshot.fetchedAt) {
                    recommendationSnapshot = snapshot
                    if let credential { saveRecommendationCache(snapshot, credential: credential) }
                }
            } catch is CancellationError {} catch {
                if !Task.isCancelled { recommendationState.fail(error.localizedDescription, for: attempt) }
            }
        }
        recommendationTask = work
        await work.value
    }
    private func saveRecommendationCache(_ snapshot: MangaBakaRecommendationSnapshot, credential: MangaBakaCredential) {
        #if DEBUG
        if previewAccounts { return }
        #endif
        do { try recommendationCache.save(snapshot, credential: credential); recommendationCacheNotice = nil }
        catch { recommendationCacheNotice = "For you could not be saved on this device. These recommendations are available until the app closes." }
    }
    /// Complete the selected list before presenting its final sort order.
    /// Existing pages appear progressively and a failed page remains retryable.
    func loadCompleteLibrary(state: String?, refresh: Bool = false) async {
        let account = connectionID
        if !refresh, libraryState == state, libraryPage > 0, hasMoreLibrary {
            await loadLibrary(state: state, next: true)
        } else {
            await loadLibrary(state: state, refresh: refresh)
        }
        let request = libraryGeneration
        while !Task.isCancelled, account == connectionID, request == libraryGeneration,
              libraryState == state, hasMoreLibrary, libraryError == nil, !loadingLibrary {
            await loadLibrary(state: state, next: true)
        }
    }
    /// True while a refresh updates the list on screen in place.
    var isRefreshingLibraryInPlace: Bool { refreshSeen != nil }
    /// True when `state`'s whole list loaded within `age` seconds and nothing
    /// was saved since, so opening the tab again does not need the network.
    func libraryIsFresh(state: String?, within age: TimeInterval = 300) -> Bool {
        guard libraryState == state, libraryPage > 0, !hasMoreLibrary, libraryError == nil,
              let done = libraryCompletedAt, completedRevision == revision else { return false }
        let elapsed = Date().timeIntervalSince(done)
        return elapsed >= 0 && elapsed < age
    }
    /// When the whole list was last read, on this run of the app or an earlier one.
    var librarySyncedAt: Date? { libraryCompletedAt ?? currentReadingList?.checkedAt }
    func loadSourceLinkingLibrary(refresh: Bool = false) async {
        guard connected else { return }
        let connection = connectionID
        if profile == nil { await refreshProfile() }
        guard !Task.isCancelled, connection == connectionID else { return }
        await loadCompleteLibrary(state: nil, refresh: refresh)
    }
    func loadLibrary(state: String?, refresh: Bool = false, next: Bool = false) async {
        guard connected else { return }
        if !next && (state != libraryState || refresh) {
            libraryGeneration = UUID(); libraryPage = 0; loadingLibrary = false
            if state != libraryState { library = []; libraryTotal = nil }
        }
        if !next && !refresh && state == libraryState && libraryPage > 0 { return }
        guard !loadingLibrary, !next || hasMoreLibrary else { return }
        libraryState = state; loadingLibrary = true; libraryError = nil
        // Reloading the list on screen updates it in place, page by page, and
        // drops entries that left it only once the last page arrives. The list
        // never shrinks to its first page, so the scroll position holds.
        let keeping = !next && !library.isEmpty
        let attempt = connectionID, request = libraryGeneration, page = next ? libraryPage + 1 : 1
        defer { if libraryGeneration == request { loadingLibrary = false } }
        do {
            let response = try await api.library(validCredential(), page: page, state: state)
            try Task.checkCancellation()
            guard connectionID == attempt, libraryGeneration == request else { return }
            if !next { refreshSeen = keeping ? [] : nil }
            var known = next ? (refreshSeen ?? Set(library.map(\.id))) : []
            let additions = response.items.filter { known.insert($0.id).inserted }
            if next && additions.isEmpty && response.hasNext { throw MangaBakaError.message("This page returned no new entries. Pull to refresh your library.") }
            if refreshSeen != nil {
                library = LibraryListMerge.merging(additions, into: library, keepingOnly: response.hasNext ? nil : known)
                refreshSeen = response.hasNext ? known : nil
            } else {
                library = next ? library + additions : additions
            }
            for entry in response.items { entries[entry.id] = entry }
            libraryPage = page; hasMoreLibrary = response.hasNext; libraryTotal = response.total
            if !response.hasNext { libraryCompletedAt = Date(); completedRevision = revision }
            // The whole list, every state, is the reading list as it is now.
            if !response.hasNext, state == nil, let id = profile?.id {
                setReadingList(MangaBakaReadingList(accountID: id, library: library))
            } else {
                noteList(response.items.map { entry -> (Int, MangaBakaReadingList.Entry?) in (entry.id, MangaBakaReadingList.Entry(entry)) })
            }
        } catch is CancellationError {} catch { if connectionID == attempt, libraryGeneration == request { libraryError = error.localizedDescription } }
    }
    func loadEntry(_ series: MangaBakaSeries) async throws -> MangaBakaLibraryEntry? {
        let attempt = connectionID
        do {
            let value = try await api.entry(id: series.id, credential: validCredential())?.attaching(series)
            guard attempt == connectionID else { throw CancellationError() }
            entries[series.id] = value
            noteList([(series.id, value.map(MangaBakaReadingList.Entry.init))])
            return value
        } catch {
            guard attempt == connectionID else { throw CancellationError() }
            throw error
        }
    }
    func save(_ series: MangaBakaSeries, update: MangaBakaLibraryUpdate, existing: Bool, expectedConnection: UUID? = nil) async throws {
        guard expectedConnection.map({ $0 == connectionID }) ?? true else { throw CancellationError() }
        guard saving.insert(series.id).inserted else { throw MangaBakaError.message("This entry is already being saved.") }
        let attempt = connectionID
        defer { saving.remove(series.id) }
        let key = try await validCredential()
        try await api.save(id: series.id, update: update, existing: existing, credential: key)
        guard attempt == connectionID else { throw CancellationError() }
        do {
            guard let confirmed = try await api.entry(id: series.id, credential: key)?.attaching(series) else { throw MangaBakaError.invalidResponse }
            guard attempt == connectionID else { throw CancellationError() }
            entries[series.id] = confirmed
            noteList([(series.id, MangaBakaReadingList.Entry(confirmed))])
            notice = "Saved to MangaBaka."
        } catch is CancellationError { throw CancellationError() }
        catch {
            guard attempt == connectionID else { throw CancellationError() }
            noteList([(series.id, MangaBakaReadingList.Entry(state: update.state, chapter: update.chapter))])
            notice = "Saved on MangaBaka. Refresh to load the latest progress."
        }
        libraryPage = 0; revision = UUID()
    }
    func progressEntry(for link: MangaSourceLink, expectedConnection: UUID) async throws -> MangaBakaLibraryEntry {
        try checkProgressAccount(link, connection: expectedConnection)
        let key = try await validCredential()
        try checkProgressAccount(link, connection: expectedConnection)
        guard let entry = try await api.entry(id: link.library.seriesID, credential: key) else {
            try checkProgressAccount(link, connection: expectedConnection)
            noteList([(link.library.seriesID, nil)])
            throw MangaBakaError.message("Add this title to your MangaBaka library before updating progress.")
        }
        try checkProgressAccount(link, connection: expectedConnection)
        guard entry.id == link.library.seriesID else { throw MangaBakaError.invalidResponse }
        noteList([(entry.id, MangaBakaReadingList.Entry(entry))])
        return entry
    }
    /// Re-read the remote value and patch only forward chapter progress on the
    /// linked account. The result is kept in the sync log for the series page.
    func advanceChapterProgress(for link: MangaSourceLink, chapter: Double, expectedConnection: UUID,
                                isAllowed: @escaping () -> Bool) async throws -> Double {
        let previous = syncLog.record(for: link.id)
        do {
            let value = try await sendChapterProgress(for: link, chapter: chapter, expectedConnection: expectedConnection, isAllowed: isAllowed)
            setSync(.init(outcome: .synced, chapter: value), for: link)
            return value
        } catch is CancellationError {
            if syncLog.record(for: link.id)?.outcome == .pending { setSync(previous, for: link) }
            throw CancellationError()
        } catch {
            setSync(.init(outcome: .failed, chapter: chapter, message: error.localizedDescription), for: link)
            throw error
        }
    }
    private func sendChapterProgress(for link: MangaSourceLink, chapter: Double, expectedConnection: UUID,
                                     isAllowed: @escaping () -> Bool) async throws -> Double {
        _ = try MangaBakaProgressUpdate(chapter: chapter)
        try checkProgressAccount(link, connection: expectedConnection)
        guard isAllowed() else { throw CancellationError() }
        let id = link.library.seriesID
        guard saving.insert(id).inserted else { throw MangaBakaError.message("This entry is being saved. Try again in a moment.") }
        defer { saving.remove(id) }
        let key = try await validCredential()
        try checkProgressAccount(link, connection: expectedConnection)
        guard isAllowed() else { throw CancellationError() }
        setSync(.init(outcome: .pending, chapter: chapter), for: link)
        guard let entry = try await api.entry(id: id, credential: key) else {
            try checkProgressAccount(link, connection: expectedConnection)
            guard isAllowed() else { throw CancellationError() }
            // Reading a linked series is what puts it in the list.
            let update = try MangaBakaLibraryUpdate(state: MangaBakaReadingStatus.reading.rawValue, chapter: chapter, volume: nil, rating: nil, note: nil, isPrivate: true)
            return try await write(update, id: id, existing: false, credential: key, link: link, connection: expectedConnection)?.chapter ?? chapter
        }
        try checkProgressAccount(link, connection: expectedConnection)
        guard isAllowed() else { throw CancellationError() }
        guard entry.id == id else { throw MangaBakaError.invalidResponse }
        guard MangaProgressPolicy.shouldAdvance(current: entry.chapter, proposed: chapter) else {
            applyProgressEntry(entry); return entry.chapter ?? 0
        }
        if [MangaBakaReadingStatus.planToRead.rawValue, MangaBakaReadingStatus.considering.rawValue].contains(entry.state) {
            // Started now. Everything else is sent back as it was just read.
            let update = try MangaBakaLibraryUpdate(state: MangaBakaReadingStatus.reading.rawValue, chapter: chapter, volume: entry.volume,
                                                    rating: entry.rating, note: entry.note, isPrivate: entry.isPrivate)
            return try await write(update, id: id, existing: true, credential: key, link: link, connection: expectedConnection)?.chapter ?? chapter
        }
        let permission = MangaProgressAuthorization(isAllowed)
        try await api.updateChapterProgress(id: id, chapter: chapter, credential: key, isAllowed: { [weak self] in
            guard let owner = self else { return false }
            return await MainActor.run {
                guard owner.connected, owner.connectionID == expectedConnection, owner.profile?.id == link.library.accountID else { return false }
                return permission.permits()
            }
        })
        try checkProgressAccount(link, connection: expectedConnection)
        // A confirmed write remains successful if only the follow-up read fails.
        if let confirmed = try? await api.entry(id: id, credential: key) {
            try checkProgressAccount(link, connection: expectedConnection)
            applyProgressEntry(confirmed)
            return confirmed.chapter ?? chapter
        }
        try checkProgressAccount(link, connection: expectedConnection)
        libraryPage = 0; revision = UUID()
        notice = "Chapter progress saved on MangaBaka. Refresh to see the latest value."
        return chapter
    }
    /// Saves a whole entry for a linked series and reads it back. A confirmed
    /// write stays saved if only the follow-up read fails.
    private func write(_ update: MangaBakaLibraryUpdate, id: Int, existing: Bool, credential: MangaBakaCredential,
                       link: MangaSourceLink, connection: UUID) async throws -> MangaBakaLibraryEntry? {
        try await api.save(id: id, update: update, existing: existing, credential: credential)
        let confirmed = try? await api.entry(id: id, credential: credential)
        try checkProgressAccount(link, connection: connection)
        if let confirmed { applyProgressEntry(confirmed) }
        else { noteList([(id, MangaBakaReadingList.Entry(state: update.state, chapter: update.chapter))]); libraryPage = 0; revision = UUID() }
        return confirmed
    }
    /// Changes only the reading status. A series not in the list yet is added as
    /// a private entry, at the chapter read on this device.
    func setStatus(_ status: MangaBakaReadingStatus, seriesID id: Int, readChapter: Double?) async throws {
        guard connected else { throw MangaBakaError.unauthorized }
        guard saving.insert(id).inserted else { throw MangaBakaError.message("This entry is being saved. Try again in a moment.") }
        defer { saving.remove(id) }
        let connection = connectionID
        let key = try await validCredential()
        let current = try await api.entry(id: id, credential: key)
        guard connection == connectionID else { throw CancellationError() }
        let started = status != .planToRead && status != .considering
        let update = try MangaBakaLibraryUpdate(state: status.rawValue, chapter: current == nil ? (started ? readChapter : nil) : current?.chapter,
                                                volume: current?.volume, rating: current?.rating, note: current?.note, isPrivate: current?.isPrivate ?? true)
        try await api.save(id: id, update: update, existing: current != nil, credential: key)
        let confirmed = try? await api.entry(id: id, credential: key)
        guard connection == connectionID else { throw CancellationError() }
        if let confirmed { applyProgressEntry(confirmed) }
        else { noteList([(id, MangaBakaReadingList.Entry(state: update.state, chapter: update.chapter))]); entries[id] = nil; libraryPage = 0; revision = UUID() }
    }
    /// Reads one entry for a series page that shows its status. Quiet: the page works without it.
    func loadEntryIfNeeded(_ id: Int) async {
        guard connected, id > 0, entries[id] == nil else { return }
        let connection = connectionID
        guard let key = try? await validCredential(), let entry = try? await api.entry(id: id, credential: key),
              connection == connectionID, entry.id == id, entries[id] == nil else { return }
        entries[id] = entry
        noteList([(id, MangaBakaReadingList.Entry(entry))])
    }
    private func checkProgressAccount(_ link: MangaSourceLink, connection: UUID) throws {
        guard !Task.isCancelled, connected, connection == connectionID, profile?.id == link.library.accountID else { throw CancellationError() }
    }
    private func applyProgressEntry(_ entry: MangaBakaLibraryEntry) {
        let series = entries[entry.id]?.series ?? library.first(where: { $0.id == entry.id })?.series
        let value = series.flatMap { try? entry.attaching($0) } ?? entry
        entries[entry.id] = value
        library = library.map { $0.id == value.id ? value : $0 }
        noteList([(value.id, MangaBakaReadingList.Entry(value))])
        libraryPage = 0; revision = UUID()
    }
    func remove(_ series: MangaBakaSeries, expectedConnection: UUID? = nil) async throws {
        guard expectedConnection.map({ $0 == connectionID }) ?? true else { throw CancellationError() }
        guard saving.insert(series.id).inserted else { return }
        let attempt = connectionID
        defer { saving.remove(series.id) }
        try await api.remove(id: series.id, credential: validCredential())
        guard attempt == connectionID else { throw CancellationError() }
        entries[series.id] = nil; library.removeAll { $0.id == series.id }; libraryPage = 0
        noteList([(series.id, nil)])
        notice = "Removed from your MangaBaka library."; revision = UUID()
    }

    // MARK: Reading list and sync results

    // A link to a MangaBaka series says which MangaBaka page a saved series
    // belongs to. It is not tracking: only the reading list says what is in
    // the person's MangaBaka list, with which status.

    /// The connected account's whole reading list as last checked, kept on
    /// this device so the library can show what is tracked without a request.
    @Published private(set) var readingList: MangaBakaReadingList?
    @Published private(set) var checkingList = false
    @Published private(set) var listCheckError: String?
    /// Set when the check stopped for the account or the connection, not this list.
    @Published private(set) var listCheckProblem: MangaBakaRunProblem?
    /// Entries read so far by a running check, and the list's size when MangaBaka gives it.
    @Published private(set) var listCheckLoaded = 0
    @Published private(set) var listCheckTotal: Int?
    /// The last chapter update sent for each linked series on this device.
    @Published private(set) var syncLog = MangaBakaSyncLog()
    private var listCheck: Task<Void, Never>?

    /// The list for the connected account, or nil when it hasn't been checked.
    var currentReadingList: MangaBakaReadingList? {
        guard let list = readingList, connected, list.accountID == profile?.id else { return nil }
        return list
    }
    /// Where a series with these links stands with the connected account.
    func trackingState(_ links: [MangaSourceLink]) -> MangaBakaTrackingState {
        MangaBakaTrackingState(links: links, accountID: connected ? profile?.id : nil, list: currentReadingList)
    }
    /// The last sync result for this link, when it was sent with the connected account.
    func syncRecord(_ link: MangaSourceLink?) -> MangaBakaSyncRecord? {
        guard let link, connected, link.library.accountID == profile?.id else { return nil }
        return syncLog.record(for: link.id)
    }

    /// Reads the whole reading list, every page, without changing the list on
    /// screen. A check already running is joined rather than started twice.
    func checkReadingList() async {
        if let listCheck { await listCheck.value; return }
        guard connected else { listCheckError = "Connect MangaBaka to check your reading list."; listCheckProblem = .signIn; return }
        let connection = connectionID
        checkingList = true; listCheckError = nil; listCheckProblem = nil; listCheckLoaded = 0; listCheckTotal = nil
        let work = Task { [weak self] in
            guard let self else { return }
            defer { if self.connectionID == connection { self.checkingList = false; self.listCheck = nil } }
            do {
                if self.profile == nil { await self.refreshProfile() }
                guard connection == self.connectionID else { throw CancellationError() }
                guard let accountID = self.profile?.id else { throw MangaBakaError.unauthorized }
                var all: [MangaBakaLibraryEntry] = [], seen = Set<Int>(), page = 1
                while true {
                    try Task.checkCancellation()
                    let response = try await self.api.library(self.validCredential(), page: page, state: nil)
                    guard connection == self.connectionID else { throw CancellationError() }
                    let fresh = response.items.filter { seen.insert($0.id).inserted }
                    all += fresh
                    self.listCheckLoaded = all.count; self.listCheckTotal = response.total
                    guard response.hasNext else { break }
                    guard !fresh.isEmpty else { throw MangaBakaError.message("MangaBaka sent the same page twice. Try the check again.") }
                    page += 1
                }
                for entry in all { self.entries[entry.id] = entry }
                self.setReadingList(MangaBakaReadingList(accountID: accountID, library: all))
            } catch is CancellationError {} catch {
                if connection == self.connectionID {
                    self.listCheckProblem = MangaBakaRunProblem(error)
                    self.listCheckError = self.listCheckProblem?.message ?? error.localizedDescription
                }
            }
        }
        listCheck = work
        await work.value
    }
    /// Checks the list when it was never checked for this account, or not for `age` seconds.
    func checkReadingListIfStale(age: TimeInterval = 6 * 3600) async {
        guard connected, !checkingList else { return }
        if let list = currentReadingList, Date().timeIntervalSince(list.checkedAt) < age { return }
        await checkReadingList()
    }

    /// Adds a linked series to the reading list. The entry is read first: one
    /// already in the list (added elsewhere since the check) is left exactly as
    /// it is. Throws for connection and account problems.
    func addToReadingList(_ item: MangaBakaTrackingCheck.Item, update: MangaBakaLibraryUpdate,
                          expectedConnection: UUID) async throws -> MangaBakaAddOutcome {
        let id = item.seriesID
        guard connected, expectedConnection == connectionID, profile?.id == item.link.library.accountID else { throw CancellationError() }
        guard saving.insert(id).inserted else { return .failed("This entry is being saved. Try again in a moment.") }
        defer { saving.remove(id) }
        let key = try await validCredential()
        guard expectedConnection == connectionID else { throw CancellationError() }
        if let existing = try await api.entry(id: id, credential: key) {
            guard expectedConnection == connectionID else { throw CancellationError() }
            noteList([(id, MangaBakaReadingList.Entry(existing))])
            return .alreadyInList(.init(existing))
        }
        guard expectedConnection == connectionID else { throw CancellationError() }
        try await api.save(id: id, update: update, existing: false, credential: key)
        guard expectedConnection == connectionID else { throw CancellationError() }
        // A confirmed write stays added if only the follow-up read fails.
        let confirmed = try? await api.entry(id: id, credential: key)
        guard expectedConnection == connectionID else { throw CancellationError() }
        let entry = confirmed.map(MangaBakaReadingList.Entry.init) ?? .init(state: update.state, chapter: update.chapter)
        noteList([(id, entry)])
        libraryPage = 0; revision = UUID()
        return .added(entry)
    }

    private func setReadingList(_ list: MangaBakaReadingList?) {
        readingList = list
        #if DEBUG
        if previewAccounts { return }
        #endif
        guard let id = activeAccountID else { return }
        let file = listFile(id)
        guard let list, let data = try? JSONEncoder().encode(list) else { try? FileManager.default.removeItem(at: file); return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    /// Keeps a checked list current as entries are read, saved or removed.
    /// An unchecked list stays unchecked: one entry says nothing about the rest.
    /// `changes` pairs series ids with their entry, or nil when not in the list.
    private func noteList(_ changes: [(Int, MangaBakaReadingList.Entry?)]) {
        guard var list = currentReadingList else { return }
        for (id, entry) in changes where id > 0 {
            if let entry { list.entries[id] = entry } else { list.remove(id) }
        }
        guard list != readingList else { return }
        setReadingList(list)
    }
    private func setSync(_ record: MangaBakaSyncRecord?, for link: MangaSourceLink) {
        if let record { syncLog.set(record, for: link.id) } else { syncLog.clear(link.id) }
        #if DEBUG
        if previewAccounts { return }
        #endif
        guard let data = try? JSONEncoder().encode(syncLog) else { return }
        try? FileManager.default.createDirectory(at: syncLogFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: syncLogFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private var privateDirectory: URL {
        cacheDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangaBakaPrivate", isDirectory: true)
    }
    private func listFile(_ id: UUID) -> URL { privateDirectory.appendingPathComponent(id.uuidString.lowercased() + ".list.json") }
    private var syncLogFile: URL { privateDirectory.appendingPathComponent("progress-sync.json") }
    private func storedList(_ id: UUID) -> MangaBakaReadingList? {
        #if DEBUG
        if previewAccounts { return nil }
        #endif
        guard let data = try? Data(contentsOf: listFile(id)) else { return nil }
        return try? JSONDecoder().decode(MangaBakaReadingList.self, from: data)
    }
}

/// Public catalog records for slim series, shared by every card. Cards that
/// show a record watch this; the rest of the app doesn't redraw when a batch
/// arrives while scrolling.
@MainActor
final class MangaBakaCatalogDetails: ObservableObject {
    static let shared = MangaBakaCatalogDetails()
    @Published private(set) var records: [Int: MangaBakaSeries] = [:]
    func complete(_ series: MangaBakaSeries) -> MangaBakaSeries { records[series.id] ?? series }
    /// One change for the whole batch.
    func add(_ values: [MangaBakaSeries]) {
        guard !values.isEmpty else { return }
        var next = records
        for value in values { next[value.id] = value }
        records = next
    }
}
