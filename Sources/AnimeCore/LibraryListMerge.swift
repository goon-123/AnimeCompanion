import Foundation

/// Updates a library list in place during a refresh: changed entries keep
/// their position, new ones join the end, and with `keepingOnly` (the ids the
/// finished refresh saw), entries that left the list go. Showing the list this
/// way, rather than its first refreshed page, keeps the scroll position.
public enum LibraryListMerge {
    public static func merging<Entry: Identifiable>(_ page: [Entry], into list: [Entry], keepingOnly: Set<Entry.ID>?) -> [Entry] {
        var merged = list
        var positions = Dictionary(merged.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in page {
            if let index = positions[entry.id] { merged[index] = entry }
            else { positions[entry.id] = merged.count; merged.append(entry) }
        }
        if let keepingOnly { merged.removeAll { !keepingOnly.contains($0.id) } }
        return merged
    }
}
