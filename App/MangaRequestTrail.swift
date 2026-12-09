import Foundation
import AnimeCore

/// What one check's website requests did, for the debug part of a catalog
/// check report: method, address (query values whose names look secret are
/// hidden), status, content type, size, time and an HTML page's title.
/// Never headers, cookies or bodies.
final class MangaRequestTrail: @unchecked Sendable {
    static let limit = 300
    private let lock = NSLock()
    private var stored: [String] = []

    var count: Int { lock.lock(); defer { lock.unlock() }; return stored.count }
    func add(_ line: String) {
        lock.lock(); defer { lock.unlock() }
        if stored.count < Self.limit { stored.append(line) }
    }
    /// The lines from `start` on: the last `last` of them, after a line
    /// counting any left out.
    func lines(from start: Int, last: Int = 12) -> [String] {
        lock.lock(); defer { lock.unlock() }
        guard start >= 0, start < stored.count else { return [] }
        let all = stored[start...]
        guard all.count > last else { return Array(all) }
        return ["… \(all.count - last) earlier requests"] + all.suffix(last)
    }

    /// Query names whose values are hidden.
    static let secretNames = ["token", "key", "sig", "auth", "session", "pass", "secret", "cookie", "jwt", "credential"]

    /// An address to show: no user, password or fragment, secret-looking
    /// query values replaced by "hidden", at most 160 characters.
    static func address(_ text: String) -> String {
        guard var parts = URLComponents(string: text) else { return clip(text) }
        parts.user = nil; parts.password = nil; parts.fragment = nil
        if let items = parts.percentEncodedQueryItems, !items.isEmpty {
            parts.percentEncodedQueryItems = items.map { item in
                let name = item.name.lowercased()
                return secretNames.contains(where: { name.contains($0) }) && item.value != nil
                    ? URLQueryItem(name: item.name, value: "hidden") : item
            }
        }
        return clip(parts.string ?? text)
    }
    static func clip(_ text: String, _ limit: Int = 160) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }
    /// The `<title>` of an HTML page, from its first 8 KB.
    static func title(_ body: Data, type: String) -> String? {
        let start = String(decoding: body.prefix(8_192), as: UTF8.self)
        guard type.lowercased().contains("html") || start.range(of: "<html", options: .caseInsensitive) != nil,
              let open = start.range(of: "<title", options: .caseInsensitive),
              let close = start.range(of: ">", range: open.upperBound..<start.endIndex),
              let end = start.range(of: "</title", options: .caseInsensitive, range: close.upperBound..<start.endIndex)
        else { return nil }
        let text = start[close.upperBound..<end.lowerBound].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.isEmpty ? nil : clip(text, 80)
    }
    static func size(_ count: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file) }
    static func milliseconds(since start: Date) -> Int { Int(Date().timeIntervalSince(start) * 1000) }
    /// A short name for an error: a code, a kind or a case, never its
    /// description (URL errors carry the address and its query).
    static func reason(_ error: Error) -> String {
        switch error {
        case let error as URLError: return "URLError \(error.code.rawValue)"
        case is CancellationError: return "stopped"
        case let error as MangaRuntimeIssue: return error.kind + (error.status.map { " \($0)" } ?? "")
        case let error as MangaExtensionError: return "MangaExtensionError.\(error)"
        default: return clip("\(type(of: error))", 80)
        }
    }
}

/// What a check used and saw, for the debug part of a catalog check report:
/// code identifiers, addresses and timings. Every field is optional so
/// results saved by an older build still load.
struct MangaCheckDebug: Codable, Equatable, Sendable {
    /// The runtime's diagnostic kind, or a short name for the error.
    var kind: String?
    /// The missing API or exception class, and where it was thrown.
    var api: String?
    var location: String?
    /// The website's HTTP status, for an HTTP error.
    var status: Int?
    /// The series, chapter and page image the check used.
    var series: String?
    var chapter: String?
    var image: String?
    /// What the check searched for.
    var search: String?
    /// Milliseconds each step took, by `MangaSourceCheck.Stage` raw value.
    var milliseconds: [String: Int]?
    /// The failing step's requests, oldest first.
    var requests: [String]?
    /// 2 when a failure was checked once more.
    var attempts: Int?
    /// The first try's step and error, when the second try ended differently.
    var firstTry: String?
}
