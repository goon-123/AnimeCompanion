import Foundation

/// Covers for the person's own library and saved series, kept on the device.
///
/// The HTTP cache follows each server's cache headers and can drop a cover at
/// any time. Covers stored here stay until the archive passes its size limit,
/// when the least recently shown covers go first. They are served before any
/// network request, so library and saved-series covers show offline and are not
/// downloaded again on every launch.
///
/// Each kept cover also has a small record: where its bytes came from and the
/// server's validators, so a refresh can ask whether the cover changed without
/// downloading it again, and a cover whose address changed can still be shown
/// while the new one cannot be reached.
public actor CoverArchive {
    public static let shared = CoverArchive(directory: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent("CoverArchive", isDirectory: true))

    public static let maximumFileBytes = 12_000_000
    private let directory: URL
    private let limit: Int
    /// File name → last time it was shown. Loaded lazily from the directory.
    private var index: [String: Date]?
    private var sizes: [String: Int] = [:]
    private var total = 0
    /// File name → record. Loaded lazily from `records.json`, written shortly after changes.
    private var records: [String: CoverRecord]?
    private var recordsPending = false

    public init(directory: URL, limit: Int = 400_000_000) {
        self.directory = directory
        self.limit = limit
    }

    /// The key for a public image address (AniList, MangaBaka).
    public static func key(for url: URL) -> String { "url|" + url.absoluteString }
    /// The key for a cover that an installed extension loads for a source title.
    public static func key(source: String, imageURL: String) -> String { "source|\(source)|\(imageURL)" }
    /// The key for a saved source title's cover, whatever address it currently has.
    /// The record's `origin` says which address the kept bytes came from.
    public static func key(source: String, title: String) -> String { "title|\(source)|\(title)" }

    public func contains(_ key: String) -> Bool { loadedIndex()[Self.fileName(key)] != nil }

    public func data(for key: String) -> Data? {
        let name = Self.fileName(key)
        guard loadedIndex()[name] != nil else { return nil }
        let file = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { forget(name); return nil }
        touch(name, file: file)
        return data
    }

    public func store(_ data: Data, for key: String, record: CoverRecord? = nil) {
        guard !data.isEmpty, data.count <= Self.maximumFileBytes, data.count <= limit else { return }
        let name = Self.fileName(key)
        _ = loadedIndex()
        do {
            if !FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var folder = directory
                var values = URLResourceValues(); values.isExcludedFromBackup = true
                try? folder.setResourceValues(values)
            }
            let file = directory.appendingPathComponent(name)
            try data.write(to: file, options: .atomic)
            total -= sizes[name] ?? 0
            sizes[name] = data.count; total += data.count
            index?[name] = Date()
            setRecord(record, name: name)
            trim()
        } catch {}
    }

    /// What is known about a kept cover. Nil when the cover is not kept.
    public func record(for key: String) -> CoverRecord? {
        let name = Self.fileName(key)
        guard loadedIndex()[name] != nil else { return nil }
        return loadedRecords()[name] ?? CoverRecord()
    }

    /// Update a kept cover's record, for example after the server said it is unchanged.
    public func update(_ record: CoverRecord, for key: String) {
        let name = Self.fileName(key)
        guard loadedIndex()[name] != nil else { return }
        setRecord(record, name: name)
    }

    /// Write pending record changes now. They are otherwise written shortly after.
    public func flush() {
        guard recordsPending else { return }
        recordsPending = false
        // No folder means no kept covers, so there is nothing to describe.
        guard let records, FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .secondsSince1970
            try encoder.encode(records).write(to: recordsFile, options: .atomic)
        } catch {}
    }

    public func remove(_ key: String) {
        let name = Self.fileName(key)
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        forget(name)
    }

    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        index = [:]; sizes = [:]; total = 0; records = [:]; recordsPending = false
    }

    public var byteCount: Int { _ = loadedIndex(); return total }

    private func loadedIndex() -> [String: Date] {
        if let index { return index }
        var found: [String: Date] = [:]
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        for file in files {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  file.lastPathComponent.hasSuffix(".cover") else { continue }
            let name = file.lastPathComponent
            found[name] = values.contentModificationDate ?? .distantPast
            sizes[name] = values.fileSize ?? 0
            total += values.fileSize ?? 0
        }
        index = found
        return found
    }

    /// Record use at most once a day, so scrolling a library does not rewrite metadata.
    private func touch(_ name: String, file: URL) {
        let now = Date()
        guard let last = index?[name], now.timeIntervalSince(last) > 86_400 else { return }
        index?[name] = now
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
    }

    private func forget(_ name: String) {
        index?.removeValue(forKey: name)
        total -= sizes.removeValue(forKey: name) ?? 0
        if loadedRecords()[name] != nil { setRecord(nil, name: name) }
    }

    private var recordsFile: URL { directory.appendingPathComponent("records.json") }

    private func loadedRecords() -> [String: CoverRecord] {
        if let records { return records }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        let found = (try? Data(contentsOf: recordsFile)).flatMap { try? decoder.decode([String: CoverRecord].self, from: $0) } ?? [:]
        records = found
        return found
    }

    private func setRecord(_ record: CoverRecord?, name: String) {
        _ = loadedRecords()
        let value = record.flatMap { $0.isEmpty ? nil : $0 }
        guard records?[name] != value else { return }
        records?[name] = value
        guard !recordsPending else { return }
        recordsPending = true
        // One write for a burst of changes, such as a library refresh.
        Task { try? await Task.sleep(nanoseconds: 2_000_000_000); self.flush() }
    }

    private func trim() {
        guard total > limit, let index else { return }
        for (name, _) in index.sorted(by: { $0.value < $1.value }) where total > limit {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            forget(name)
        }
    }

    /// A stable file name for a key: 128 bits of two FNV-1a hashes, which is
    /// plenty for a few thousand covers and needs no platform crypto library.
    static func fileName(_ key: String) -> String {
        var first: UInt64 = 0xcbf2_9ce4_8422_2325, second: UInt64 = 0x8422_2325_cbf2_9ce4
        for byte in key.utf8 {
            first = (first ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
            second = (second &* 0x0000_0100_0000_01b3) ^ UInt64(byte)
        }
        return String(format: "%016llx%016llx.cover", first, second)
    }
}

/// What the archive keeps about a cover besides its bytes.
public struct CoverRecord: Codable, Equatable, Sendable {
    /// The address the kept bytes came from. Set for source title covers,
    /// whose key does not include the address.
    public var origin: String?
    /// The server's validators for the kept bytes.
    public var etag: String?
    public var lastModified: String?
    /// When the server last confirmed or replaced the kept bytes.
    public var checkedAt: Date?

    public init(origin: String? = nil, etag: String? = nil, lastModified: String? = nil, checkedAt: Date? = nil) {
        self.origin = origin; self.etag = etag; self.lastModified = lastModified; self.checkedAt = checkedAt
    }
    var isEmpty: Bool { origin == nil && etag == nil && lastModified == nil && checkedAt == nil }
}
