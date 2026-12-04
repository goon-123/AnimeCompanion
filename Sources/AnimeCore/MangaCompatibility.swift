import Foundation

/// How well a source runs in AniNext's on-device runtime, from the catalog
/// audit bundled with each build. Evidence is offline (owned responses and
/// API inventory); a live website can still be down or ask for verification.
public enum MangaCompatibilityStatus: String, Codable, Sendable, Comparable {
    /// Catalog, details, chapters, pages and images passed for this exact version.
    case tested
    /// Some reading stages passed for this exact version.
    case partial
    /// A full reading flow passed for an earlier version of this extension.
    case testedEarlier = "earlier"
    /// The audit hit a runtime gap (a missing Java/Kotlin API) while reading.
    case knownIssue = "issue"

    public var label: String {
        switch self {
        case .tested: return "Tested"
        case .partial: return "Partly tested"
        case .testedEarlier: return "Tested earlier version"
        case .knownIssue: return "Known issue"
        }
    }

    public var explanation: String {
        switch self {
        case .tested: return "This version passed AniNext’s reading test: catalog, details, chapters, pages and images."
        case .partial: return "Some reading steps of this version passed AniNext’s test. Others have not been tested yet."
        case .testedEarlier: return "An earlier version of this extension passed AniNext’s reading test. This version hasn’t been tested yet."
        case .knownIssue: return "AniNext’s test found something this source needs that the app doesn’t support yet. It may fail until an app update."
        }
    }

    /// Lower is better, so a package shows its best-supported source.
    private var rank: Int {
        switch self { case .tested: return 0; case .partial: return 1; case .testedEarlier: return 2; case .knownIssue: return 3 }
    }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }
}

public struct MangaCompatibilityReport: Codable, Equatable, Sendable {
    public struct Package: Codable, Equatable, Sendable {
        public let version: String
        /// Source ID → status. Untested sources are omitted.
        public let sources: [String: MangaCompatibilityStatus]
        /// Missing host APIs seen for known issues (bounded, public API names only).
        public let gaps: [String]?
        public init(version: String, sources: [String: MangaCompatibilityStatus], gaps: [String]? = nil) {
            self.version = version; self.sources = sources; self.gaps = gaps
        }
    }

    public let schemaVersion: Int
    public let catalogRef: String
    public let generated: String
    public let packages: [String: Package]

    public init(schemaVersion: Int = 1, catalogRef: String, generated: String, packages: [String: Package]) {
        self.schemaVersion = schemaVersion; self.catalogRef = catalogRef; self.generated = generated; self.packages = packages
    }

    public static func decode(_ data: Data) throws -> MangaCompatibilityReport {
        let report = try JSONDecoder().decode(MangaCompatibilityReport.self, from: data)
        guard report.schemaVersion == 1 else { throw MangaExtensionError.invalidCatalog }
        return report
    }

    /// The status for one source of an extension version. Results for another
    /// version only carry over as "tested earlier": a known issue or partial
    /// result may not apply to a different build of the extension.
    public func status(package: String, version: String, sourceID: String) -> MangaCompatibilityStatus? {
        guard let entry = packages[package], let status = entry.sources[sourceID] else { return nil }
        if entry.version == version { return status }
        return status == .tested || status == .testedEarlier ? .testedEarlier : nil
    }

    /// The best status among an extension's sources.
    public func status(package: String, version: String) -> MangaCompatibilityStatus? {
        guard let entry = packages[package] else { return nil }
        return entry.sources.keys.compactMap { status(package: package, version: version, sourceID: $0) }.min()
    }

    public func gaps(package: String, version: String) -> [String] {
        guard let entry = packages[package], entry.version == version else { return [] }
        return entry.gaps ?? []
    }

    public static let empty = MangaCompatibilityReport(catalogRef: "", generated: "", packages: [:])
}
