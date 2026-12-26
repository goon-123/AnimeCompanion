import SwiftUI
import Combine
import CoreFoundation
import AnimeCore

@MainActor
final class DeviceSyncStore: ObservableObject {
    private static let bookmarkKey = "deviceSync.folderBookmark.v1"
    private static let deviceKey = "deviceSync.deviceID.v1"
    private static let vendorKey = "deviceSync.vendorID.v1"
    private static let checkedKey = "deviceSync.lastChecked.v1"
    private static let locationKey = "deviceSync.location.v1"
    private static let identityKey = "deviceSync.iCloudIdentity.v1"
    @Published private(set) var location = DeviceSyncLocation.restored(
        saved: UserDefaults.standard.string(forKey: DeviceSyncStore.locationKey),
        hasFolderBookmark: UserDefaults.standard.data(forKey: DeviceSyncStore.bookmarkKey) != nil)
    var connected: Bool { location != nil }
    @Published private(set) var folderName = ""
    @Published private(set) var syncing = false
    @Published private(set) var ready = false
    @Published private(set) var lastChecked = UserDefaults.standard.object(forKey: DeviceSyncStore.checkedKey) as? Date
    @Published private(set) var message: String?
    @Published private(set) var extensionNotice: String?
    /// More sources are waiting to be downloaded.
    private var moreExtensions = false
    @Published var error: String?
    @Published var setupError: String?
    @Published private(set) var backups: [BackupFile] = []
    @Published private(set) var backingUp = false
    @Published private(set) var backupMessage: String?
    @Published var backupError: String?
    /// A backup that was opened and waits for the person's choice.
    @Published var opened: OpenedBackup?
    @Published var openError: String?
    /// Whether this copy was signed with iCloud, so the automatic way can work.
    @Published private(set) var iCloudAvailable = false
    static let dailyBackupKey = "backup.daily.v1"
    private let folderOfBackups = BackupFolder()
    private let github = GitHubSyncFolder()
    /// What was last seen in and sent to the sync place, so a check without
    /// news neither writes nor goes through the whole library.
    private var sent: DeviceSyncDocument?
    private var seen: [DeviceSyncDocument]?
    private var edit: Task<Void, Never>?
    private let files = DeviceSyncFiles()
    private let lifetime = AppDataSession()
    private var journal: DeviceSyncJournal?
    private var folder: URL?
    private var cloudIdentity: Data?
    private var connectionGeneration: UInt64 = 0
    private struct Session {
        let app: AppStore
        let filters: DiscoveryFilterStore
        let playback: PlaybackStore
        let navigation: AppNavigationStore
        let extensions: MangaExtensionStore
        let reading: MangaReadingStore
        let links: MangaSourceLinkStore
    }
    private var session: Session?
    private var preparation: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []
    private var stopped = false
    private var active = false
    private lazy var scheduler = DeviceSyncScheduler { [weak self] in await self?.performSync() }

    func start(session stores: CompanionSessionStores) async {
        guard !stopped, lifetime.isCurrent else { return }
        if let preparation { await preparation.value; return }
        let session = Session(app: stores.app, filters: stores.filters, playback: stores.playback,
            navigation: stores.navigation, extensions: stores.extensions, reading: stores.reading, links: stores.links)
        self.session = session
        // Local preparation survives transient scene changes, so a quick
        // close/reopen cannot leave sync half-initialized until the next timer.
        let task = Task { [weak self] in
            guard let self else { return }
            await self.prepare(session)
        }
        preparation = task; await task.value
    }
    private func prepare(_ session: Session) async {
        await session.reading.load(); await session.links.load()
        await session.extensions.load(refreshCatalog: false)
        guard !stopped, lifetime.isCurrent else { return }
        do {
            let defaults = UserDefaults.standard
            let vendor = UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
            // A restored iOS backup on a second device gets its own writer file.
            if defaults.string(forKey: Self.vendorKey) != vendor || defaults.string(forKey: Self.deviceKey) == nil {
                defaults.set(UUID().uuidString, forKey: Self.deviceKey); defaults.set(vendor, forKey: Self.vendorKey)
            }
            let id = defaults.string(forKey: Self.deviceKey)!
            journal = await files.loadJournal(deviceID: id)
            if location == .github {
                folderName = "GitHub"
            } else if location == .automatic {
                guard let identity = defaults.data(forKey: Self.identityKey) else { throw SyncFileError.accountChanged }
                let cloud = try await files.automaticFolder(matching: identity)
                folder = cloud.url; cloudIdentity = cloud.identity; folderName = "Automatic iCloud"
            } else if let bookmark = defaults.data(forKey: Self.bookmarkKey) {
                let resolved = try await files.resolveBookmark(bookmark)
                folder = resolved.url; folderName = resolved.url.lastPathComponent
                if resolved.refreshed != bookmark { defaults.set(resolved.refreshed, forKey: Self.bookmarkKey) }
            }
            ready = true
        } catch { self.error = error.localizedDescription; ready = true }
        // Changes are collected even while a folder is offline. File-provider
        // operations never gate the launch screen or the local reader.
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        // @Published delivers in willSet. Queue observation until the new
        // value is installed, or the change check would see the old state.
        session.reading.$state.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        session.reading.categories.$value.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        session.links.$state.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        session.extensions.$state.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        session.playback.$progress.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.schedule() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .NSUbiquityIdentityDidChange).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.location == .automatic else { return }
                self.connectionGeneration &+= 1; self.folder = nil
                self.scheduler.requestNow()
            }.store(in: &subscriptions)
        if active && connected { scheduler.activate() }
        iCloudAvailable = await files.automaticAvailable()
        await makeDailyBackup()
    }
    func setActive(_ value: Bool) {
        guard !stopped else { return }
        active = value
        if value && ready && connected { scheduler.activate() }
        else { scheduler.deactivate() }
        if value && ready { Task { await makeDailyBackup() } }
    }
    func stop() {
        stopped = true; scheduler.stop(); preparation?.cancel(); edit?.cancel(); subscriptions.removeAll(); session = nil
    }
    /// Leaving the app: keeps what changed, and sends it if there is time.
    func pause() async {
        guard !active, connected, let session, journal != nil, lifetime.isCurrent else { return }
        let time = SyncBackgroundTime(); time.begin()
        defer { time.end() }
        await scheduler.waitForCurrentSync()
        guard !active, !syncing, journal != nil else { return }
        do {
            journal!.observe(try snapshot(session))
            try await files.saveJournal(journal!)
        } catch { self.error = error.localizedDescription; return }
        if journal!.document != sent { await performSync() }
    }
    /// Settings and reading positions change many times a second. The library is
    /// only compared once they have been still for a moment. GitHub keeps every
    /// version it gets, so it waits longer; leaving the app sends the rest.
    private func schedule() {
        guard connected, ready, active, !stopped else { return }
        edit?.cancel()
        let wait: Duration = location == .github ? .seconds(12) : .seconds(2)
        edit = Task { [weak self] in
            do { try await Task.sleep(for: wait) } catch { return }
            guard let self, self.connected, self.active, !self.stopped, let session = self.session else { return }
            if let journal = self.journal, let current = try? self.snapshot(session), current == journal.observed { return }
            self.scheduler.requestNow()
        }
    }
    func connect(bookmark: Data) async {
        guard !syncing, !stopped else { return }
        scheduler.deactivate()
        syncing = true; setupError = nil
        do {
            let resolved = try await files.resolveBookmark(bookmark)
            try await installConnection(resolved.url, location: .folder, bookmark: resolved.refreshed, identity: nil)
        } catch {
            self.setupError = error.localizedDescription; syncing = false
            if active && connected { scheduler.activate() }
            return
        }
        syncing = false
        if active { scheduler.activate(); await scheduler.waitForCurrentSync() }
    }
    func connectAutomatically() async {
        guard ready, !syncing, !stopped else { return }
        scheduler.deactivate(); syncing = true; error = nil; setupError = nil
        message = "Setting up iCloud…"
        do {
            // An explicit enable also consents to the currently signed-in
            // iCloud account, after an account-change pause.
            let cloud = try await files.automaticFolder()
            try await installConnection(cloud.url, location: .automatic, bookmark: nil, identity: cloud.identity)
        } catch {
            self.setupError = error.localizedDescription; message = nil; syncing = false
            if active && connected { scheduler.activate() }
            return
        }
        syncing = false
        if active { scheduler.activate(); await scheduler.waitForCurrentSync() }
    }
    /// The token goes to this device's Keychain, once GitHub has accepted it.
    func connectGitHub(token pasted: String) async -> Bool {
        guard ready, !syncing, !stopped else { return false }
        guard let token = GitHubSync.clean(pasted) else {
            setupError = "That doesn't look like a GitHub token. Copy the whole line that starts with ghp_."; return false
        }
        scheduler.deactivate(); syncing = true; error = nil; setupError = nil
        do {
            try await github.connect(token: token)
            // A new token for the same connection keeps what is known.
            if location != .github || journal == nil { try await commit(.github, folder: nil, bookmark: nil, identity: nil) }
            sent = nil; seen = nil
        } catch {
            setupError = error.localizedDescription; syncing = false
            if active && connected { scheduler.activate() }
            return false
        }
        syncing = false
        if active { scheduler.activate() }
        return true
    }
    /// For the other device: nothing else has to be made there.
    func gitHubToken() async -> String? { try? await github.token() }
    private func installConnection(_ url: URL, location: DeviceSyncLocation, bookmark: Data?, identity: Data?) async throws {
        try lifetime.check()
        try await files.validateFolder(url, identity: identity)
        try await commit(location, folder: url, bookmark: bookmark, identity: identity)
    }
    private func commit(_ location: DeviceSyncLocation, folder url: URL?, bookmark: Data?, identity: Data?) async throws {
        try lifetime.check()
        let id = UserDefaults.standard.string(forKey: Self.deviceKey) ?? UUID().uuidString
        let next = DeviceSyncJournal(deviceID: id)
        try await files.saveJournal(next)
        try lifetime.check()
        // Only commit the new route after directory access and writes succeed.
        // A rejected selection keeps the previous folder and journal in use.
        let defaults = UserDefaults.standard
        defaults.set(bookmark, forKey: Self.bookmarkKey)
        defaults.set(identity, forKey: Self.identityKey)
        defaults.set(location.rawValue, forKey: Self.locationKey)
        self.location = location; folder = url; cloudIdentity = identity; journal = next
        connectionGeneration &+= 1
        folderName = location == .automatic ? "Automatic iCloud" : location == .github ? "GitHub" : url?.lastPathComponent ?? ""
        sent = nil; seen = nil
        error = nil; setupError = nil; message = nil
    }
    func disconnect() {
        guard !syncing else { return }
        scheduler.deactivate(); folder = nil; location = nil; cloudIdentity = nil
        connectionGeneration &+= 1
        folderName = ""; message = nil; error = nil; setupError = nil; extensionNotice = nil
        sent = nil; seen = nil; edit?.cancel()
        Task { [github] in await github.forget() }
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        UserDefaults.standard.removeObject(forKey: Self.locationKey)
        UserDefaults.standard.removeObject(forKey: Self.identityKey)
        // Both local data and shared snapshots remain available for recovery.
    }
    func syncNow() async {
        session?.extensions.retrySyncedPackages()
        scheduler.requestNow(); await scheduler.waitForCurrentSync()
    }
    private func performSync() async {
        guard ready, connected, let session, journal != nil, !stopped, lifetime.isCurrent else { return }
        guard !syncing, !Task.isCancelled else { return }
        syncing = true; error = nil; message = "Checking for changes…"
        defer { syncing = false }
        do {
            let generation = connectionGeneration
            if location == .automatic {
                guard let identity = cloudIdentity ?? UserDefaults.standard.data(forKey: Self.identityKey) else { throw SyncFileError.accountChanged }
                let cloud = try await files.automaticFolder(matching: identity)
                guard generation == connectionGeneration else { throw CancellationError() }
                folder = cloud.url; cloudIdentity = cloud.identity; folderName = "Automatic iCloud"
            }
            let target = folder, onGitHub = location == .github
            guard onGitHub || target != nil else { throw SyncFileError.access }
            let identity = cloudIdentity
            let before = try snapshot(session)
            journal!.observe(before)
            if journal!.document != sent { try await files.saveJournal(journal!) }
            let remote: [DeviceSyncDocument]
            var locked = 0
            if let target, !onGitHub { remote = try await files.readFolder(target, identity: identity) }
            else { let found = try await github.read(); remote = found.documents; locked = found.locked }
            try lifetime.check(); try Task.checkCancellation()
            guard generation == connectionGeneration else { throw CancellationError() }
            let baseline = try snapshot(session)
            journal!.observe(baseline)
            let news = seen.map { !Self.same($0, remote) } ?? true
            if !news, extensionNotice == nil, !moreExtensions, journal!.document == sent { finish(locked); return }
            for document in remote { try journal!.document.merge(document) }
            journal!.finishBootstrap()
            try journal!.document.validate()
            let desired = journal!.document.values
            // Persist pending remote values before attempting local writes or
            // package downloads, so interruption leaves a retryable journal.
            try await files.saveJournal(journal!)
            guard generation == connectionGeneration else { throw CancellationError() }
            try await apply(expected: baseline, desired: desired, session: session)
            try lifetime.check()
            let actual = try snapshot(session)
            journal!.acceptApplied(actual, baseline: baseline, desired: desired)
            try await files.saveJournal(journal!)
            guard generation == connectionGeneration else { throw CancellationError() }
            let document = journal!.document
            // Nobody needs a file that is there already.
            if document != sent, !remote.contains(document) {
                if let target, !onGitHub { try await files.writeFolder(target, journal: journal!, identity: identity) }
                else { try await github.write(document, device: journal!.deviceID) }
            }
            try lifetime.check()
            guard generation == connectionGeneration else { throw CancellationError() }
            sent = document; seen = remote
            finish(locked)
            // What is done so far is saved and shared; the rest follows right away.
            if moreExtensions { message = "Getting more sources…"; scheduler.requestNow() }
        } catch is CancellationError { message = nil }
        catch { self.error = error.localizedDescription; message = "Local changes are kept and will retry while the app is open." }
    }
    private func finish(_ locked: Int) {
        lastChecked = Date(); UserDefaults.standard.set(lastChecked, forKey: Self.checkedKey)
        message = locked == 0 ? "Up to date." : "Another device uses a different GitHub token. Paste the same one on both."
    }
    /// The order of files says nothing.
    private static func same(_ a: [DeviceSyncDocument], _ b: [DeviceSyncDocument]) -> Bool {
        a.count == b.count && a.allSatisfy { b.contains($0) }
    }

    // MARK: Backups

    private func currentBackup() throws -> DeviceSyncBackup {
        guard let session, ready else { throw ServiceError.message("Your library is still loading. Try again in a moment.") }
        return DeviceSyncBackup(values: try snapshot(session), device: Self.device,
            deviceValues: Self.preferences(DeviceSyncPreferences.deviceKeys),
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }
    private static var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
    func refreshBackups() async { backups = await folderOfBackups.files() }
    func backUpNow() async {
        guard !backingUp else { return }
        backingUp = true; backupError = nil; backupMessage = nil
        defer { backingUp = false }
        do { backups = try await folderOfBackups.save(currentBackup(), as: .manual); backupMessage = "Backed up." }
        catch { backupError = error.localizedDescription }
    }
    /// Once a day, when the app is opened. A library that can't be read is never saved over.
    private func makeDailyBackup() async {
        guard ready, !stopped, !backingUp, lifetime.isCurrent, UserDefaults.standard.object(forKey: Self.dailyBackupKey) as? Bool ?? true else { return }
        let kept = await folderOfBackups.files()
        guard BackupFiles.isDue(last: kept.first { $0.kind == .automatic }?.date), !backingUp, !stopped else { return }
        backingUp = true; defer { backingUp = false }
        do { backups = try await folderOfBackups.save(currentBackup(), as: .automatic); backupError = nil }
        catch { backupError = "Today's backup couldn't be made: " + error.localizedDescription }
    }
    func deleteBackup(_ file: BackupFile) async {
        do { backups = try await folderOfBackups.remove(file) } catch { backupError = error.localizedDescription; await refreshBackups() }
    }
    func openBackup(_ url: URL, copied: Bool = false) async {
        openError = nil
        do { opened = OpenedBackup(name: url.lastPathComponent, backup: try await folderOfBackups.read(url, copied: copied)) }
        catch { openError = error.localizedDescription }
    }
    /// Returns what went wrong, if anything did.
    func restore(_ backup: DeviceSyncBackup, parts: Set<DeviceSyncBackupPart>) async -> String? {
        guard ready, !syncing, let session, !stopped else { return "AniNext is still syncing. Try again in a moment." }
        syncing = true; error = nil; backupMessage = nil; message = "Saving a backup of this device…"
        defer { syncing = false; message = nil; if active && connected { scheduler.requestNow() } }
        do {
            try lifetime.check()
            backups = try await folderOfBackups.save(currentBackup(), as: .beforeRestore)
            message = "Restoring…"
            let baseline = try snapshot(session), incoming = backup.values(for: parts)
            if journal == nil {
                journal = DeviceSyncJournal(deviceID: UserDefaults.standard.string(forKey: Self.deviceKey) ?? UUID().uuidString)
            }
            journal!.observe(baseline)
            try journal!.restore(incoming)
            let desired = baseline.merging(incoming) { _, new in new }
            try await files.saveJournal(journal!)
            // Without sync there is no later pass to finish the downloads.
            try await apply(expected: baseline, desired: desired, session: session, extensionLimit: .max)
            if parts.contains(.settings), backup.device == Self.device, let own = backup.deviceValues {
                for (key, value) in own where DeviceSyncPreferences.deviceKeys.contains(key) { Self.set(value, for: key) }
            }
            try lifetime.check()
            journal!.acceptApplied(try snapshot(session), baseline: baseline, desired: desired)
            try await files.saveJournal(journal!)
            backupMessage = extensionNotice.map { "Restored. " + $0 } ?? "Restored."
            if !connected { extensionNotice = nil }
            return nil
        } catch { return error.localizedDescription }
    }
    private static func preferences(_ keys: Set<String>) -> [String: DeviceSyncPreference] {
        var found: [String: DeviceSyncPreference] = [:]
        let defaults = UserDefaults.standard
        for key in keys {
            guard let value = defaults.object(forKey: key) else { continue }
            if let data = value as? Data { found[key] = .data(data) }
            else if let string = value as? String { found[key] = .string(string) }
            else if let number = value as? NSNumber {
                if CFGetTypeID(number) == CFBooleanGetTypeID() { found[key] = .bool(number.boolValue) }
                else if String(cString: number.objCType).contains("f") || String(cString: number.objCType).contains("d") {
                    found[key] = .decimal(number.doubleValue)
                } else { found[key] = .integer(number.intValue) }
            }
        }
        return found
    }
    private static func set(_ value: DeviceSyncPreference, for key: String) {
        let defaults = UserDefaults.standard
        switch value {
        case .string(let value): defaults.set(value, forKey: key)
        case .bool(let value): defaults.set(value, forKey: key)
        case .integer(let value): defaults.set(value, forKey: key)
        case .decimal(let value): defaults.set(value, forKey: key)
        case .data(let value): defaults.set(value, forKey: key)
        }
    }
    private func snapshot(_ session: Session) throws -> [String: Data] {
        guard !session.reading.loading, !session.reading.unreadable, !session.links.loading, !session.links.unreadable,
              !session.extensions.loading, !session.extensions.unreadableState else {
            throw ServiceError.message("Local data could not be read yet. Reopen the app before syncing; existing files are kept.")
        }
        var payload = DeviceSyncPayload()
        payload.reading = session.reading.state; payload.links = session.links.state
        payload.repositoryAdded = session.extensions.state.repositoryAdded
        for entry in session.extensions.state.installations {
            payload.extensions[entry.id] = DeviceSyncMangaExtension(entry)
        }
        payload.playback = session.playback.progress
        payload.categories = session.reading.categories.value
        payload.preferences = Self.preferences(DeviceSyncPreferences.keys)
        return try payload.encodedValues()
    }
    private func apply(expected: [String: Data], desired: [String: Data], session: Session, extensionLimit: Int = 8) async throws {
        let decoded = try DeviceSyncPayload(values: desired)
        try lifetime.check()
        if expected.filter({ $0.key.hasPrefix("book.") || $0.key.hasPrefix("reader.") }) != desired.filter({ $0.key.hasPrefix("book.") || $0.key.hasPrefix("reader.") }) {
            try await session.reading.applyDeviceSync(expected: expected, desired: desired)
        }
        // After the titles they belong to.
        let shelves = { (values: [String: Data]) in values.filter { $0.key.hasPrefix("category.") || $0.key.hasPrefix("shelf.") } }
        if shelves(expected) != shelves(desired) { try session.reading.categories.applyDeviceSync(expected: expected, desired: desired) }
        if expected.filter({ $0.key.hasPrefix("link.") }) != desired.filter({ $0.key.hasPrefix("link.") }) {
            try await session.links.applyDeviceSync(expected: expected, desired: desired)
        }
        try lifetime.check()
        if expected.filter({ $0.key.hasPrefix("playback.") }) != desired.filter({ $0.key.hasPrefix("playback.") }) {
            try session.playback.applyDeviceSync(expected: expected, desired: desired)
        }
        // Recheck the live defaults after actor hops, and apply only unchanged
        // fields. @AppStorage then updates all already-mounted pages.
        let current = try snapshot(session)
        let patched = DeviceSyncPayload.patch(current: current, expected: expected, desired: desired)
        let defaults = UserDefaults.standard
        var changedPreferences = false
        for key in DeviceSyncPreferences.keys where patched["preference." + key] != current["preference." + key] {
            try lifetime.check()
            changedPreferences = true
            guard let data = patched["preference." + key] else { defaults.removeObject(forKey: key); continue }
            Self.set(try DeviceSyncCoding.decode(DeviceSyncPreference.self, data), for: key)
        }
        if changedPreferences {
            session.app.includeAdult = defaults.bool(forKey: "content.includeAdult")
            session.app.mangaBakaContent = MangaBakaContentFilter(saved: defaults.string(forKey: MangaBakaContentFilter.storageKey), legacyIncludeAdult: session.app.includeAdult)
            session.app.automaticallyComplete = defaults.object(forKey: "tracking.automaticallyComplete") as? Bool ?? true
            session.app.airingProgressSource = AiringProgressSource(rawValue: defaults.string(forKey: "library.airingProgressSource") ?? "") ?? .broadcast
            session.filters.reloadSyncedPreferences(); session.playback.reloadSyncedPreferences()
            if !session.navigation.settingsPresented {
                session.navigation.applyLayoutPreference(); session.navigation.applyTabPreferences()
            }
        }
        let pass = await session.extensions.applyDeviceSync(expected: expected, desired: desired, payload: decoded, limit: extensionLimit) { [weak self] in self?.message = $0 }
        extensionNotice = pass.notice; moreExtensions = pass.more
    }
}

/// A few more seconds after leaving the app.
@MainActor
private final class SyncBackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Sync") { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id); id = .invalid
    }
}
