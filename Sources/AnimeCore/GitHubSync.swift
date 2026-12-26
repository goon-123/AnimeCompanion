import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum GitHubSyncError: LocalizedError, Equatable {
    case token, permission, busy, offline, tooLarge, unexpected
    public var errorDescription: String? {
        switch self {
        case .token: return "GitHub didn't accept this token. It may have expired or been copied in part. Make a new one and paste it on every device."
        case .permission: return "This token can't save gists. Make a new one with \u{201C}gist\u{201D} ticked."
        case .busy: return "GitHub asked AniNext to wait. It will try again by itself."
        case .offline: return "GitHub can't be reached. AniNext will try again by itself."
        case .tooLarge: return "This library is too large for GitHub sync. Use an iCloud Drive folder instead."
        case .unexpected: return "GitHub sent an answer AniNext didn't understand. It will try again by itself."
        }
    }
}

/// Sync through one secret gist in the person's own GitHub account: a file for
/// each device, written only by that device. It needs a token and nothing from
/// the app's signature. The text is already encrypted when it gets here.
public actor GitHubSync {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    public static let title = "AniNext sync"
    public static let fileSuffix = ".aninext"
    /// GitHub serves a gist's file up to 10 MB.
    public static let maximumText = 9_500_000
    /// Opens GitHub's page with the name and the one permission filled in.
    public static let tokenPage = URL(string: "https://github.com/settings/tokens/new?description=AniNext%20sync&scopes=gist")!
    private static let api = URL(string: "https://api.github.com/gists")!

    private struct File: Decodable { let truncated: Bool?; let content: String?; let raw_url: URL? }
    private struct Gist: Decodable { let id: String; let description: String?; let created_at: String?; let files: [String: File?]? }

    private let token: String
    private let send: Transport
    private var gist: String?
    private var tag: String?
    private var files: [String: String] = [:]

    public init(token: String, transport: @escaping Transport) { self.token = token; send = transport }

    /// What a person pasted, without the spaces and line breaks around it. Nil when it can't be a token.
    public static func clean(_ pasted: String) -> String? {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (20...300).contains(text.count), text.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_") }) else { return nil }
        return text
    }

    /// Finds the gist, or makes it. Two devices that each made one agree on the older.
    public func connect() async throws { _ = try await place() }

    /// Every device's file by name, and whether anything changed since the last look.
    public func read() async throws -> (files: [String: String], changed: Bool) {
        let id = try await place()
        var request = self.request(Self.api.appendingPathComponent(id))
        if let tag { request.setValue(tag, forHTTPHeaderField: "If-None-Match") }
        let (data, response) = try await answer(request)
        if response.statusCode == 304 { return (files, false) }
        if response.statusCode == 404 { forget(); throw GitHubSyncError.unexpected }
        try check(response)
        let found = try decode(Gist.self, data)
        var next: [String: String] = [:]
        for (name, file) in found.files ?? [:] where name.hasSuffix(Self.fileSuffix) {
            guard let file else { continue }
            if file.truncated != true, let content = file.content { next[name] = content; continue }
            // Long files come from GitHub's file host. The address is only followed there.
            guard let url = file.raw_url, url.scheme == "https", url.host == "gist.githubusercontent.com" else { throw GitHubSyncError.unexpected }
            var plain = URLRequest(url: url); plain.timeoutInterval = 60
            let (text, answer) = try await self.answer(plain)
            guard answer.statusCode == 200, text.count <= Self.maximumText + 1000 else { throw GitHubSyncError.unexpected }
            next[name] = String(decoding: text, as: UTF8.self)
        }
        let changed = next != files
        files = next; tag = response.value(forHTTPHeaderField: "ETag")
        return (next, changed)
    }

    /// Replaces this device's file. The others are never sent.
    public func write(_ text: String, device: String) async throws {
        guard text.utf8.count <= Self.maximumText else { throw GitHubSyncError.tooLarge }
        let id = try await place(), name = device + Self.fileSuffix
        guard files[name] != text else { return }
        var request = self.request(Self.api.appendingPathComponent(id), method: "PATCH")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["files": [name: ["content": text]]])
        let (_, response) = try await answer(request)
        if response.statusCode == 404 { forget(); throw GitHubSyncError.unexpected }
        try check(response)
        files[name] = text; tag = nil
    }

    private func place() async throws -> String {
        if let gist { return gist }
        var found: [Gist] = []
        for page in 1...10 {
            let url = URL(string: Self.api.absoluteString + "?per_page=100&page=\(page)")!
            let (data, response) = try await answer(request(url)); try check(response)
            let gists = try decode([Gist].self, data)
            found += gists.filter { $0.description == Self.title }
            if gists.count < 100 { break }
        }
        if let first = found.min(by: { ($0.created_at ?? "~", $0.id) < ($1.created_at ?? "~", $1.id) }) { gist = first.id; return first.id }
        var request = self.request(Self.api, method: "POST")
        let note = "AniNext keeps your library here so your devices stay the same. It is encrypted. Deleting this gist stops sync; your devices keep everything."
        request.httpBody = try JSONSerialization.data(withJSONObject: ["description": Self.title, "public": false, "files": ["README.md": ["content": note]]] as [String: Any])
        let (data, response) = try await answer(request)
        if response.statusCode == 404 { throw GitHubSyncError.permission }
        try check(response)
        let made = try decode(Gist.self, data); gist = made.id
        return made.id
    }
    private func forget() { gist = nil; tag = nil; files = [:] }

    private func request(_ url: URL, method: String = "GET") -> URLRequest {
        var request = URLRequest(url: url); request.httpMethod = method; request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("AniNext", forHTTPHeaderField: "User-Agent")
        return request
    }
    private func answer(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do { return try await send(request) }
        catch is CancellationError { throw CancellationError() }
        catch let error as URLError { if error.code == .cancelled { throw CancellationError() }; throw GitHubSyncError.offline }
    }
    private func check(_ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200...299: return
        case 401: throw GitHubSyncError.token
        case 403 where response.value(forHTTPHeaderField: "x-ratelimit-remaining") != "0" && response.value(forHTTPHeaderField: "Retry-After") == nil: throw GitHubSyncError.permission
        case 403, 429: throw GitHubSyncError.busy
        case 500...599: throw GitHubSyncError.offline
        default: throw GitHubSyncError.unexpected
        }
    }
    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw GitHubSyncError.unexpected }
    }
}
