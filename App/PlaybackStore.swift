import SwiftUI
import Security
import UIKit
import AnimeCore

private enum AddonKeychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.animecompanion.playback", kSecAttrAccount as String: "streaming-addon"]
    static func load() throws -> (collection: AddonCollection, legacy: Bool)? {
        var request = query; request[kSecReturnData as String] = true; request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let collection = try? JSONDecoder().decode(AddonCollection.self, from: data) else {
            throw ServiceError.message("The saved add-on could not be read. Unlock your device and reopen the app.")
        }
        return (collection, (try? JSONDecoder().decode(InstalledAddon.self, from: data)) != nil)
    }
    static func save(_ collection: AddonCollection) throws {
        let data = try JSONEncoder().encode(collection)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var request = query; request[kSecValueData as String] = data
            request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else {
                throw ServiceError.message("The add-on could not be saved securely. Your previous setup has not changed.")
            }
        } else if status != errSecSuccess { throw ServiceError.message("The add-on could not be saved securely.") }
    }
    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ServiceError.message("The saved add-on could not be removed.") }
    }
}

@MainActor
final class PlaybackStore: ObservableObject {
    private let lifetime = AppDataSession()
    let client: StremioClient
    @Published private var collection = AddonCollection()
    @Published private(set) var addonRevision = UUID()
    @Published var enabled = UserDefaults.standard.object(forKey: "playback.enabled") as? Bool ?? true {
        didSet { defaults.set(enabled, forKey: "playback.enabled") }
    }
    @Published private(set) var progress: [String: PlaybackProgress] = [:]
    @Published var autoMarkEpisodes = UserDefaults.standard.object(forKey: "playback.autoMarkEpisodes") as? Bool ?? true {
        didSet { defaults.set(autoMarkEpisodes, forKey: "playback.autoMarkEpisodes") }
    }
    @Published var completionThreshold = UserDefaults.standard.object(forKey: "playback.completionThreshold") as? Int ?? 90 {
        didSet { defaults.set(completionThreshold, forKey: "playback.completionThreshold") }
    }
    @Published var player = ExternalVideoPlayer.vidHub {
        didSet {
            defaults.set(player.rawValue, forKey: ExternalVideoPlayer.storageKey)
            if player != oldValue { UserDefaults.standard.set(false, forKey: "setup.player.confirmed.v1") }
        }
    }
    @Published private(set) var installing = false
    @Published private(set) var openingPlayer = false
    @Published var setupError: String?
    @Published var playerMessage: String?
    private var pending: PendingPlayback?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        #if DEBUG
        let multiple = ProcessInfo.processInfo.arguments.contains("--ui-multiple-addons-preview")
        let preview = multiple || ProcessInfo.processInfo.arguments.contains("--ui-playback-preview")
        let suite = multiple ? "com.animecompanion.ui-multiple-addons" : "com.animecompanion.ui-playback"
        self.defaults = preview ? UserDefaults(suiteName: suite)! : defaults
        if preview && !(multiple && ProcessInfo.processInfo.arguments.contains("--ui-keep-addon-preview")) {
            self.defaults.removePersistentDomain(forName: suite)
        }
        if preview {
            if multiple { client = StremioClient(transport: MultipleAddonPreviewTransport()) }
            else { client = StremioClient(transport: PlaybackPreviewTransport()) }
            if multiple, let data = self.defaults.data(forKey: "preview.addons"), let saved = try? JSONDecoder().decode(AddonCollection.self, from: data) {
                collection = saved
            } else if let addon = try? PlaybackPreviewTransport.addon() { collection.install(addon) }
            enabled = self.defaults.object(forKey: "playback.enabled") as? Bool ?? true
            autoMarkEpisodes = self.defaults.object(forKey: "playback.autoMarkEpisodes") as? Bool ?? true
            completionThreshold = self.defaults.object(forKey: "playback.completionThreshold") as? Int ?? 90
            player = ExternalVideoPlayer(preference: self.defaults.string(forKey: ExternalVideoPlayer.storageKey))
            if ProcessInfo.processInfo.arguments.contains("--ui-playback-stale-resume") {
                progress["1:1"] = PlaybackProgress(position: 120, duration: 1440, finished: false)
            }
            return
        }
        #else
        self.defaults = defaults
        #endif
        client = StremioClient()
        enabled = self.defaults.object(forKey: "playback.enabled") as? Bool ?? true
        autoMarkEpisodes = self.defaults.object(forKey: "playback.autoMarkEpisodes") as? Bool ?? true
        completionThreshold = self.defaults.object(forKey: "playback.completionThreshold") as? Int ?? 90
        player = ExternalVideoPlayer(preference: self.defaults.string(forKey: ExternalVideoPlayer.storageKey))
        if let data = defaults.data(forKey: "playback.positions"), let saved = try? JSONDecoder().decode([String: PlaybackProgress].self, from: data) { progress = saved }
        if let data = defaults.data(forKey: "playback.pending"), let saved = try? JSONDecoder().decode(PendingPlayback.self, from: data), Date().timeIntervalSince(saved.createdAt) < 86400 { pending = saved }
        do {
            if let saved = try AddonKeychain.load() {
                collection = saved.collection
                if saved.legacy { try AddonKeychain.save(collection) }
            }
        } catch { setupError = error.localizedDescription }
    }
    var installations: [AddonInstallation] { collection.installations }
    func reloadSyncedPreferences() {
        enabled = defaults.object(forKey: "playback.enabled") as? Bool ?? true
        autoMarkEpisodes = defaults.object(forKey: "playback.autoMarkEpisodes") as? Bool ?? true
        completionThreshold = defaults.object(forKey: "playback.completionThreshold") as? Int ?? 90
        player = ExternalVideoPlayer(preference: defaults.string(forKey: ExternalVideoPlayer.storageKey))
    }
    func applyDeviceSync(expected: [String: Data], desired: [String: Data]) throws {
        try lifetime.check()
        var payload = DeviceSyncPayload(); payload.playback = progress
        let current = try payload.encodedValues().filter { $0.key.hasPrefix("playback.") }
        let values = DeviceSyncPayload.patch(current: current, expected: expected.filter { $0.key.hasPrefix("playback.") },
                                              desired: desired.filter { $0.key.hasPrefix("playback.") })
        let updated = try DeviceSyncPayload(values: values).playback
        let data = try DeviceSyncCoding.encode(updated)
        defaults.set(data, forKey: "playback.positions"); progress = updated
    }
    var enabledAddons: [AddonInstallation] { enabled ? collection.enabled.filter { $0.addon.manifest.behaviorHints?.configurationRequired != true } : [] }
    var activeAddons: [AddonInstallation] { enabledAddons.filter { $0.addon.manifest.advertises("stream") } }
    var ready: Bool { !activeAddons.isEmpty }
    func install(_ input: String) async -> Bool {
        guard !installing else { return false }
        installing = true; setupError = nil
        defer { installing = false }
        do {
            let candidate = try await client.install(input)
            try Task.checkCancellation()
            return saveInstallation(candidate)
        } catch is CancellationError { return false }
        catch { setupError = error.localizedDescription; return false }
    }
    @discardableResult
    func saveInstallation(_ candidate: InstalledAddon) -> Bool {
        do {
            guard candidate.manifest.behaviorHints?.configurationRequired != true else { throw PlaybackError.configurationRequired }
            var updated = collection; updated.install(candidate)
            try persist(updated); enabled = true; setupError = nil
            return true
        } catch { setupError = error.localizedDescription; return false }
    }
    func remove(id: UUID) {
        guard !installing else { return }
        var updated = collection; updated.remove(id: id)
        do { try persist(updated); setupError = nil }
        catch { setupError = error.localizedDescription }
    }
    func setEnabled(_ enabled: Bool, id: UUID) {
        guard !installing else { return }
        var updated = collection; updated.setEnabled(enabled, id: id)
        do { try persist(updated); setupError = nil }
        catch { setupError = error.localizedDescription }
    }
    private func persist(_ updated: AddonCollection) throws {
        try lifetime.check()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-multiple-addons-preview") {
            // Only synthetic fixture URLs use this isolated test defaults suite.
            defaults.set(try JSONEncoder().encode(updated), forKey: "preview.addons")
            collection = updated; addonRevision = UUID(); return
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-playback-preview") {
            collection = updated; addonRevision = UUID(); return
        }
        #endif
        if updated.installations.isEmpty { try AddonKeychain.remove() }
        else { try AddonKeychain.save(updated) }
        collection = updated; addonRevision = UUID()
    }
    func saved(animeID: Int, episode: Int) -> PlaybackProgress? { progress[PlaybackEpisode(animeID: animeID, episode: episode).key] }
    func saveOfflineProgress(animeID: Int, episode: Int, position: Double, duration: Double) {
        guard position.isFinite, duration.isFinite, position >= 0, duration > 0 else { return }
        let key = PlaybackEpisode(animeID: animeID, episode: episode).key
        let finished = progress[key]?.finished == true || (autoMarkEpisodes && position / duration >= Double(completionThreshold) / 100)
        progress[key] = PlaybackProgress(position: min(position, duration), duration: duration, finished: finished)
        if let data = try? JSONEncoder().encode(progress) { defaults.set(data, forKey: "playback.positions") }
    }
    func resumeEpisode(animeID: Int) -> Int? {
        progress.filter { $0.key.hasPrefix("\(animeID):") && !$0.value.finished && $0.value.position > 0 }
            .max { $0.value.updatedAt < $1.value.updatedAt }?.key.split(separator: ":").last.flatMap { Int($0) }
    }
    func play(stream: StremioStream, anime: Anime, episode: Int, subtitle: URL?, restart: Bool) async {
        guard !openingPlayer else { return }
        openingPlayer = true; playerMessage = nil
        defer { openingPlayer = false }
        let start = restart ? 0 : saved(animeID: anime.id, episode: episode)?.position ?? 0
        let record = PendingPlayback(episode: PlaybackEpisode(animeID: anime.id, episode: episode),
                                     title: anime.format == "MOVIE" ? anime.displayTitle : "\(anime.displayTitle) · Episode \(episode)",
                                     startPosition: start, player: player)
        do {
            let url = try ExternalPlayerPlayback.launchURL(stream: stream, pending: record, position: start, subtitle: subtitle)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-playback-preview") || ProcessInfo.processInfo.arguments.contains("--ui-multiple-addons-preview") {
                // Test the production URL builder and tap path without opening a third-party app.
                // No real add-on, Keychain change, network request or saved playback is involved.
                let parameters = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                if ProcessInfo.processInfo.arguments.contains("--ui-playback-return-preview"),
                   let raw = parameters.first(where: { $0.name == "x-success" })?.value,
                   var callback = URLComponents(string: raw) {
                    pending = record
                    callback.queryItems = [URLQueryItem(name: "request-id", value: record.requestID.uuidString),
                        URLQueryItem(name: "status", value: "stopped"), URLQueryItem(name: "position", value: "125")]
                    if let returned = callback.url { handle(returned) }
                    return
                }
                playerMessage = "Preview launch · Episode \(episode)" + (parameters.contains { $0.name == "sub" || $0.name == "subtitle" } ? " · External subtitles" : "")
                if ProcessInfo.processInfo.arguments.contains("--ui-multiple-addons-preview") { playerMessage? += " · \(stream.displayName)" }
                if ProcessInfo.processInfo.arguments.contains("--ui-seanime-preview") { playerMessage? += previewDestination(url) }
                return
            }
            #endif
            pending = record
            defaults.set(try JSONEncoder().encode(record), forKey: "playback.pending")
            let opened = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                UIApplication.shared.open(url, options: [:]) { continuation.resume(returning: $0) }
            }
            if !opened {
                clearPending()
                playerMessage = "\(record.destination.label) could not be opened. Install or update \(record.destination.label) on this device, or choose another player in Settings → Sources & playback → Video player."
            }
        } catch { clearPending(); playerMessage = error.localizedDescription }
    }
    /// Return a completed episode to the application so AniList can be updated.
    /// A stopped callback with no duration is resume-only, not automatically watched.
    @discardableResult
    func handle(_ url: URL) -> PlaybackEpisode? {
        guard let pending else { return nil }
        do {
            guard let outcome = try ExternalPlayerPlayback.outcome(url: url, pending: pending) else { return nil }
            var completed: PlaybackEpisode?
            switch outcome {
            case .success(let position, let duration, let finished):
                let reached = PlaybackCompletionPolicy.reachedThreshold(
                    position: position, duration: duration, startedAt: pending.startPosition,
                    elapsed: Date().timeIntervalSince(pending.createdAt), threshold: completionThreshold)
                let watched = autoMarkEpisodes && (finished || reached)
                progress[pending.episode.key] = PlaybackProgress(position: position, duration: duration, finished: watched)
                defaults.set(try JSONEncoder().encode(progress), forKey: "playback.positions")
                playerMessage = watched ? "Episode watched. Progress saved on this device." : "Resume position saved for \(pending.title)."
                if watched { completed = pending.episode }
            case .cancelled: playerMessage = "Playback cancelled. Your saved position has not changed."
            case .failed(let code):
                playerMessage = pending.destination == .vidHub && code == 201 ? "VidHub is already playing another video. Close that playback and try again." : "\(pending.destination.label) could not play this video. Check the source connection or try another file."
            }
            clearPending()
            return completed
        } catch { playerMessage = error.localizedDescription; return nil }
    }
    func playUntracked(stream: StremioStream, title: String, subtitle: URL? = nil) async {
        guard !openingPlayer else { return }
        openingPlayer = true; playerMessage = nil
        defer { openingPlayer = false }
        let destination = player
        do {
            let url = try ExternalPlayerPlayback.untrackedLaunchURL(player: destination, stream: stream, title: title, subtitle: subtitle)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-multiple-addons-preview") {
                playerMessage = "Preview catalog launch · \(title) · \(stream.displayName)"
                if ProcessInfo.processInfo.arguments.contains("--ui-seanime-preview") { playerMessage? += previewDestination(url) }
                return
            }
            #endif
            // Invalidate an older tracked request before an untracked handoff.
            // Catalog playback cannot write into that old episode on return.
            clearPending()
            let opened = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                UIApplication.shared.open(url, options: [:]) { continuation.resume(returning: $0) }
            }
            playerMessage = opened ? "Opened in \(destination.label). Catalog playback does not change AniList or save a resume position here." : "\(destination.label) could not be opened. Install or update \(destination.label), or choose another player in Settings → Sources & playback → Video player."
        } catch { playerMessage = error.localizedDescription }
    }
    #if DEBUG
    /// Inspect the destination encoded by the selected player builder, without
    /// launching a player or exposing a signed URL in test screenshots.
    private func previewDestination(_ launch: URL) -> String {
        let raw = URLComponents(url: launch, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "url" }?.value
        guard let raw, let video = URL(string: raw) else { return " · Missing CDN destination" }
        if video.host == "api.torbox.app" {
            let id = URLComponents(url: video, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "file_id" }?.value ?? "missing"
            return " · TorBox file \(id)"
        }
        if video.host == "webdav.torbox.app" { return " · WebDAV · \(video.lastPathComponent)" }
        let address = (video.host ?? "missing host") + (video.port.map { ":\($0)" } ?? "")
        return " · CDN \(address) · \(video.lastPathComponent)"
    }
    #endif
    private func clearPending() { pending = nil; defaults.removeObject(forKey: "playback.pending") }
}
