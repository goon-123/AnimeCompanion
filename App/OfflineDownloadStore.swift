import Foundation
import UIKit
import Combine
import Network
import AnimeCore

/// The background session owns transfers. Foreground checks repair stalled or
/// orphaned tasks, without depending on the Downloads screen staying mounted.
@MainActor
final class OfflineDownloadStore: NSObject, ObservableObject {
    static let sessionIdentifier = "com.animecompanion.offline-downloads.v1"
    static let shared: OfflineDownloadStore = {
        #if DEBUG
        if DesignTourPreview.active { return DesignTourPreview.downloads() }
        #endif
        return OfflineDownloadStore(directory: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OfflineVideos", isDirectory: true), configuration: backgroundConfiguration(identifier: sessionIdentifier))
    }()
    #if DEBUG
    /// Made-up downloads for the page tour. Nothing is transferred.
    func preview(_ values: [OfflineDownload], rates: [UUID: Double]) { items = values; self.rates = rates }
    #endif
    @Published private(set) var items: [OfflineDownload] = []
    @Published private(set) var connection = OfflineDownloadConnection.checking
    /// Lets new and restarted transfers use mobile data. A running request
    /// keeps the rule it was created with (see `OfflineDownload.allowsCellular`).
    @Published var allowsCellular = UserDefaults.standard.bool(forKey: OfflineDownloadConnection.cellularSettingKey) {
        didSet {
            guard allowsCellular != oldValue else { return }
            UserDefaults.standard.set(allowsCellular, forKey: OfflineDownloadConnection.cellularSettingKey)
            if let networkPath {
                updateConnection(.current(satisfied: networkPath.satisfied, wifi: networkPath.wifi, cellularAllowed: allowsCellular))
            }
        }
    }
    private var networkPath: (satisfied: Bool, wifi: Bool)?
    @Published var notice: String?
    @Published private(set) var restoring = true
    @Published private(set) var rates: [UUID: Double] = [:]
    var backgroundCompletion: (() -> Void)?
    private let directory: URL
    private let configuration: URLSessionConfiguration
    private let launchTask: (URLSessionDownloadTask) -> Void
    private let observeSystem: Bool
    private let fileInstaller: OfflineDownloadFileInstaller
    private var tasks: [Int: URLSessionDownloadTask] = [:]
    private var cancellationTokens: [UUID: UUID] = [:]
    private var samples: [UUID: (date: Date, bytes: Int64)] = [:]
    private var missingTasks: [Int: Date] = [:]
    private var orphanCheck: Task<Void, Never>?
    private var monitor: NWPathMonitor?
    private var healthTask: Task<Void, Never>?
    private var retryWake: Task<Void, Never>?
    private var foregroundSince: Date?
    private var resetting = false
    private var loadFailed = false
    private var snapshotGeneration = UUID()
    private lazy var session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    private lazy var compatibilitySession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = true; config.waitsForConnectivity = true
        config.httpCookieStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = 60; config.timeoutIntervalForResource = 24 * 60 * 60
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    private var backgroundLease: UIBackgroundTaskIdentifier = .invalid
    private func taskKey(_ task: URLSessionTask, in transport: URLSession) -> Int {
        // Task IDs are only unique within one URLSession. Separate namespaces
        // prevent a compatibility attempt from modifying another background task.
        transport === session ? task.taskIdentifier : -task.taskIdentifier
    }

    static func backgroundConfiguration(identifier: String) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.background(withIdentifier: identifier)
        config.sessionSendsLaunchEvents = true; config.isDiscretionary = false
        // Each request carries the cellular setting (start(_:)); the session
        // allows it so that a request can.
        config.httpMaximumConnectionsPerHost = 2; config.allowsCellularAccess = true
        config.httpCookieStorage = nil; config.urlCache = nil
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 24 * 60 * 60
        return config
    }
    /// Injectable task launching keeps recovery tests deterministic and network-free.
    init(directory: URL, configuration: URLSessionConfiguration, observeSystem: Bool = true,
         fileInstaller: OfflineDownloadFileInstaller = OfflineDownloadFileInstaller(),
         launchTask: @escaping (URLSessionDownloadTask) -> Void = { $0.resume() }) {
        self.directory = directory; self.configuration = configuration
        self.observeSystem = observeSystem; self.launchTask = launchTask; self.fileInstaller = fileInstaller
        super.init()
        loadIndex()
        if observeSystem {
            let monitor = NWPathMonitor(); self.monitor = monitor
            monitor.pathUpdateHandler = { [weak self] path in
                let satisfied = path.status == .satisfied
                let wifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
                Task { @MainActor in
                    guard let self else { return }
                    self.networkPath = (satisfied: satisfied, wifi: wifi)
                    self.updateConnection(.current(satisfied: satisfied, wifi: wifi, cellularAllowed: self.allowsCellular))
                }
            }
            monitor.start(queue: DispatchQueue(label: "com.animecompanion.download-network"))
            reconnect()
        } else { restoring = false; connection = .wifi }
    }
    private func loadIndex() {
        do {
            try prepareDirectory()
            let index = directory.appendingPathComponent("index.json")
            if FileManager.default.fileExists(atPath: index.path) {
                items = try JSONDecoder().decode([OfflineDownload].self, from: Data(contentsOf: index))
            }
            loadFailed = false
            for i in items.indices {
                if items[i].issue == .storage && items[i].message == "The file could not be written. Free up storage, unlock the device, then retry." {
                    // Build 154 used one message for disk-full and permissions.
                    // Its saved records do not prove the device was out of space.
                    items[i].issue = .fileSave
                    items[i].message = "This earlier attempt could not save the video file. Tap Retry to download it again."
                }
                if items[i].state == .ready && !FileManager.default.fileExists(atPath: fileURL(items[i]).path) {
                    items[i].state = .failed; items[i].message = "The saved file is missing. Choose its source to download again."
                } else if items[i].state != .ready { recoverCompletedFile(at: i) }
            }
        } catch {
            loadFailed = true
            notice = "Saved downloads could not be loaded. Unlock the device, then tap Reconnect. Existing files have been kept."
        }
    }
    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var folder = directory; var values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
    func fileURL(_ item: OfflineDownload) -> URL { directory.appendingPathComponent(item.localFilename) }
    private func resumeURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".resume") }
    private func pendingURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".pending") }
    func hasRetainedFile(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: pendingURL(id).path) }
    private func discardRetainedFile(_ id: UUID) { try? FileManager.default.removeItem(at: pendingURL(id)) }
    @discardableResult private func persist() -> Bool {
        guard !resetting, !loadFailed else { return false }
        do {
            try prepareDirectory()
            try JSONEncoder().encode(items).write(to: directory.appendingPathComponent("index.json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { notice = "Downloads could not be saved. Check available storage and unlock the device."; return false }
    }
    func enqueue(url: URL, title: String, filename: String, provider: String, anime: Anime? = nil,
                 episode: Int? = nil, adult: Bool = false) {
        guard !resetting, !restoring, !loadFailed else { notice = "Downloads are reconnecting. Try again in a moment."; return }
        do {
            let item = try OfflineDownload(url: url, title: anime?.displayTitle ?? title, filename: filename,
                provider: provider, animeID: anime?.id, episode: anime == nil ? nil : episode, adult: adult || anime?.isAdult == true)
            if let i = items.firstIndex(where: { $0.sourceURL == url ||
                ($0.title == item.title && $0.episode == item.episode && $0.filename == filename && $0.provider == provider) }) {
                if [.failed, .paused].contains(items[i].state) {
                    items[i].sourceURL = url; discardResume(items[i].id); discardRetainedFile(items[i].id)
                    items[i].received = 0; items[i].expected = 0
                    rates.removeValue(forKey: items[i].id); samples.removeValue(forKey: items[i].id)
                    resetAttempt(at: i)
                    notice = "Updated the source for this download."; if persist() { pump() }; return
                }
                notice = "This file is already in Downloads."; return
            }
            items.insert(item, at: 0)
            guard persist() else { items.removeAll { $0.id == item.id }; return }
            notice = "Added to Downloads."; pump()
        } catch { notice = error.localizedDescription }
    }
    func setActive(_ active: Bool, now: Date = Date()) {
        healthTask?.cancel(); healthTask = nil
        guard active else {
            foregroundSince = nil; persist()
            if observeSystem && UIApplication.shared.applicationState == .background { protectCompatibilityTransfers() }
            return
        }
        endBackgroundLease()
        foregroundSince = now; rates.removeAll(); samples.removeAll()
        guard observeSystem else { return }
        reconnect()
        healthTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard let self else { return }; self.checkHealth()
            }
        }
    }
    func reconnect() {
        guard !resetting else { return }
        if loadFailed { loadIndex(); guard !loadFailed else { restoring = false; return } }
        restoring = true
        let generation = UUID(); snapshotGeneration = generation
        session.getAllTasks { [weak self] existing in
            Task { @MainActor in
                guard let self, !self.resetting, self.snapshotGeneration == generation else { return }
                self.reconcile(existing)
            }
        }
    }
    func reconcile(_ existing: [URLSessionTask], now: Date = Date()) {
        guard !loadFailed, !resetting else { return }
        // Rebuild from a single system snapshot; discard stale in-memory handles.
        var connected = tasks.filter { $0.key < 0 && index(taskID: $0.key) != nil }
        for candidate in existing {
            guard let task = candidate as? URLSessionDownloadTask,
                  let id = task.taskDescription.flatMap(UUID.init(uuidString:)),
                  let i = items.firstIndex(where: { $0.id == id && $0.taskID == task.taskIdentifier && $0.state.hasTransfer }) else { candidate.cancel(); continue }
            connected[task.taskIdentifier] = task
            missingTasks.removeValue(forKey: task.taskIdentifier)
            if task.countOfBytesReceived > items[i].received {
                items[i].received = task.countOfBytesReceived; items[i].lastActivityAt = now
            }
            if task.countOfBytesExpectedToReceive > 0 { items[i].expected = max(items[i].expected, task.countOfBytesExpectedToReceive) }
            if task.state == .suspended { launchTask(task) }
        }
        tasks = connected
        for i in items.indices where items[i].state.hasTransfer && tasks[items[i].taskID ?? -1] == nil {
            guard let taskID = items[i].taskID else { continue }
            let firstMissing = missingTasks[taskID] ?? now
            if now.timeIntervalSince(firstMissing) >= 5 {
                missingTasks.removeValue(forKey: taskID)
                items[i].taskID = nil; items[i].state = .paused; items[i].retryAt = nil
                items[i].message = "Interrupted by iOS or an app restart. Tap Resume to continue, or Restart for a fresh transfer."
            } else {
                // Completed tasks can disappear from getAllTasks before queued
                // delegate callbacks arrive. Keep their identity valid briefly.
                missingTasks[taskID] = firstMissing
                items[i].message = "Checking the saved transfer with iOS…"
            }
        }
        missingTasks = missingTasks.filter { entry in items.contains { $0.taskID == entry.key && $0.state.hasTransfer } }
        restoring = false; persist(); pump()
        if !missingTasks.isEmpty && observeSystem {
            orphanCheck?.cancel()
            orphanCheck = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                self?.reconnect()
            }
        }
    }
    func updateConnection(_ value: OfflineDownloadConnection, now: Date = Date()) {
        let previous = connection; connection = value
        for i in items.indices where items[i].state.hasTransfer {
            // Each request keeps the cellular rule it was created with.
            let link = value.forTransfer(allowsCellular: items[i].allowsCellular)
            let before = previous.forTransfer(allowsCellular: items[i].allowsCellular)
            if link.allowsTransfer && !before.allowsTransfer {
                items[i].state = items[i].retryAt.map { $0 > now } == true ? .retrying : .preparing
                items[i].lastActivityAt = now
                items[i].message = link == .wifi ? "Reconnecting after Wi-Fi returned…" : "Reconnecting over mobile data…"
            } else if link != .checking && !link.allowsTransfer {
                items[i].state = .waiting; items[i].message = waitingMessage(link); rates.removeValue(forKey: items[i].id)
            }
        }
        persist(); pump()
    }
    /// Why a transfer waits: the connection, or a request from before cellular
    /// downloads were turned on.
    private func waitingMessage(_ link: OfflineDownloadConnection) -> String {
        link == .cellular && allowsCellular ? OfflineDownloadConnection.startedWithoutCellular : link.label
    }
    private func pump() {
        guard !resetting, !restoring, !loadFailed else { return }
        retryWake?.cancel(); retryWake = nil
        var nextRetry: Date?
        for item in items.reversed() where (item.state == .queued || item.state == .retrying) && item.taskID == nil {
            guard tasks.count < 2 else { break }
            if item.compatibilityMode == true {
                // An in-process session cannot run indefinitely while suspended,
                // and earliestBeginDate only schedules background session tasks.
                if observeSystem && UIApplication.shared.applicationState == .background { continue }
                if let date = item.retryAt, date > Date() {
                    nextRetry = min(nextRetry ?? date, date); continue
                }
            }
            start(item.id)
        }
        if let nextRetry {
            retryWake = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(max(0, nextRetry.timeIntervalSinceNow))) } catch { return }
                self?.pump()
            }
        }
    }
    private func start(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), let url = items[i].sourceURL else { return }
        if let free = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < max(40 * 1024 * 1024, items[i].expected - items[i].received) {
            fail(at: i, issue: .storage); return
        }
        let compatibility = items[i].compatibilityMode == true
        let transport = compatibility ? compatibilitySession : session
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: resumeURL(id)) { task = transport.downloadTask(withResumeData: data) }
        else {
            // A fresh request has no partial bytes, even when a previous attempt
            // reached 100% and failed while importing its temporary file.
            items[i].received = 0
            var requestURL = url; var authorization: String?
            if var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let user = parts.user {
                authorization = "Basic " + Data((user + ":" + (parts.password ?? "")).utf8).base64EncodedString()
                parts.user = nil; parts.password = nil; if let cleanURL = parts.url { requestURL = cleanURL }
            }
            var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
            request.allowsCellularAccess = allowsCellular; items[i].allowsCellular = allowsCellular
            task = transport.downloadTask(with: request)
        }
        task.taskDescription = id.uuidString
        task.priority = URLSessionTask.highPriority
        task.earliestBeginDate = compatibility ? nil : items[i].retryAt.flatMap { $0 > Date() ? $0 : nil }
        task.countOfBytesClientExpectsToSend = 512
        if items[i].expected > 0 { task.countOfBytesClientExpectsToReceive = items[i].expected }
        items[i].state = items[i].retryAt.map { $0 > Date() } == true ? .retrying : .preparing
        let link = connection.forTransfer(allowsCellular: items[i].allowsCellular)
        if link != .checking && !link.allowsTransfer { items[i].state = .waiting; items[i].message = waitingMessage(link) }
        else if items[i].state == .preparing { items[i].message = "Waiting for the source to send video data…" }
        let key = compatibility ? -task.taskIdentifier : task.taskIdentifier
        items[i].taskID = key; items[i].lastActivityAt = Date()
        guard persist() else { items[i].state = .paused; items[i].taskID = nil; task.cancel(); return }
        tasks[key] = task; launchTask(task)
    }
    func pause(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].state.canPause else { return }
        items[i].state = .paused; items[i].retryAt = nil; items[i].message = nil
        cancelTransfer(at: i, preserveResume: true); persist(); pump()
    }
    func resume(_ id: UUID) {
        guard !restoring, let i = items.firstIndex(where: { $0.id == id }), [.paused, .failed].contains(items[i].state) else { return }
        if hasRetainedFile(id) { recoverCompletedFile(at: i); persist(); return }
        guard items[i].sourceURL != nil else { return }
        if items[i].issue == .fileSave && items[i].failure == nil && items[i].compatibilityMode != true {
            // Older builds did not record the failing operation. Their completed
            // but unretained attempts should not repeat the same transport first.
            enableCompatibility(at: i); if persist() { pump() }; return
        }
        // Invalidate a pending pause callback before starting another generation.
        cancellationTokens.removeValue(forKey: id); resetAttempt(at: i)
        if persist() { pump() }
    }
    func useCompatibilityDownload(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].state != .ready, items[i].sourceURL != nil else { return }
        cancelTransfer(at: i, preserveResume: false)
        enableCompatibility(at: i)
        persist(); pump()
    }
    private func enableCompatibility(at i: Int) {
        discardResume(items[i].id); discardRetainedFile(items[i].id)
        items[i].compatibilityMode = true; items[i].received = 0
        items[i].retryAt = nil; items[i].retryCount = 0; items[i].taskID = nil; items[i].state = .queued
        items[i].message = "Retrying the download inside AniNext. Keep the app open until it finishes."
    }
    private func protectCompatibilityTransfers() {
        guard backgroundLease == .invalid, tasks.keys.contains(where: { $0 < 0 }) else { return }
        backgroundLease = UIApplication.shared.beginBackgroundTask(withName: "Finish compatibility downloads") { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let ids = self.items.filter { $0.compatibilityMode == true && $0.state.hasTransfer }.map(\.id)
                for id in ids {
                    self.pause(id)
                    if let i = self.items.firstIndex(where: { $0.id == id }) {
                        self.items[i].message = "Paused to preserve this transfer. Open AniNext and tap Resume to finish."
                    }
                }
                self.persist(); self.endBackgroundLease()
            }
        }
    }
    private func endBackgroundLease() {
        guard backgroundLease != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundLease); backgroundLease = .invalid
    }
    func restart(_ id: UUID) {
        guard !restoring, let i = items.firstIndex(where: { $0.id == id }), items[i].state != .ready, items[i].sourceURL != nil else { return }
        cancelTransfer(at: i, preserveResume: false); discardResume(id); discardRetainedFile(id)
        items[i].received = 0; items[i].expected = 0; resetAttempt(at: i)
        if persist() { pump() }
    }
    private func resetAttempt(at i: Int) {
        items[i].state = .queued; items[i].retryAt = nil; items[i].retryCount = 0; items[i].issue = nil; items[i].message = nil; items[i].failure = nil
    }
    private func cancelTransfer(at i: Int, preserveResume: Bool) {
        let id = items[i].id, token = UUID(); cancellationTokens[id] = token
        let task = items[i].taskID.flatMap { tasks.removeValue(forKey: $0) }; items[i].taskID = nil
        rates.removeValue(forKey: id); samples.removeValue(forKey: id)
        guard preserveResume else { task?.cancel(); return }
        task?.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                guard let self, !self.resetting, self.cancellationTokens[id] == token,
                      self.items.contains(where: { $0.id == id && $0.state == .paused }) else { return }
                self.saveResume(data, id: id)
            }
        })
    }
    private func saveResume(_ data: Data?, id: UUID) {
        if let data { try? data.write(to: resumeURL(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        else { discardResume(id) }
    }
    private func discardResume(_ id: UUID) { try? FileManager.default.removeItem(at: resumeURL(id)) }
    private func fail(at i: Int, issue: OfflineDownloadIssue, message: String? = nil) {
        items[i].state = .failed; items[i].taskID = nil; items[i].retryAt = nil
        items[i].issue = issue; items[i].message = message ?? issue.message
        rates.removeValue(forKey: items[i].id); samples.removeValue(forKey: items[i].id); persist()
    }
    private func retry(at i: Int, issue: OfflineDownloadIssue, discardPartial: Bool = false, retryAfter: TimeInterval? = nil, now: Date = Date()) {
        guard (items[i].retryCount ?? 0) < OfflineDownloadRecovery.maximumRetries else { fail(at: i, issue: issue); return }
        let attempt = (items[i].retryCount ?? 0) + 1
        items[i].retryCount = attempt; items[i].retryAt = now.addingTimeInterval(OfflineDownloadRecovery.retryDelay(attempt: attempt, retryAfter: retryAfter))
        items[i].state = .retrying; items[i].taskID = nil; items[i].issue = issue
        items[i].message = "Automatic recovery \(attempt) of \(OfflineDownloadRecovery.maximumRetries). Waiting briefly before reconnecting…"
        if discardPartial { discardResume(items[i].id); items[i].received = 0; items[i].expected = 0 }
        persist()
    }
    func checkHealth(now: Date = Date()) {
        guard let foregroundSince, !resetting, !restoring else { return }
        for id in Array(tasks.keys) {
            guard let task = tasks[id], let i = index(taskID: id) else { continue }
            if task.countOfBytesReceived > items[i].received {
                recordProgress(taskID: id, received: task.countOfBytesReceived, expected: task.countOfBytesExpectedToReceive, now: now)
            }
            if items[i].state == .downloading, now.timeIntervalSince(items[i].lastActivityAt ?? now) > 15 {
                rates.removeValue(forKey: items[i].id)
                items[i].message = "Waiting for more data from the source. Automatic recovery will try reconnecting if it stays stalled."
            }
            if OfflineDownloadRecovery.isStalled(lastActivity: items[i].lastActivityAt ?? items[i].createdAt,
                foregroundSince: foregroundSince, now: now, connection: connection.forTransfer(allowsCellular: items[i].allowsCellular),
                retryAt: items[i].retryAt, receivedBytes: items[i].received) {
                // A fresh request avoids repeatedly resuming a poisoned or expired CDN link.
                cancelTransfer(at: i, preserveResume: false)
                retry(at: i, issue: .stalled, discardPartial: true, now: now)
            }
        }
        pump()
    }
    func recordProgress(taskID: Int, received: Int64, expected: Int64, now: Date = Date()) {
        guard let i = index(taskID: taskID) else { return }
        let id = items[i].id
        if received > items[i].received { items[i].lastActivityAt = now }
        items[i].received = max(0, received); if expected > 0 { items[i].expected = expected }
        items[i].state = received > 0 ? .downloading : .preparing
        items[i].retryAt = nil; items[i].message = received > 0 ? nil : "Waiting for the source to send video data…"
        if let previous = samples[id], now.timeIntervalSince(previous.date) >= 1 {
            rates[id] = max(0, Double(received - previous.bytes) / now.timeIntervalSince(previous.date))
            samples[id] = (now, received)
        } else if samples[id] == nil { samples[id] = (now, received) }
        // Persist progress at most every five seconds, not on every data callback.
        if now.timeIntervalSince(lastPersistedProgress) >= 5 { lastPersistedProgress = now; persist() }
    }
    private var lastPersistedProgress = Date.distantPast
    func finish(taskID: Int, response: HTTPURLResponse?, error: NSError?) {
        tasks.removeValue(forKey: taskID)
        if !tasks.keys.contains(where: { $0 < 0 }) { endBackgroundLease() }
        guard let i = index(taskID: taskID) else { pump(); return }
        let status = response?.statusCode ?? 0
        if let error { items[i].failure = OfflineDownloadFailure(stage: .systemHandoff, error: error) }
        items[i].taskID = nil; rates.removeValue(forKey: items[i].id)
        if let error, error.domain == NSURLErrorDomain, error.code == URLError.cancelled.rawValue {
            saveResume(error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, id: items[i].id)
            items[i].state = .paused; items[i].retryAt = nil
            items[i].message = "iOS interrupted this transfer. Tap Resume to continue or Restart for a fresh transfer."
            persist()
        } else if let error, OfflineDownloadRecovery.isStorage(error) { fail(at: i, issue: .storage) }
        else if let error, OfflineDownloadRecovery.isFileWrite(error) {
            if items[i].compatibilityMode != true { enableCompatibility(at: i); persist() }
            else { fail(at: i, issue: .fileSave) }
        }
        else if let error, OfflineDownloadRecovery.isFileAccess(error) { fail(at: i, issue: .fileAccess) }
        else if status == 416 || (OfflineDownloadRecovery.isExpiredHTTP(status) &&
            OfflineDownloadRecovery.canRefreshRedirect(original: items[i].sourceURL, response: response?.url)) {
            retry(at: i, issue: .expiredSource, discardPartial: true)
        } else if OfflineDownloadRecovery.isExpiredHTTP(status) { discardResume(items[i].id); fail(at: i, issue: .expiredSource) }
        else if OfflineDownloadRecovery.isTransientHTTP(status) {
            saveResume(error?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, id: items[i].id)
            retry(at: i, issue: .server, retryAfter: response?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
        } else if let error, OfflineDownloadRecovery.isTransient(error) {
            saveResume(error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, id: items[i].id)
            retry(at: i, issue: .network)
        } else { discardResume(items[i].id); fail(at: i, issue: status > 0 ? .invalidFile : .server) }
        pump()
    }
    func acceptFile(taskID: Int, response: HTTPURLResponse?, location: URL) {
        guard let i = index(taskID: taskID) else { return }
        // HTTP errors are handled by finish(), including retry/backoff, rather than
        // consuming an error page as a successful video download.
        guard let response, (200...299).contains(response.statusCode) else { return }
        var stage = OfflineDownloadFailure.Stage.validation
        do {
            let size = try validateFile(location, response: response, expected: items[i].expected)
            if let suggested = response.suggestedFilename {
                items[i].fileExtension = OfflineDownloadPolicy.fileExtension(filename: suggested, url: URL(fileURLWithPath: items[i].filename))
            }
            // Retain the finished bytes first. URLSession deletes its temporary
            // file when this delegate returns, including after a metadata error.
            stage = .directory; try prepareDirectory()
            stage = .capture; try fileInstaller.capture(location, pending: pendingURL(items[i].id))
            items[i].received = size; items[i].expected = size
            stage = .install; try fileInstaller.install(pending: pendingURL(items[i].id), destination: fileURL(items[i]))
            markReady(at: i, size: size); persist()
        } catch {
            items[i].failure = OfflineDownloadFailure(stage: stage, error: error as NSError)
            if let error = error as? OfflineDownloadError, case .incompleteFile = error {
                retry(at: i, issue: .network, discardPartial: true)
            } else if !(error is OfflineDownloadError), !hasRetainedFile(items[i].id),
                      !OfflineDownloadRecovery.isStorage(error as NSError), items[i].compatibilityMode != true {
                enableCompatibility(at: i); persist()
            } else { failFileSave(at: i, error: error) }
        }
    }
    private func validateFile(_ url: URL, response: HTTPURLResponse? = nil, expected: Int64 = 0) throws -> Int64 {
        let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        let prefix = try handle.read(upToCount: 512) ?? Data()
        let rangeSize = response?.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int64($0) }
        let contentSize = response?.value(forHTTPHeaderField: "Content-Encoding") == nil && response?.statusCode == 200 ? response?.expectedContentLength : nil
        let knownSize = rangeSize ?? (expected > 0 ? expected : contentSize ?? 0)
        try OfflineDownloadPolicy.validateResponse(status: response?.statusCode ?? 200, mime: response?.mimeType,
            prefix: prefix, size: size, expectedSize: knownSize > 0 ? knownSize : nil)
        return size
    }
    private func markReady(at i: Int, size: Int64) {
        items[i].received = size; items[i].expected = size; items[i].state = .ready; items[i].taskID = nil
        items[i].sourceURL = nil; items[i].message = nil; items[i].issue = nil; items[i].retryAt = nil; items[i].failure = nil
        rates.removeValue(forKey: items[i].id); discardResume(items[i].id)
    }
    private func failFileSave(at i: Int, error: Error) {
        let failure = error as NSError
        let issue: OfflineDownloadIssue = OfflineDownloadRecovery.isStorage(failure) ? .storage :
            OfflineDownloadRecovery.isFileAccess(failure) ? .fileAccess : error is OfflineDownloadError ? .invalidFile : .fileSave
        fail(at: i, issue: issue, message: (error as? OfflineDownloadError)?.localizedDescription)
    }
    private func recoverCompletedFile(at i: Int) {
        let id = items[i].id, pending = pendingURL(id)
        if FileManager.default.fileExists(atPath: pending.path) {
            do {
                let size = try validateFile(pending, expected: items[i].expected)
                try fileInstaller.install(pending: pending, destination: fileURL(items[i]))
                markReady(at: i, size: size)
            } catch {
                items[i].failure = OfflineDownloadFailure(stage: .install, error: error as NSError)
                failFileSave(at: i, error: error)
            }
            return
        }
        let prefix = id.uuidString + "."
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil),
              let file = files.first(where: { $0.lastPathComponent.hasPrefix(prefix) &&
                !["resume", "pending", "incoming", "owned"].contains($0.pathExtension) }),
              let size = try? validateFile(file, expected: items[i].expected) else { return }
        items[i].fileExtension = file.pathExtension; markReady(at: i, size: size)
    }
    func remove(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        cancelTransfer(at: i, preserveResume: false); cancellationTokens.removeValue(forKey: id)
        do {
            for url in [fileURL(items[i]), resumeURL(id), pendingURL(id), pendingURL(id).appendingPathExtension("owned"), pendingURL(id).appendingPathExtension("incoming")] where FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            items.removeAll { $0.id == id }; persist()
        } catch { fail(at: i, issue: .storage, message: "This file could not be deleted. Unlock the device and try Delete again.") }
        pump()
    }
    func reset() async {
        resetting = true; snapshotGeneration = UUID(); cancellationTokens.removeAll(); items.removeAll()
        healthTask?.cancel(); healthTask = nil; orphanCheck?.cancel(); orphanCheck = nil
        retryWake?.cancel(); retryWake = nil
        missingTasks.removeAll(); rates.removeAll(); samples.removeAll()
        let all = await session.allTasks; all.forEach { $0.cancel() }
        let foreground = await compatibilitySession.allTasks; foreground.forEach { $0.cancel() }
        tasks.removeAll(); endBackgroundLease()
        try? FileManager.default.removeItem(at: directory)
        loadFailed = false; resetting = false; restoring = false
    }
    private func index(taskID: Int) -> Int? {
        guard !resetting, !loadFailed else { return nil }
        return items.firstIndex { $0.taskID == taskID && $0.state.hasTransfer }
    }
}

extension OfflineDownloadStore: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        MainActor.assumeIsolated { recordProgress(taskID: taskKey(downloadTask, in: session), received: totalBytesWritten, expected: totalBytesExpectedToWrite) }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didResumeAtOffset fileOffset: Int64, expectedTotalBytes: Int64) {
        MainActor.assumeIsolated { recordProgress(taskID: taskKey(downloadTask, in: session), received: fileOffset, expected: expectedTotalBytes) }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated { acceptFile(taskID: taskKey(downloadTask, in: session), response: downloadTask.response as? HTTPURLResponse, location: location) }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated { finish(taskID: taskKey(task, in: session), response: task.response as? HTTPURLResponse, error: error as NSError?) }
    }
    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated { persist(); let completion = backgroundCompletion; backgroundCompletion = nil; completion?() }
    }
}

final class OfflineDownloadAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Before launch ends, so the reminder that opened the app is heard.
        MainActor.assumeIsolated { EpisodeReminders.shared.start() }
        return true
    }
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == OfflineDownloadStore.sessionIdentifier else { completionHandler(); return }
        OfflineDownloadStore.shared.backgroundCompletion = completionHandler
    }
}
