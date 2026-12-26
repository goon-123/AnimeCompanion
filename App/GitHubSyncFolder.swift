import Foundation
import Security
import CryptoKit
import AnimeCore

/// The person's GitHub gist as a sync folder. Files are compressed, then
/// encrypted with a key made from the token, so only devices with the same
/// token can read them, and the gist's address alone is worth nothing.
actor GitHubSyncFolder {
    private let vault = GitHubTokenVault()
    private var hub: GitHubSync?
    private var key: SymmetricKey?
    private var opened: [String: (text: String, document: DeviceSyncDocument)] = [:]
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false; configuration.timeoutIntervalForResource = 120
        let session = URLSession(configuration: configuration)
        AppNetworkSessions.shared.register(session)
        return session
    }()

    /// Checks the token with GitHub before keeping it.
    func connect(token: String) async throws {
        let hub = makeHub(token)
        try await hub.connect()
        try vault.save(token)
        use(token, hub)
    }
    func restore() throws -> Bool {
        guard hub == nil else { return true }
        guard let token = try vault.load() else { return false }
        use(token, makeHub(token)); return true
    }
    func token() throws -> String? { try vault.load() }
    func forget() { hub = nil; key = nil; opened = [:]; vault.remove() }

    /// The other devices' snapshots. `locked` counts files made with another token.
    func read() async throws -> (documents: [DeviceSyncDocument], changed: Bool, locked: Int) {
        guard try restore(), let hub, let key else { throw GitHubSyncError.token }
        let found = try await hub.read()
        var next: [String: (text: String, document: DeviceSyncDocument)] = [:], locked = 0
        for (name, text) in found.files {
            if let known = opened[name], known.text == text { next[name] = known; continue }
            guard let data = Self.open(text, key) else { locked += 1; continue }
            next[name] = (text, try DeviceSyncDocument.read(data))
        }
        opened = next
        return (next.values.map(\.document), found.changed, locked)
    }
    func write(_ document: DeviceSyncDocument, device: String) async throws {
        guard try restore(), let hub, let key else { throw GitHubSyncError.token }
        try await hub.write(Self.seal(DeviceSyncCoding.encode(document), key), device: device)
    }

    private func use(_ token: String, _ hub: GitHubSync) { self.hub = hub; key = Self.key(token); opened = [:] }
    private func makeHub(_ token: String) -> GitHubSync {
        let session = session
        return GitHubSync(token: token) { request in
            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            return (data, response)
        }
    }
    static func key(_ token: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(token.utf8)), salt: Data("AniNext sync".utf8), info: Data("v1".utf8), outputByteCount: 32)
    }
    static func seal(_ data: Data, _ key: SymmetricKey) throws -> String {
        let small = try (data as NSData).compressed(using: .zlib) as Data
        return try ChaChaPoly.seal(small, using: key).combined.base64EncodedString()
    }
    static func open(_ text: String, _ key: SymmetricKey) -> Data? {
        guard let sealed = Data(base64Encoded: text), let box = try? ChaChaPoly.SealedBox(combined: sealed),
              let small = try? ChaChaPoly.open(box, using: key) else { return nil }
        return try? (small as NSData).decompressed(using: .zlib) as Data
    }
}

/// The token stays in this device's Keychain. It is never in a backup.
private struct GitHubTokenVault {
    private let lifetime = AppDataSession()
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.animecompanion.sync-github", kSecAttrAccount as String: "token"]
    }
    func load() throws -> String? {
        var request = query; request[kSecReturnData as String] = true; request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ServiceError.message("The GitHub token could not be read. Unlock this device and try again.") }
        return String(data: data, encoding: .utf8)
    }
    func save(_ token: String) throws {
        try lifetime.perform {
            SecItemDelete(query as CFDictionary)
            var request = query; request[kSecValueData as String] = Data(token.utf8)
            request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else { throw ServiceError.message("The GitHub token could not be saved on this device.") }
        }
    }
    func remove() { SecItemDelete(query as CFDictionary) }
}
