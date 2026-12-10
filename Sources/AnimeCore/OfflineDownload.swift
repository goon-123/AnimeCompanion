import Foundation

public enum OfflineDownloadState: String, Codable, Sendable {
    case queued, preparing, downloading, waiting, retrying, paused, failed, ready
    public var hasTransfer: Bool { [.preparing, .downloading, .waiting, .retrying].contains(self) }
    public var canPause: Bool { self == .queued || hasTransfer }
    public var label: String {
        switch self {
        case .queued: return "Queued"
        case .preparing: return "Connecting to source"
        case .waiting: return "Waiting for connection"
        case .retrying: return "Retrying connection"
        case .downloading: return "Downloading"
        case .paused: return "Paused"
        case .failed: return "Needs attention"
        case .ready: return "Available offline"
        }
    }
}

/// Device-local metadata. Signed source URLs belong only in protected local storage.
public struct OfflineDownload: Codable, Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let animeID: Int?
    public let episode: Int?
    public let adult: Bool
    public let provider: String
    public let filename: String
    public let createdAt: Date
    public var sourceURL: URL?
    public var state: OfflineDownloadState = .queued
    public var received: Int64 = 0
    public var expected: Int64 = 0
    public var taskID: Int?
    public var message: String?
    public var fileExtension: String
    // Optional additions preserve existing build 153 indexes.
    public var lastActivityAt: Date?
    public var retryCount: Int?
    public var retryAt: Date?
    public var issue: OfflineDownloadIssue?
    public var failure: OfflineDownloadFailure?
    public var compatibilityMode: Bool?
    /// Whether the current request may use cellular data, recorded when it was
    /// created; `nil` for requests from before 0.62.28, which were Wi-Fi only.
    public var allowsCellular: Bool?
    public init(url: URL, title: String, filename: String, provider: String, animeID: Int? = nil,
                episode: Int? = nil, adult: Bool = false, id: UUID = UUID()) throws {
        try OfflineDownloadPolicy.validate(url: url, filename: filename)
        self.id = id; sourceURL = url; self.title = title; self.filename = filename
        self.provider = provider; self.animeID = animeID; self.episode = episode; self.adult = adult
        createdAt = Date(); fileExtension = OfflineDownloadPolicy.fileExtension(filename: filename, url: url)
    }
    public var fraction: Double? { expected > 0 ? min(1, max(0, Double(received) / Double(expected))) : nil }
    public var localFilename: String { id.uuidString + "." + fileExtension }
    public var playsInApp: Bool { ["mp4", "m4v", "mov"].contains(fileExtension) }
}

public enum OfflineDownloadPolicy {
    public static func validate(url: URL, filename: String) throws {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.isEmpty == false else {
            throw OfflineDownloadError.unsupported
        }
        let extensions = [url.pathExtension.lowercased(), (filename as NSString).pathExtension.lowercased()]
        guard !extensions.contains(where: { ["m3u8", "m3u", "mpd"].contains($0) }) else {
            throw OfflineDownloadError.playlist
        }
    }
    public static func fileExtension(filename: String, url: URL) -> String {
        let supported = ["mp4", "m4v", "mov", "mkv", "webm", "avi", "ts", "mpeg", "mpg", "ogv"]
        return [(filename as NSString).pathExtension.lowercased(), url.pathExtension.lowercased()]
            .first(where: supported.contains) ?? "mp4"
    }
    /// Catch error pages and manifests served with HTTP 200 before marking a file ready.
    public static func validateResponse(status: Int, mime: String?, prefix: Data, size: Int64, expectedSize: Int64? = nil) throws {
        guard (200...299).contains(status) else { throw OfflineDownloadError.http(status) }
        let type = (mime ?? "").lowercased()
        let text = String(decoding: prefix.prefix(512), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if type.contains("mpegurl") || type.contains("dash+xml") || text.hasPrefix("#extm3u") || text.contains("<mpd") {
            throw OfflineDownloadError.playlist
        }
        guard size >= 16, !type.hasPrefix("text/"), !type.contains("json"), !type.contains("xml"),
              !text.hasPrefix("<!doctype"), !text.hasPrefix("<html"), !text.hasPrefix("<?xml"),
              !text.hasPrefix("{"), !text.hasPrefix("[") else { throw OfflineDownloadError.invalidFile }
        if let expectedSize, expectedSize > 0, size != expectedSize { throw OfflineDownloadError.incompleteFile }
    }
}

public enum OfflineDownloadError: LocalizedError {
    case unsupported, playlist, invalidFile, incompleteFile, http(Int)
    public var errorDescription: String? {
        switch self {
        case .unsupported: return "Choose a direct HTTP video source. Webpages and torrent links cannot be saved for offline playback."
        case .playlist: return "This source is a streaming playlist. Choose a direct MP4 or MKV file to download."
        case .incompleteFile: return "The file is incomplete. Retry the download before playing it offline."
        case .invalidFile: return "The source returned an empty file or an error page. Refresh its sources and try another link."
        case .http(let code): return "The source returned HTTP \(code). Its link may have expired. Refresh the source and download again."
        }
    }
}
