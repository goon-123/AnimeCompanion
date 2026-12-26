import Foundation

/// AniNext's own backup folder: what files are called, and which ones go when
/// there are too many. The folder shows in Files, On My iPhone, AniNext, so a
/// backup copied into it by hand is listed too.
public enum BackupFiles {
    public static let folderName = "Backups"
    public enum Kind: String, CaseIterable, Sendable {
        /// Made every day by the app.
        case automatic = "AniNext Daily"
        case manual = "AniNext Backup"
        /// What was on the device just before a backup was restored.
        case beforeRestore = "AniNext Before Restore"
        /// The person deletes their own.
        public var kept: Int? { switch self { case .automatic: return 7; case .manual: return nil; case .beforeRestore: return 3 } }
        public init?(fileName: String) {
            guard let kind = Self.allCases.first(where: { fileName.hasPrefix($0.rawValue + " ") }) else { return nil }
            self = kind
        }
    }
    public static func name(_ kind: Kind, at date: Date, timeZone: TimeZone = .current) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = timeZone; format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "\(kind.rawValue) \(format.string(from: date)).json"
    }
    /// The files to delete. The names sort by date, so the oldest go first.
    public static func surplus(_ names: [String]) -> [String] {
        Kind.allCases.flatMap { kind -> [String] in
            guard let kept = kind.kept else { return [] }
            return Array(names.filter { $0.hasSuffix(".json") && Kind(fileName: $0) == kind }.sorted(by: >).dropFirst(kept))
        }
    }
    /// Once a day, and at once when the clock was moved back.
    public static func isDue(last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) > 20 * 3600 || last > now.addingTimeInterval(3600)
    }
}
