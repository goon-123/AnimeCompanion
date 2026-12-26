import SwiftUI
import CryptoKit
import AnimeCore

@MainActor
final class MangaExtensionStore: ObservableObject, MangaCatalogLoading {
    @Published private(set) var state = MangaExtensionState()
    @Published private(set) var catalog: MangaExtensionCatalog?
    @Published private(set) var lastRefresh: Date?
    @Published private(set) var refreshing = false
    @Published private(set) var installing: String?
    @Published private(set) var updatingAll = false
    @Published private(set) var updateProgress = ""
    /// Progress of a bulk remove or turn-off from the sources page.
    @Published private(set) var bulkProgress: String?
    @Published private(set) var notice: String?
    @Published private(set) var loading = true
    @Published private(set) var unreadableState = false
    @Published private var settingsVersions: [String: String] = [:]
    @Published private var sourceRevisions: [String: String] = [:]
    @Published var error: String?
    private let client = MangaRepositoryClient()
    private let storage: MangaExtensionStorage
    private let settingsVault = MangaSourceSettingsVault()
    private var settingsCache: [String: MangaSourceSettings] = [:]
    private var writingSettings = false
    /// Packages sync couldn't download, and when to try them again.
    private var syncRetries: [String: (version: Int64, after: Date)] = [:]
    private var loaded = false
    private var loadTask: Task<Void, Never>?
    init() {
        var directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangaExtensions", isDirectory: true)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-manga-extensions") {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("manga-ui-\(UUID().uuidString)", isDirectory: true)
        }
        #endif
        storage = MangaExtensionStorage(directory: directory)
    }
    var busy: Bool { loading || refreshing || installing != nil || updatingAll || unreadableState || writingSettings || bulkProgress != nil }
    var updates: [MangaExtensionDescriptor] { catalog?.updates(for: state.installations) ?? [] }
    func installed(_ id: String) -> InstalledMangaExtension? { state.installations.first { $0.id == id } }
    func update(for entry: InstalledMangaExtension) -> MangaExtensionDescriptor? {
        catalog?.update(for: entry)
    }
    func load(refreshCatalog: Bool = true) async {
        if let loadTask { await loadTask.value }
        else if !loaded {
            loaded = true
            let task = Task { [weak self] in
                guard let self else { return }
                await self.loadLocalState()
            }
            loadTask = task; await task.value
        }
        #if DEBUG
        if MangaReaderPreview.active { return }
        #endif
        // Cloud sync only needs the installed local state. A catalog download
        // must not delay its initial check or the app's foreground arrival.
        if refreshCatalog && state.repositoryAdded && !unreadableState && Date().timeIntervalSince(lastRefresh ?? .distantPast) > 6 * 3600 { await refresh() }
    }
    private func loadLocalState() async {
        defer { loading = false; loadTask = nil }
        #if DEBUG
        if MangaReaderPreview.active {
            state = MangaReaderPreview.extensionState; catalog = MangaReaderPreview.catalog; return
        }
        #endif
        do {
            state = try await storage.load()
            if state.repositoryAdded, let cached = try? await storage.cachedCatalog() {
                catalog = cached.catalog; lastRefresh = cached.fetchedAt
            }
        } catch {
            unreadableState = true
            self.error = "Saved manga extensions could not be read. Existing files have been kept. Reopen the app before changing them."
        }
    }
    /// `quiet` is the automatic launch check: it leaves the extension
    /// manager's notice and error alone, and a failure (offline) is silent.
    func refresh(link: String = "https://keiyoushi.github.io", quiet: Bool = false) async {
        guard !refreshing, installing == nil, !updatingAll, !unreadableState, !loading else { return }
        refreshing = true
        if !quiet { error = nil; notice = nil }
        defer { refreshing = false }
        do {
            let repository = try MangaRepository(link)
            let value = try await client.catalog(repository: repository)
            try Task.checkCancellation()
            let cached = CachedMangaCatalog(catalog: value)
            state = try await storage.saveCatalog(cached)
            catalog = value; lastRefresh = cached.fetchedAt
            if !quiet { notice = updates.isEmpty ? "Extensions are up to date." : "\(updates.count) extension update(s) available." }
        } catch is CancellationError {} catch { if !quiet { self.error = error.localizedDescription } }
    }
    /// Checks the repository for newer versions of installed extensions when
    /// the app starts or returns after a while, at most every 30 minutes.
    func checkForUpdates() async {
        await load(refreshCatalog: false)
        #if DEBUG
        if MangaReaderPreview.active { return }
        #endif
        guard state.repositoryAdded, !state.installations.isEmpty, !unreadableState,
              Date().timeIntervalSince(lastRefresh ?? .distantPast) > 30 * 60 else { return }
        await refresh(quiet: true)
    }
    /// Updates the Home banner offers: ones this runtime can run, without
    /// mature extensions unless the person shows them.
    func availableUpdates(includeAdult: Bool) -> [MangaExtensionDescriptor] {
        updates.filter { $0.supportsRuntime && (includeAdult || !$0.adult) }
    }
    /// `languages` applies to a new installation; `nil` keeps every language.
    /// Updates keep whatever languages the person already chose.
    func install(_ entry: MangaExtensionDescriptor, languages: Set<String>? = nil) async {
        guard !busy else { return }
        error = nil; notice = nil
        do { try await installPackage(entry, languages: languages); notice = "\(entry.name) is ready." }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    func setLanguages(_ id: String, _ languages: Set<String>?) async {
        guard !busy else { return }
        do { state = try await storage.setLanguages(id, languages: languages) } catch { self.error = error.localizedDescription }
    }
    private func installPackage(_ entry: MangaExtensionDescriptor, languages: Set<String>? = nil) async throws {
        installing = entry.id; defer { installing = nil }
        var descriptor = try await client.verifiedDescriptor(entry)
        var apk = try await client.package(descriptor)
        do { try verify(apk, descriptor: descriptor) }
        catch MangaExtensionError.checksumMismatch {
            // A replaced upstream asset or stale CDN response gets one fresh
            // metadata/download attempt; mismatched bytes are never installed.
            descriptor = try await client.verifiedDescriptor(entry, refresh: true)
            apk = try await client.package(descriptor)
            try verify(apk, descriptor: descriptor)
        }
        let inspection = try await MangaRuntime.inspect(apk, modern: descriptor.modernAPI)
        try Task.checkCancellation()
        let previous = installed(entry.id)
        let installation = try InstalledMangaExtension(descriptor: descriptor, inspection: inspection, enabled: previous?.enabled ?? true,
                                                       languages: previous.map(\.languages) ?? languages)
        state = try await storage.commit(installation, apk: apk)
        for source in previous?.sources ?? [] { MangaRuntime.releaseKeptSource(source.id) }
    }
    /// `only` limits the run to those extensions (the page's selection).
    func updateAll(includeAdult: Bool, only: Set<String>? = nil) async {
        guard !busy else { return }
        let pending = updates.filter { $0.supportsRuntime && (includeAdult || !$0.adult) && (only?.contains($0.id) ?? true) }
        guard !pending.isEmpty else { return }
        updatingAll = true; error = nil; notice = nil
        defer { updatingAll = false; updateProgress = "" }
        var complete = 0, failures: [String] = []
        for (index, entry) in pending.enumerated() {
            if Task.isCancelled { break }
            updateProgress = "\(index + 1) of \(pending.count) · \(entry.name)"
            do { try await installPackage(entry); complete += 1 }
            catch is CancellationError { break }
            catch { failures.append("\(entry.name): \(error.localizedDescription)") }
        }
        notice = "Updated \(complete) of \(pending.count) extensions." + (Task.isCancelled ? " Update stopped." : "")
        if !failures.isEmpty { error = failures.joined(separator: "\n") }
    }
    func retryLoad() async {
        guard !loading, !refreshing, installing == nil, !updatingAll else { return }
        loaded = false; unreadableState = false; loading = true; error = nil
        await load()
    }
    func setEnabled(_ id: String, _ enabled: Bool) async {
        guard !busy else { return }
        do { state = try await storage.setEnabled(id, enabled: enabled) } catch { self.error = error.localizedDescription }
    }
    /// Turns several extensions on or off, one write at a time.
    func setEnabled(_ ids: [String], _ enabled: Bool) async {
        guard !busy, !ids.isEmpty else { return }
        error = nil; notice = nil
        defer { bulkProgress = nil }
        var failures: [String] = []
        for (index, id) in ids.enumerated() {
            bulkProgress = "\(enabled ? "Turning on" : "Turning off") \(index + 1) of \(ids.count)"
            do { state = try await storage.setEnabled(id, enabled: enabled) }
            catch { failures.append("\(installed(id)?.descriptor.name ?? id): \(error.localizedDescription)") }
        }
        notice = "\(enabled ? "Turned on" : "Turned off") \(ids.count - failures.count) of \(ids.count) extensions."
        if !failures.isEmpty { error = failures.joined(separator: "\n") }
    }
    /// Removes several extensions with their sessions, caches and settings links.
    func remove(_ ids: [String]) async {
        guard !busy, !ids.isEmpty else { return }
        error = nil; notice = nil
        defer { bulkProgress = nil }
        var failures: [String] = []
        for (index, id) in ids.enumerated() {
            bulkProgress = "Removing \(index + 1) of \(ids.count)"
            let name = installed(id)?.descriptor.name ?? id
            do { try await removePackage(id) } catch { failures.append("\(name): \(error.localizedDescription)") }
        }
        let removed = ids.count - failures.count
        notice = removed == 1 ? "Removed 1 extension." : "Removed \(removed) extensions."
        if !failures.isEmpty { error = failures.joined(separator: "\n") }
    }
    func remove(_ id: String) async {
        guard !busy else { return }
        do { try await removePackage(id) } catch { self.error = error.localizedDescription }
    }
    private func removePackage(_ id: String) async throws {
        let previous = installed(id)
        do {
            state = try await storage.remove(id)
            if let previous, let digest = previous.descriptor.sha256 {
                for source in previous.sources {
                    let key = MangaRuntime.sessionKey(apkSHA256: digest, sourceID: source.id)
                    MangaSourceCookieJar.shared.clear(source: key)
                    MangaWebsiteProfiles.stores[key] = nil
                }
            }
            for source in previous?.sources ?? [] {
                MangaRuntime.releaseKeptSource(source.id)
                MangaRuntime.removeCache(sourceID: source.id)
            }
        }
    }
    /// A catalog extension downloaded and verified exactly as an installation
    /// would be, and inspected, but kept only in memory: nothing is saved and
    /// the package is gone when the caller lets go of it.
    func temporaryPackage(_ entry: MangaExtensionDescriptor) async throws -> (InstalledMangaExtension, Data) {
        var descriptor = try await client.verifiedDescriptor(entry)
        var apk = try await client.package(descriptor)
        do { try verify(apk, descriptor: descriptor) }
        catch MangaExtensionError.checksumMismatch {
            descriptor = try await client.verifiedDescriptor(entry, refresh: true)
            apk = try await client.package(descriptor)
            try verify(apk, descriptor: descriptor)
        }
        let inspection = try await MangaRuntime.inspect(apk, modern: descriptor.modernAPI)
        try Task.checkCancellation()
        return (try InstalledMangaExtension(descriptor: descriptor, inspection: inspection, enabled: true, languages: nil), apk)
    }
    func removeRepository() async {
        guard !busy else { return }
        do { state = try await storage.removeRepository(); catalog = nil; lastRefresh = nil } catch { self.error = error.localizedDescription }
    }
    /// Packages are fetched from the original allowlisted repository and go
    /// through the same release digest and runtime inspection as a manual
    /// installation. Synced metadata never supplies executable bytes.
    /// A pass downloads up to `limit` and says when there are more, so what is
    /// done so far is kept in between. One that can't be had doesn't hold up the rest.
    func applyDeviceSync(expected: [String: Data], desired: [String: Data], payload: DeviceSyncPayload, limit: Int = 8,
                         progress: (String) -> Void = { _ in }) async -> SyncPass {
        let ids = Set(expected.keys).union(desired.keys).filter { $0.hasPrefix("extension.") && expected[$0] != desired[$0] }.sorted()
            .compactMap { key in (try? DeviceSyncCoding.string(String(key.dropFirst(10)))).map { (key: key, id: $0) } }
        let repository = "extensions.repository", repositoryChanges = expected[repository] != desired[repository]
        guard !ids.isEmpty || repositoryChanges else { return SyncPass() }
        guard !busy else { return SyncPass(notice: "AniNext was busy with its sources. They come with the next sync or restore.") }
        var pass = SyncPass(), failed: [String] = []
        // The list first: it has the version to download when the other device's is gone.
        let ownRepository = (try? DeviceSyncCoding.encode(state.repositoryAdded)) == expected[repository]
        let missing = ids.contains { payload.extensions[$0.id]?.package(installed: installed($0.id)?.descriptor, catalog: nil) != nil }
        if payload.repositoryAdded, ownRepository, repositoryChanges || (missing && Date().timeIntervalSince(lastRefresh ?? .distantPast) > 3600) {
            progress("Getting the list of sources…")
            await refresh(quiet: true)
            if !state.repositoryAdded { pass.notice = "The list of sources couldn't be loaded. AniNext will try again." }
        }
        var attempted = 0, left = ids.count
        passes: for (key, id) in ids {
            left -= 1
            if Task.isCancelled { break }
            guard !busy else { pass.more = true; break }
            // Changed here in the meantime: the next pass has it.
            guard installed(id).flatMap({ try? DeviceSyncCoding.encode(DeviceSyncMangaExtension($0)) }) == expected[key] else { continue }
            guard let item = payload.extensions[id] else { await remove(id); continue }
            if let package = item.package(installed: installed(id)?.descriptor, catalog: catalog) {
                if let retry = syncRetries[id], retry.version == package.versionCode, retry.after > Date() { failed.append(package.name); continue }
                guard attempted < limit else { pass.more = true; continue }
                attempted += 1
                progress("Getting \(package.name)" + (left > 0 ? ", \(left) more to check…" : "…"))
                do { try await installPackage(package, languages: item.keptLanguages); syncRetries[id] = nil }
                catch is CancellationError { break passes }
                catch let limited as MangaRepositoryLimit {
                    pass.notice = limited.localizedDescription; pass.more = false
                    return pass
                } catch {
                    // Not asked for again at every pass, twice a minute.
                    syncRetries[id] = (package.versionCode, Date().addingTimeInterval(error is URLError ? 60 : 900))
                    failed.append(package.name); continue
                }
            }
            if let present = installed(id), present.enabled != item.enabled { await setEnabled(id, item.enabled) }
            if item.languages != nil, let present = installed(id), present.languages != item.keptLanguages { await setLanguages(id, item.keptLanguages) }
        }
        if repositoryChanges, !payload.repositoryAdded, ownRepository, !busy { await removeRepository() }
        if !failed.isEmpty { pass.notice = "Couldn't download \(failed.formatted()). A source that is no longer published can't be installed." }
        return pass
    }
    /// What a pass of sync left undone, and whether another one should follow at once.
    struct SyncPass { var notice: String?; var more = false }
    /// "Sync now" asks for everything again.
    func retrySyncedPackages() { syncRetries = [:] }
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int, filters: [MangaSourceFilter]) async throws -> SourceMangaPage {
        #if DEBUG
        if MangaReaderPreview.owns(extensionID) {
            try MangaReaderPreview.requireCheck(sourceID: sourceID)
            return try await MangaReaderPreview.browse(query: query, page: page, filters: filters)
        }
        #endif
        let (entry, apk) = try await storage.package(extensionID)
        guard let source = entry.sources.first(where: { $0.id == sourceID }) else { throw MangaExtensionError.sourceUnavailable }
        try verify(apk, descriptor: entry.descriptor)
        let reference = MangaSourceReference(installation: entry, source: source)
        let settings = try await sourceConfiguration(reference)
        return try await MangaRuntime.browse(apk, source: source, modern: entry.descriptor.modernAPI, mode: mode, query: query, page: page,
            filters: filters, settings: settings)
    }
    func browse(extensionID: String, sourceID: String, mode: String, query: String, page: Int) async throws -> SourceMangaPage {
        try await browse(extensionID: extensionID, sourceID: sourceID, mode: mode, query: query, page: page, filters: [])
    }
    func filters(_ source: MangaSourceReference) async throws -> [MangaSourceFilter] {
        #if DEBUG
        if MangaReaderPreview.owns(source.extensionID) { return try await MangaReaderPreview.filters() }
        #endif
        let (entry, runtimeSource, apk) = try await context(source)
        let settings = try await sourceConfiguration(source)
        return try await MangaRuntime.filters(apk, source: runtimeSource, modern: entry.descriptor.modernAPI, settings: settings)
    }
    func book(_ title: MangaTitleReference) async throws -> MangaBook {
        #if DEBUG
        if MangaReaderPreview.owns(title.source.extensionID) {
            try MangaReaderPreview.requireCheck(sourceID: title.source.sourceID)
            return MangaReaderPreview.book(title.manga)
        }
        #endif
        let (entry, source, apk) = try await context(title.source)
        let settings = try await sourceConfiguration(title.source)
        return try await MangaRuntime.book(apk, source: source, modern: entry.descriptor.modernAPI, manga: title.manga, settings: settings)
    }
    func pages(_ source: MangaSourceReference, chapter: SourceMangaChapter) async throws -> [SourceMangaImage] {
        #if DEBUG
        if MangaReaderPreview.owns(source.extensionID) { return try MangaReaderPreview.pages(chapter) }
        #endif
        let (entry, runtimeSource, apk) = try await context(source)
        let settings = try await sourceConfiguration(source)
        return try await MangaRuntime.pages(apk, source: runtimeSource, modern: entry.descriptor.modernAPI, chapter: chapter, settings: settings)
    }
    func imageData(_ source: MangaSourceReference, image: SourceMangaImage) async throws -> Data {
        #if DEBUG
        if MangaReaderPreview.owns(source.extensionID) { return try MangaReaderPreview.image(image) }
        #endif
        let (entry, runtimeSource, apk) = try await context(source)
        let settings = try await sourceConfiguration(source)
        return try await MangaRuntime.image(apk, source: runtimeSource, modern: entry.descriptor.modernAPI, image: image, settings: settings)
    }
    /// Changes only when a package, saved setting or website session changes.
    /// Reading settings for the first time must not restart a running search.
    func searchRevision(_ source: MangaSourceReference) -> String {
        [installed(source.extensionID)?.descriptor.sha256 ?? "unavailable", sourceRevisions[source.id] ?? "initial"].joined(separator: ":")
    }
    func imageVersion(_ source: MangaSourceReference) -> String {
        let package = installed(source.extensionID)?.descriptor.sha256 ?? "unavailable"
        let settings = settingsVersions[source.id] ?? "unloaded"
        let session = sourceRevisions[source.id] ?? "initial"
        return [package, settings, session].joined(separator: ":")
    }
    func sourceSessionChanged(_ source: MangaSourceReference) {
        sourceRevisions[source.id] = UUID().uuidString
        // New cookies: let the extension start over rather than reuse what it
        // remembered from the old session (a failed key fetch, for example).
        MangaRuntime.releaseKeptSource(source.sourceID)
    }
    func sourceConfiguration(_ source: MangaSourceReference) async throws -> MangaSourceSettings {
        if let value = settingsCache[source.id] { return value }
        #if DEBUG
        if MangaReaderPreview.owns(source.extensionID) {
            let value = try MangaReaderPreview.loadSourceSettings()
            try cacheSettings(value, source: source)
            return value
        }
        #endif
        let value = try await settingsVault.load(source.id)
        if let cached = settingsCache[source.id] { return cached }
        try cacheSettings(value, source: source)
        return value
    }
    func sourceSettings(_ source: MangaSourceReference) async throws -> MangaSourceSettingsSchema {
        #if DEBUG
        if MangaReaderPreview.owns(source.extensionID) { return MangaReaderPreview.sourceSettings }
        #endif
        let (entry, runtimeSource, apk) = try await context(source)
        let settings = try await sourceConfiguration(source)
        let schema = try await MangaRuntime.sourceSettings(apk, source: runtimeSource, modern: entry.descriptor.modernAPI, settings: settings)
        guard schema.sourceID == source.sourceID else { throw MangaExtensionError.invalidSourceSettings }
        return schema
    }
    func saveSourceSettings(_ settings: MangaSourceSettings, source: MangaSourceReference, expectedVersion: String) async throws {
        guard !busy else { throw ServiceError.message("This extension is busy. Try saving source settings again in a moment.") }
        writingSettings = true
        defer { writingSettings = false }
        guard installed(source.extensionID)?.descriptor.sha256 == expectedVersion else {
            throw ServiceError.message("This extension changed while settings were open. Reopen source settings and try again.")
        }
        _ = try await sourceConfiguration(source)
        _ = try settings.encoded()
        #if DEBUG
        if MangaReaderPreview.owns(source.extensionID) {
            try MangaReaderPreview.saveSourceSettings(settings)
            try cacheSettings(settings, source: source)
            return
        }
        #endif
        try await settingsVault.save(settings, sourceID: source.id)
        try cacheSettings(settings, source: source)
    }
    private func cacheSettings(_ settings: MangaSourceSettings, source: MangaSourceReference) throws {
        let data = try settings.encoded()
        if let previous = settingsCache[source.id], previous != settings {
            sourceRevisions[source.id] = UUID().uuidString
        }
        settingsCache[source.id] = settings
        settingsVersions[source.id] = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    private func context(_ source: MangaSourceReference) async throws -> (InstalledMangaExtension, MangaRuntimeSource, Data) {
        let (entry, apk) = try await storage.package(source.extensionID)
        guard let runtimeSource = entry.sources.first(where: { $0.id == source.sourceID }) else { throw MangaExtensionError.sourceUnavailable }
        try verify(apk, descriptor: entry.descriptor)
        return (entry, runtimeSource, apk)
    }
    private func verify(_ data: Data, descriptor: MangaExtensionDescriptor) throws {
        guard let expected = descriptor.sha256 else { throw MangaExtensionError.checksumUnavailable }
        let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard actual == expected else { throw MangaExtensionError.checksumMismatch }
    }
}
