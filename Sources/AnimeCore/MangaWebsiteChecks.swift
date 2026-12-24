import Foundation

/// What a website's page shows, glanced at while its security check runs.
public enum MangaWebsiteCheckState: String, Equatable, Sendable {
    case loading, challenge, blocked, clear
}

/// Decides, glance by glance, how a website's own security check went in a
/// browser nobody is touching. Many checks look at the browser and let it
/// through by themselves; one that asks for a tap or a puzzle is left to the
/// person. Nothing here answers a check.
public struct MangaWebsiteCheckWatch: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable {
        case waiting
        /// The check is gone, or the website opened without one.
        case passed
        /// It wants the person, or the website refused the connection.
        case needsPerson
    }
    /// Seconds between glances.
    public static let interval = 0.7
    /// Glances at an unfinished check before it's the person's: 15 seconds.
    static let patience = 22
    /// Glances altogether, a slow website included: half a minute.
    static let limit = 43
    private var glances = 0, challenges = 0, blocks = 0, clears = 0
    private var sawCheck = false
    public init() {}

    /// `cleared`: the website has handed out a new pass (`cf_clearance`).
    public mutating func read(_ state: MangaWebsiteCheckState, cleared: Bool = false) -> Verdict {
        glances += 1
        switch state {
        case .loading: break
        case .challenge: sawCheck = true; challenges += 1; blocks = 0; clears = 0
        case .blocked: blocks += 1; clears = 0
        case .clear: clears += 1; blocks = 0
        }
        if cleared && state != .blocked { return .passed }
        if clears >= (sawCheck ? 2 : 5) { return .passed }
        if blocks >= 3 || challenges >= Self.patience || glances >= Self.limit { return .needsPerson }
        return .waiting
    }
}

/// One website to check, for every source on it.
public struct MangaWebsiteVisit: Equatable, Sendable {
    public struct Source: Equatable, Sendable {
        public let id: String
        /// The key its requests keep cookies under.
        public let key: String
        public let page: URL
        public init(id: String, key: String, page: URL) { self.id = id; self.key = key; self.page = page }
    }
    public let host: String
    public private(set) var sources: [Source]
    public var page: URL { sources[0].page }

    /// Groups sources by website, in order, so sources in several languages
    /// on one website need one visit.
    public static func plan(_ sources: [Source]) -> [MangaWebsiteVisit] {
        var visits: [MangaWebsiteVisit] = []
        for source in sources {
            guard let host = site(source.page) else { continue }
            if let index = visits.firstIndex(where: { $0.host == host }) {
                if !visits[index].sources.contains(where: { $0.id == source.id }) { visits[index].sources.append(source) }
            } else {
                visits.append(MangaWebsiteVisit(host: host, sources: [source]))
            }
        }
        return visits
    }
    /// A page's host without `www.`.
    public static func site(_ url: URL) -> String? {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// Which websites were tried by themselves lately, so one that keeps asking is
/// handed to the person instead of being opened over and over.
public struct MangaWebsiteAttempts: Equatable, Sendable {
    public static let pause: TimeInterval = 600
    private var tried: [String: Date] = [:]
    private var passes: [String: Date] = [:]
    public init() {}
    public func mayTry(_ host: String, now: Date = Date()) -> Bool {
        tried[host].map { now.timeIntervalSince($0) >= Self.pause } ?? true
    }
    public mutating func began(_ host: String, now: Date = Date()) { tried[host] = now; passes[host] = nil }
    public mutating func passed(_ host: String, now: Date = Date()) { passes[host] = now }
    public func justPassed(_ host: String, now: Date = Date()) -> Bool {
        passes[host].map { now.timeIntervalSince($0) < Self.pause } ?? false
    }
}
