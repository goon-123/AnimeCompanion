import Foundation

public enum OfflineDownloadConnection: String, Sendable {
    case checking, wifi, cellular, offline
    public var allowsTransfer: Bool { self == .wifi }
    public var label: String {
        switch self {
        case .checking: return "Checking connection"
        case .wifi: return "Wi-Fi connected"
        case .cellular: return "Waiting for Wi-Fi · cellular downloads are off"
        case .offline: return "No connection · resumes when Wi-Fi returns"
        }
    }
}

public enum OfflineDownloadIssue: String, Codable, Sendable {
    case stalled, network, expiredSource, storage, server, invalidFile
    public var message: String {
        switch self {
        case .stalled: return "The source stopped sending data. Automatic recovery has stopped. Try Resume, Restart, or choose another source."
        case .network: return "The connection was interrupted. Resume when Wi-Fi is available."
        case .expiredSource: return "This source link has expired or access was denied. Choose a fresh source for this file."
        case .storage: return "The file could not be written. Free up storage, unlock the device, then retry."
        case .server: return "The source is unavailable. Try again later or choose another source."
        case .invalidFile: return "This source did not return a complete video file. Choose another direct video source."
        }
    }
}

public enum OfflineDownloadRecovery {
    public static let maximumRetries = 3
    public static let stallInterval: TimeInterval = 90
    public static let foregroundGrace: TimeInterval = 30
    public static func retryDelay(attempt: Int, retryAfter: TimeInterval? = nil) -> TimeInterval {
        let delay = [5.0, 15.0, 45.0][min(2, max(0, attempt - 1))]
        return min(300, max(delay, retryAfter?.isFinite == true ? retryAfter! : 0))
    }
    /// Only a foreground health check with usable Wi-Fi may restart a transfer.
    /// Background transfers remain owned by iOS; UI timers are not a background engine.
    public static func isStalled(lastActivity: Date, foregroundSince: Date, now: Date,
                                 connection: OfflineDownloadConnection, retryAt: Date? = nil) -> Bool {
        guard connection.allowsTransfer, now.timeIntervalSince(foregroundSince) >= foregroundGrace,
              retryAt.map({ now >= $0 }) ?? true else { return false }
        return now.timeIntervalSince(max(lastActivity, retryAt ?? lastActivity)) >= stallInterval
    }
    public static func isTransientHTTP(_ status: Int) -> Bool { [408, 425, 429].contains(status) || (500...599).contains(status) }
    public static func isExpiredHTTP(_ status: Int) -> Bool { [401, 403, 404, 410].contains(status) }
    public static func canRefreshRedirect(original: URL?, response: URL?) -> Bool {
        guard let original, let response,
              original.scheme?.lowercased() == "https", original.host?.lowercased() == "api.torbox.app",
              original.path == "/v1/api/torrents/requestdl", original.host?.lowercased() != response.host?.lowercased() else { return false }
        return true
    }
    public static func isTransient(_ error: NSError) -> Bool {
        guard error.domain == NSURLErrorDomain else { return false }
        return [URLError.timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
                .dnsLookupFailed, .notConnectedToInternet, .backgroundSessionWasDisconnected].map(\.rawValue).contains(error.code)
    }
    public static func isStorage(_ error: NSError) -> Bool {
        (error.domain == NSCocoaErrorDomain && [NSFileWriteOutOfSpaceError, NSFileWriteNoPermissionError].contains(error.code)) ||
        (error.domain == NSURLErrorDomain && [URLError.cannotWriteToFile, .cannotCreateFile, .cannotMoveFile, .cannotOpenFile].map(\.rawValue).contains(error.code))
    }
}
