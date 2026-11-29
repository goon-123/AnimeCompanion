import Foundation
import UIKit
import Combine
import AnimeCore

/// One background session survives tab changes, app suspension and system relaunch.
@MainActor
final class OfflineDownloadStore: NSObject, ObservableObject {
    static let shared = OfflineDownloadStore()
    static let sessionIdentifier = "com.animecompanion.offline-downloads.v1"
    @Published private(set) var items: [OfflineDownload] = []
    @Published var notice: String?
    @Published private(set) var restoring = true
    var backgroundCompletion: (() -> Void)?
    private let directory: URL
    private var tasks: [Int: URLSessionDownloadTask] = [:]
    private var pauseTokens: [UUID: UUID] = [:]
    private var resetting = false
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.sessionSendsLaunchEvents = true; config.isDiscretionary = false
        config.httpMaximumConnectionsPerHost = 2; config.allowsCellularAccess = false
        config.httpCookieStorage = nil; config.urlCache = nil
        config.timeoutIntervalForResource = 7 * 24 * 60 * 60
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    private override init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OfflineVideos", isDirectory: true)
        super.init()
        do {
            try prepareDirectory()
            let index = directory.appendingPathComponent("index.json")
            if FileManager.default.fileExists(atPath: index.path) {
                items = try JSONDecoder().decode([OfflineDownload].self, from: Data(contentsOf: index))
            }
            for i in items.indices where items[i].state == .ready && !FileManager.default.fileExists(atPath: fileURL(items[i]).path) {
                items[i].state = .failed; items[i].message = "The saved file is missing. Download it again from its source."
            }
        } catch { notice = "Saved downloads could not be loaded. Unlock your device and reopen AniNext."; return }
        reconnect()
    }
    private func prepareDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var folder = directory; var values = URLResourceValues(); values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
    func fileURL(_ item: OfflineDownload) -> URL { directory.appendingPathComponent(item.localFilename) }
    private func resumeURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".resume") }
    @discardableResult private func persist() -> Bool {
        guard !resetting else { return false }
        do {
            try prepareDirectory()
            try JSONEncoder().encode(items).write(to: directory.appendingPathComponent("index.json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch { notice = "Downloads could not be saved. Check available storage and unlock this device."; return false }
    }
    func enqueue(url: URL, title: String, filename: String, provider: String, anime: Anime? = nil,
                 episode: Int? = nil, adult: Bool = false) {
        guard !resetting, !restoring else { notice = "Downloads are reconnecting. Try again in a moment."; return }
        do {
            // A batch file must remain untracked unless an episode was explicitly selected.
            let item = try OfflineDownload(url: url, title: anime?.displayTitle ?? title, filename: filename,
                provider: provider, animeID: anime?.id, episode: anime == nil ? nil : episode, adult: adult || anime?.isAdult == true)
            if items.contains(where: { ($0.sourceURL == url || ($0.title == item.title && $0.episode == item.episode && $0.filename == filename && $0.provider == provider)) && $0.state != .failed }) {
                notice = "This file is already in Downloads."; return
            }
            items.insert(item, at: 0)
            guard persist() else { items.removeAll { $0.id == item.id }; return }
            notice = "Added to Downloads."; pump()
        } catch { notice = error.localizedDescription }
    }
    private func reconnect() {
        session.getAllTasks { [weak self] existing in
            Task { @MainActor in
                guard let self, !self.resetting else { return }
                for task in existing {
                    guard let task = task as? URLSessionDownloadTask,
                          let id = task.taskDescription.flatMap(UUID.init(uuidString:)),
                          let index = self.items.firstIndex(where: { $0.id == id && $0.taskID == task.taskIdentifier && $0.state == .downloading }) else {
                        task.cancel(); continue
                    }
                    self.tasks[task.taskIdentifier] = task
                    self.items[index].received = task.countOfBytesReceived
                    if task.state == .suspended { task.resume() }
                }
                for i in self.items.indices where self.items[i].state == .downloading && self.tasks[self.items[i].taskID ?? -1] == nil {
                    self.items[i].taskID = nil; self.items[i].state = .paused
                    self.items[i].message = "Interrupted. Tap Resume to continue."
                }
                self.restoring = false; self.persist(); self.pump()
            }
        }
    }
    private func pump() {
        guard !resetting, !restoring else { return }
        for item in items.reversed() where item.state == .queued {
            guard tasks.count < 2 else { break }
            start(item.id)
        }
    }
    private func start(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), let url = items[i].sourceURL else { return }
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: resumeURL(id)) { task = session.downloadTask(withResumeData: data) }
        else {
            var requestURL = url
            var authorization: String?
            if var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let user = parts.user {
                authorization = "Basic " + Data((user + ":" + (parts.password ?? "")).utf8).base64EncodedString()
                parts.user = nil; parts.password = nil
                if let cleanURL = parts.url { requestURL = cleanURL }
            }
            var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData)
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
            request.allowsCellularAccess = false
            task = session.downloadTask(with: request)
        }
        task.taskDescription = id.uuidString
        items[i].state = .downloading; items[i].taskID = task.taskIdentifier; items[i].message = nil
        guard persist() else { items[i].state = .paused; items[i].taskID = nil; task.cancel(); return }
        tasks[task.taskIdentifier] = task; task.resume()
    }
    func pause(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), [.queued, .downloading].contains(items[i].state) else { return }
        let task = items[i].taskID.flatMap { tasks.removeValue(forKey: $0) }
        items[i].state = .paused; items[i].taskID = nil
        let token = UUID(); pauseTokens[id] = token
        persist()
        task?.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                guard let self, !self.resetting, self.pauseTokens[id] == token,
                      self.items.contains(where: { $0.id == id && $0.state == .paused }) else { return }
                if let data { try? data.write(to: self.resumeURL(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
            }
        })
        pump()
    }
    func resume(_ id: UUID) {
        guard !restoring, let i = items.firstIndex(where: { $0.id == id }), [.paused, .failed].contains(items[i].state), items[i].sourceURL != nil else { return }
        pauseTokens.removeValue(forKey: id); items[i].state = .queued; items[i].message = nil
        if persist() { pump() }
    }
    func remove(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items[i]
        pauseTokens.removeValue(forKey: id)
        if let taskID = item.taskID { tasks.removeValue(forKey: taskID)?.cancel() }
        items[i].taskID = nil
        do {
            for url in [fileURL(item), resumeURL(id)] where FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            items.removeAll { $0.id == id }; persist()
        } catch {
            items[i].state = .failed
            items[i].message = "This file could not be deleted. Unlock the device and try Delete again."
            notice = items[i].message; persist()
        }
        pump()
    }
    func reset() async {
        resetting = true; pauseTokens.removeAll(); items.removeAll()
        let all = await session.allTasks
        all.forEach { $0.cancel() }; tasks.removeAll()
        try? FileManager.default.removeItem(at: directory)
        resetting = false; restoring = false
    }
    private func index(for task: URLSessionTask) -> Int? {
        guard !resetting, let id = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return nil }
        return items.firstIndex { $0.id == id && $0.taskID == task.taskIdentifier && $0.state == .downloading }
    }
}

extension OfflineDownloadStore: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        // The delegate runs on the main operation queue; synchronous updates keep
        // completion, reset and background-finish events ordered.
        MainActor.assumeIsolated {
            guard let i = index(for: downloadTask) else { return }
            items[i].received = totalBytesWritten; items[i].expected = totalBytesExpectedToWrite
        }
    }
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated {
            guard let i = index(for: downloadTask) else { return }
            do {
                let size = (try FileManager.default.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value ?? 0
                let handle = try FileHandle(forReadingFrom: location); defer { try? handle.close() }
                let prefix = try handle.read(upToCount: 512) ?? Data()
                let response = downloadTask.response as? HTTPURLResponse
                try OfflineDownloadPolicy.validateResponse(status: response?.statusCode ?? 0, mime: response?.mimeType, prefix: prefix, size: size)
                if let suggested = response?.suggestedFilename {
                    items[i].fileExtension = OfflineDownloadPolicy.fileExtension(filename: suggested, url: URL(fileURLWithPath: items[i].filename))
                }
                let destination = fileURL(items[i])
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: location, to: destination)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: destination.path)
                items[i].received = size; items[i].expected = size; items[i].state = .ready; items[i].taskID = nil
                // Completed files no longer need signed links or API credentials.
                items[i].sourceURL = nil; items[i].message = nil
                try? FileManager.default.removeItem(at: resumeURL(items[i].id))
                persist()
            } catch {
                items[i].state = .failed; items[i].taskID = nil
                items[i].message = (error as? OfflineDownloadError)?.localizedDescription ?? "The file could not be saved. Check available storage and try again."
                persist()
            }
        }
    }
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated {
            tasks.removeValue(forKey: task.taskIdentifier)
            if let i = index(for: task) {
                items[i].taskID = nil; items[i].state = .failed
                let failure = error as NSError?
                if let data = failure?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
                    try? data.write(to: resumeURL(items[i].id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                } else { try? FileManager.default.removeItem(at: resumeURL(items[i].id)) }
                items[i].message = "Download stopped. Check Wi-Fi and free space, then retry. If the link expired, select a fresh source. Sources that cannot resume restart from the beginning."
                persist()
            }
            pump()
        }
    }
    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            persist(); let completion = backgroundCompletion; backgroundCompletion = nil; completion?()
        }
    }
}

final class OfflineDownloadAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == OfflineDownloadStore.sessionIdentifier else { completionHandler(); return }
        OfflineDownloadStore.shared.backgroundCompletion = completionHandler
    }
}
