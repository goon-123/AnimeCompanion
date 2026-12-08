import Foundation

public enum OfflineDownloadConnection: String, Sendable {
    /// `cellular`: on mobile data with cellular downloads off; `cellularAllowed`:
    /// on mobile data with them on.
    case checking, wifi, cellular, cellularAllowed, offline
    public var allowsTransfer: Bool { self == .wifi || self == .cellularAllowed }
    public var label: String {
        switch self {
        case .checking: return "Checking connection"
        case .wifi: return "Wi-Fi connected"
        case .cellular: return "Waiting for Wi-Fi · cellular downloads are off"
        case .cellularAllowed: return "On cellular · downloads use mobile data"
        case .offline: return "No connection · resumes when you are back online"
        }
    }
    /// UserDefaults key of the "Allow cellular downloads" setting.
    public static let cellularSettingKey = "offlineDownloads.allowCellular.v1"
    /// Shown on a transfer that started while cellular downloads were off: its
    /// request keeps that rule, so it waits for Wi-Fi until it is restarted.
    public static let startedWithoutCellular = "Started while cellular downloads were off · it continues on Wi-Fi, or tap Restart to use mobile data"
    public static func current(satisfied: Bool, wifi: Bool, cellularAllowed: Bool) -> OfflineDownloadConnection {
        guard satisfied else { return .offline }
        if wifi { return .wifi }
        return cellularAllowed ? .cellularAllowed : .cellular
    }
    /// The connection as one transfer sees it. A request carries the cellular
    /// rule it was created with (`nil`: created before the setting existed,
    /// Wi-Fi only), whatever the setting says now.
    public func forTransfer(allowsCellular: Bool?) -> OfflineDownloadConnection {
        switch self {
        case .cellular, .cellularAllowed: return allowsCellular == true ? .cellularAllowed : .cellular
        default: return self
        }
    }
}

public enum OfflineDownloadIssue: String, Codable, Sendable {
    case stalled, network, expiredSource, storage, fileAccess, fileSave, server, invalidFile
    public var message: String {
        switch self {
        case .stalled: return "The source stopped sending data. Automatic recovery has stopped. Try Resume, Restart, or choose another source."
        case .network: return "The connection was interrupted. Resume when you are connected again."
        case .expiredSource: return "This source link has expired or access was denied. Choose a fresh source for this file."
        case .storage: return "There is not enough free space to save this download. Free some space, then retry."
        case .fileAccess: return "iOS blocked file access. Unlock the device, then retry saving it."
        case .fileSave: return "AniNext could not save the video file. Tap Retry to try saving it again."
        case .server: return "The source is unavailable. Try again later or choose another source."
        case .invalidFile: return "This source did not return a complete video file. Choose another direct video source."
        }
    }
}

public enum OfflineDownloadRecovery {
    public static let maximumRetries = 3
    public static let stallInterval: TimeInterval = 90
    public static let firstByteStallInterval: TimeInterval = 45
    public static let foregroundGrace: TimeInterval = 30
    public static func retryDelay(attempt: Int, retryAfter: TimeInterval? = nil) -> TimeInterval {
        let delay = [2.0, 5.0, 15.0][min(2, max(0, attempt - 1))]
        return min(300, max(delay, retryAfter?.isFinite == true ? retryAfter! : 0))
    }
    /// Only a foreground health check with usable Wi-Fi may restart a transfer.
    /// Background transfers remain owned by iOS; UI timers are not a background engine.
    public static func isStalled(lastActivity: Date, foregroundSince: Date, now: Date,
                                 connection: OfflineDownloadConnection, retryAt: Date? = nil, receivedBytes: Int64 = 1) -> Bool {
        guard connection.allowsTransfer, now.timeIntervalSince(foregroundSince) >= foregroundGrace,
              retryAt.map({ now >= $0 }) ?? true else { return false }
        let interval = receivedBytes == 0 ? firstByteStallInterval : stallInterval
        return now.timeIntervalSince(max(lastActivity, retryAt ?? lastActivity)) >= interval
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
        contains(error) { ($0.domain == NSCocoaErrorDomain && $0.code == NSFileWriteOutOfSpaceError) ||
            ($0.domain == NSPOSIXErrorDomain && $0.code == 28) }
    }
    public static func isFileAccess(_ error: NSError) -> Bool {
        contains(error) { ($0.domain == NSCocoaErrorDomain && [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains($0.code)) ||
            ($0.domain == NSPOSIXErrorDomain && [1, 13].contains($0.code)) ||
            ($0.domain == NSURLErrorDomain && $0.code == URLError.noPermissionsToReadFile.rawValue) }
    }
    public static func isFileWrite(_ error: NSError) -> Bool {
        contains(error) { $0.domain == NSURLErrorDomain &&
            [URLError.cannotWriteToFile, .cannotCreateFile, .cannotMoveFile, .cannotOpenFile].map(\.rawValue).contains($0.code) }
    }
    private static func contains(_ error: NSError, matching predicate: (NSError) -> Bool) -> Bool {
        var current: NSError? = error
        // Inspect underlying POSIX causes without exposing paths or signed URLs.
        for _ in 0..<8 {
            guard let value = current else { return false }
            if predicate(value) { return true }
            current = value.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
