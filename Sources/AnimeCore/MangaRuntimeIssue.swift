import Foundation

/// A small host-generated diagnostic, separate from private guest VM traces.
public struct MangaRuntimeIssue: Decodable, LocalizedError, Equatable, Sendable {
    public let kind: String
    public let api: String?
    /// The website's HTTP status, for `httpStatus`.
    public let status: Int?
    /// A short sentence the extension wrote for its readers ("Log in to read
    /// this chapter"); the runtime passes only text with no address or token.
    public let message: String?
    /// Where it failed: the extension method an exception started in
    /// ("VizManga.chapterListParse via Intrinsics.checkNotNull"), or the
    /// runtime file and line of a host crash ("coroutine_compat.rs:613").
    public let location: String?
    public init(kind: String, api: String? = nil, status: Int? = nil, message: String? = nil, location: String? = nil) {
        self.kind = kind; self.api = api; self.status = status; self.message = message; self.location = location
    }
    public var errorDescription: String? {
        switch kind {
        case "unsupportedAPI":
            let detail = safeAPI.map { " Missing support: \($0)." } ?? ""
            return "This extension needs a runtime API that this build does not support. Update AniNext to try the latest compatibility fixes." + detail
        case "runtimeGap":
            // A platform method names exactly what AniNext lacks; anything else
            // shows only the exception's short name.
            let detail: String
            switch (safeAPI ?? exceptionName, safeLocation) {
            case let (name?, place?): detail = " (\(name) at \(place))"
            case let (name?, nil): detail = " (\(name))"
            case let (nil, place?): detail = " (at \(place))"
            case (nil, nil): detail = ""
            }
            return "AniNext's source runtime could not run part of this extension\(detail). This is on AniNext's side; update AniNext to try the latest compatibility fixes."
        case "executionLimit":
            return "This extension exceeded the device’s execution limit. Try again or use another source."
        case "notOffered":
            return "This source doesn’t offer this. The extension itself says it isn’t supported, in Mihon too."
        case "websiteVerification":
            return MangaExtensionError.websiteVerification.errorDescription
        case "sourceResponse":
            return "This extension could not read the website’s response. Open the source website to check access, then use the session and try again."
        case "httpStatus":
            guard let status = safeStatus else { return "The website answered with an error." }
            return "The website answered HTTP \(status)\(Self.statusMeaning(status)). Try again later, or open the website to check it."
        case "network":
            return "The website did not answer in time or could not be reached. Try again later."
        case "sourceError":
            if let message = safeMessage { return "The source says: “\(message)”" }
            let detail: String
            switch (exceptionName, safeLocation) {
            case let (name?, place?): detail = " (\(name) in \(place))"
            case let (name?, nil): detail = " (\(name))"
            default: detail = ""
            }
            return "The extension stopped while reading the website\(detail). The website may have changed; check whether the source works in Mihon."
        default: return MangaExtensionError.runtimeFailure.errorDescription
        }
    }
    /// The extension does not offer text search: it refused the call itself
    /// (`notOffered`), or said so in words ("Search not available for this
    /// source", "No search").
    public var searchNotOffered: Bool {
        if kind == "notOffered" { return true }
        guard kind == "sourceError", let text = safeMessage?.lowercased(), text.contains("search") else { return false }
        return ["not available", "unavailable", "not supported", "unsupported", "no search", "not implemented",
                "disabled", "not offered", "isn’t available", "isn't available", "isn’t supported", "isn't supported"]
            .contains(where: text.contains)
    }
    private var safeAPI: String? {
        guard let api, api.utf8.count <= 180,
              ["java.", "kotlin.", "kotlinx.", "android.", "androidx.", "okhttp3.", "okio.", "org.jsoup."].contains(where: api.hasPrefix),
              api.range(of: "^[A-Za-z0-9_$]+(?:\\.[A-Za-z0-9_$]+)+$", options: .regularExpression) != nil else { return nil }
        return api
    }
    /// The exception's class name without its package, which may be the extension's own.
    public var exceptionName: String? {
        guard let api, api.utf8.count <= 180,
              api.range(of: "^[A-Za-z0-9_$]+(?:\\.[A-Za-z0-9_$]+)*$", options: .regularExpression) != nil,
              let last = api.split(separator: ".").last else { return nil }
        return String(last)
    }
    /// The API or exception class as a code identifier, for check reports'
    /// debug part; nil for anything else.
    public var debugAPI: String? {
        guard let api, api.utf8.count <= 200,
              api.range(of: "^[A-Za-z0-9_$.<>/;()\\[\\]-]+$", options: .regularExpression) != nil else { return nil }
        return api
    }
    /// Where it failed, when that is code identifiers only.
    public var debugLocation: String? { safeLocation }
    /// Code identifiers only: `Class.method[ via Class.method]` or `file.rs:line`.
    private var safeLocation: String? {
        guard let location, location.utf8.count <= 200 else { return nil }
        let throwSite = "^[A-Za-z0-9_$.<>]+(?: via [A-Za-z0-9_$.<>]+)?$"
        let hostLine = "^[A-Za-z0-9_.-]+\\.rs:[0-9]+$"
        guard location.range(of: throwSite, options: .regularExpression) != nil
                || location.range(of: hostLine, options: .regularExpression) != nil else { return nil }
        return location
    }
    private var safeStatus: Int? { status.flatMap { (100..<600).contains($0) ? $0 : nil } }
    private var safeMessage: String? {
        guard let text = message?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, text.count <= 160,
              !text.contains("://"), text.rangeOfCharacter(from: CharacterSet(charactersIn: "?=&@/\\{<\n\r")) == nil,
              !text.lowercased().contains("token") else { return nil }
        return text
    }
    static func statusMeaning(_ status: Int) -> String {
        switch status {
        case 401, 403: " (access refused)"
        case 404, 410: " (not found)"
        case 429: " (too many requests)"
        case 500: " (server error)"
        case 502, 504: " (the site's server did not respond)"
        case 503: " (temporarily unavailable)"
        default: ""
        }
    }
}

/// Who can fix a failed source: AniNext's runtime, the website, or the
/// extension (whose code no longer matches what the site sends).
public enum MangaFailureOrigin: String, Codable, Sendable, CaseIterable {
    case aniNext, website, source, connection, unknown

    public var title: String {
        switch self {
        case .aniNext: "AniNext side"
        case .website: "Website side"
        case .source: "Source side"
        case .connection: "Your connection"
        case .unknown: "Unclassified"
        }
    }
    /// One line on what the group means and what to do about it.
    public var explanation: String {
        switch self {
        case .aniNext: "AniNext's runtime is missing something the extension needs. These are fixed in AniNext."
        case .website: "The website refused, erred or did not answer. Nothing in AniNext can fix these; try again later."
        case .source: "The extension stopped on what the website sent, or found nothing. Usually the site changed; if the source also fails in Mihon, it is the extension's to fix."
        case .connection: "This device was offline or lost its connection. Check again on a working network."
        case .unknown: "The error did not say where it came from."
        }
    }

    public static func of(_ error: Error) -> MangaFailureOrigin {
        if MangaExtensionError.needsWebsiteVerification(error) { return .website }
        if error is MangaRepositoryLimit { return .website }
        if let issue = error as? MangaRuntimeIssue {
            switch issue.kind {
            case "unsupportedAPI", "runtimeGap", "executionLimit": return .aniNext
            case "httpStatus", "network", "websiteVerification": return .website
            case "sourceResponse", "sourceError", "notOffered": return .source
            default: return .unknown
            }
        }
        if let error = error as? MangaExtensionError {
            switch error {
            case .unsupportedAPI, .runtimeUnavailable, .oversized, .requestLimit, .timeLimit: return .aniNext
            case .websiteVerification: return .website
            case .sourceUnavailable, .privateAddress: return .source
            default: return .unknown
            }
        }
        if let error = error as? ServiceError {
            switch error {
            case .http, .rateLimited: return .website
            default: return .unknown
            }
        }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff: return .connection
            default: return .website
            }
        }
        return .unknown
    }
}
