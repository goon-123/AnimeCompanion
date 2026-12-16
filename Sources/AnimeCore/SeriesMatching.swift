import Foundation

// MARK: Cover fingerprint

/// A 64-bit difference hash of a cover: the same picture at another size,
/// quality or with a plain border gives a nearly identical value, so two
/// sources' covers can be compared without the network.
public enum CoverHash {
    /// Hashes a grayscale picture given row by row (`width` × `height` bytes).
    /// Plain borders are trimmed first. Returns nil for a picture too small or
    /// too flat to tell apart from others, such as a blank placeholder.
    public static func make(luminance pixels: [UInt8], width: Int, height: Int) -> UInt64? {
        guard width >= 9, height >= 8, pixels.count >= width * height else { return nil }
        let frame = trimmed(pixels, width: width, height: height)
        guard frame.right - frame.left >= 9, frame.bottom - frame.top >= 8 else { return nil }
        // Average the picture into 9 × 8 cells.
        var cells = [Double](repeating: 0, count: 72)
        let cellWidth = Double(frame.right - frame.left) / 9, cellHeight = Double(frame.bottom - frame.top) / 8
        for row in 0..<8 {
            let top = frame.top + Int((Double(row) * cellHeight).rounded(.down))
            let bottom = max(top + 1, frame.top + Int((Double(row + 1) * cellHeight).rounded(.down)))
            for column in 0..<9 {
                let left = frame.left + Int((Double(column) * cellWidth).rounded(.down))
                let right = max(left + 1, frame.left + Int((Double(column + 1) * cellWidth).rounded(.down)))
                var sum = 0
                for y in top..<bottom { for x in left..<right { sum += Int(pixels[y * width + x]) } }
                cells[row * 9 + column] = Double(sum) / Double((bottom - top) * (right - left))
            }
        }
        let mean = cells.reduce(0, +) / 72
        let spread = (cells.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / 72).squareRoot()
        guard spread >= 6 else { return nil }
        var hash: UInt64 = 0
        for row in 0..<8 {
            for column in 0..<8 where cells[row * 9 + column] < cells[row * 9 + column + 1] {
                hash |= 1 << UInt64(row * 8 + column)
            }
        }
        return hash
    }

    /// Bits that differ: 0 for the same picture, about 32 for unrelated ones.
    public static func distance(_ a: UInt64, _ b: UInt64) -> Int { (a ^ b).nonzeroBitCount }

    /// The picture without plain bands along its edges, at most a fifth of each side.
    private static func trimmed(_ pixels: [UInt8], width: Int, height: Int) -> (left: Int, top: Int, right: Int, bottom: Int) {
        func flat(_ values: [UInt8]) -> Bool {
            guard let low = values.min(), let high = values.max() else { return true }
            return Int(high) - Int(low) <= 24
        }
        func row(_ y: Int, _ left: Int, _ right: Int) -> [UInt8] { Array(pixels[(y * width + left)..<(y * width + right)]) }
        func column(_ x: Int, _ top: Int, _ bottom: Int) -> [UInt8] { (top..<bottom).map { pixels[$0 * width + x] } }
        var left = 0, right = width, top = 0, bottom = height
        while top < height / 5, flat(row(top, left, right)) { top += 1 }
        while bottom > height - height / 5, flat(row(bottom - 1, left, right)) { bottom -= 1 }
        while left < width / 5, flat(column(left, top, bottom)) { left += 1 }
        while right > width - width / 5, flat(column(right - 1, top, bottom)) { right -= 1 }
        return (left, top, right, bottom)
    }
}

// MARK: What a series is known by

/// What is known about one saved series, from its source and the catalog,
/// to compare it with others. Everything here is on the device already.
public struct SeriesFingerprint: Codable, Equatable, Sendable {
    public let id: String
    /// The title the source uses, then alternative, translated and romanized titles.
    public var titles: [String]
    /// Authors and artists as the source writes them.
    public var creators: [String]
    /// Catalog entries such as "mb:12", "al:34" or "mal:56".
    public var catalogIDs: [String]
    /// `CoverHash` of the cover kept on the device.
    public var cover: UInt64?

    public init(id: String, titles: [String], creators: [String] = [], catalogIDs: [String] = [], cover: UInt64? = nil) {
        self.id = id; self.titles = titles; self.creators = creators; self.catalogIDs = catalogIDs; self.cover = cover
    }

    /// A saved title, its alternative titles from its description, and what the catalog knows about it.
    public init(record: MangaReadingRecord, identity: SavedIdentity? = nil, cover: UInt64? = nil) {
        self.init(title: record.title, identity: identity, cover: cover)
    }

    public init(title: MangaTitleReference, identity: SavedIdentity? = nil, cover: UInt64? = nil) {
        let manga = title.manga
        var names = [manga.title] + SeriesMatcher.alternativeTitles(in: manga.description)
        if let identity { names += identity.titles }
        var seen = Set<String>()
        titles = names.filter { !SavedIdentity.normalize($0).isEmpty && seen.insert(SavedIdentity.normalize($0)).inserted }
        creators = SeriesMatcher.creators(manga.author) + SeriesMatcher.creators(manga.artist)
        var ids: [String] = []
        if let value = identity?.mangaBaka, value > 0 { ids.append("mb:\(value)") }
        if let value = identity?.aniList, value > 0 { ids.append("al:\(value)") }
        if let value = identity?.mal, value > 0 { ids.append("mal:\(value)") }
        catalogIDs = ids
        self.cover = cover
        id = title.id
    }
}

// MARK: A suggested match

/// Two saved series that may be one series. Nothing is linked until the person confirms.
public struct SeriesMatch: Identifiable, Equatable, Sendable {
    public enum Reason: String, CaseIterable, Sendable {
        case catalog, title, alternativeTitle, similarTitle, cover, similarCover, creator, differentCreator

        /// A short phrase for a chip.
        public var label: String {
            switch self {
            case .catalog: return "Same catalog entry"
            case .title: return "Same title"
            case .alternativeTitle: return "Alternative title"
            case .similarTitle: return "Similar title"
            case .cover: return "Same cover"
            case .similarCover: return "Similar cover"
            case .creator: return "Same author"
            case .differentCreator: return "Different authors"
            }
        }
        /// True for reasons that argue against the match.
        public var isCaution: Bool { self == .differentCreator }
    }

    public enum Confidence: Int, Comparable, CaseIterable, Sendable {
        case possible = 1, likely, veryLikely
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        public var label: String {
            switch self {
            case .possible: return "Possible match"
            case .likely: return "Likely the same"
            case .veryLikely: return "Very likely the same"
            }
        }
        init?(score: Int) {
            if score >= SeriesMatcher.veryLikelyScore { self = .veryLikely }
            else if score >= SeriesMatcher.likelyScore { self = .likely }
            else if score >= SeriesMatcher.possibleScore { self = .possible }
            else { return nil }
        }
    }

    /// The smaller ID first, so a pair has one ID whichever side it's found from.
    public let first: String
    public let second: String
    /// 0 to 100.
    public let score: Int
    public let reasons: [Reason]
    public var confidence: Confidence { Confidence(score: score) ?? .possible }
    public var id: String { first + ":" + second }

    public init(_ a: String, _ b: String, score: Int, reasons: [Reason]) {
        first = min(a, b); second = max(a, b)
        self.score = min(100, max(0, score)); self.reasons = reasons
    }
    public func other(than id: String) -> String { id == first ? second : first }
}

// MARK: Matching

/// Finds saved series that are probably the same story under another source,
/// title or language. It combines catalog IDs, exact, alternative and fuzzy
/// titles, authors and artists, and cover similarity. A cover alone is never
/// enough for more than a possible match, and nothing is ever linked
/// without the person's confirmation.
public enum SeriesMatcher {
    static let veryLikelyScore = 85
    static let likelyScore = 55
    static let possibleScore = 35
    /// Covers this close are the same picture; up to `similarCover` they look alike.
    static let sameCover = 6
    static let similarCover = 12

    // MARK: Text

    private static let labels = [
        "alternative titles", "alternative title", "alternative names", "alternative name", "alternative",
        "alternate titles", "alternate title", "alternate names", "alternate name",
        "alt titles", "alt title", "alt names", "alt name", "associated names", "associated name",
        "also known as", "other names", "other name", "other titles", "other title", "aka", "synonyms",
        "english title", "english name", "japanese title", "korean title", "chinese title", "original title",
        "native title", "romaji", "romanized title", "別名", "其他名称", "다른 이름"
    ]

    /// Alternative titles a source lists in a description, such as
    /// "Alternative: 나 혼자만 레벨업 ; Ore dake Level Up na Ken".
    public static func alternativeTitles(in description: String) -> [String] {
        guard !description.isEmpty else { return [] }
        var titles: [String] = []
        for line in description.split(whereSeparator: \.isNewline).prefix(40) {
            // Skip list marks and emphasis such as "- " or "**" before the label.
            let text = String(line.drop { !$0.isLetter })
            let lower = text.lowercased()
            guard let label = labels.first(where: { lower.hasPrefix($0) }) else { continue }
            var rest = text.dropFirst(label.count).drop { $0 == " " || $0 == "*" }
            guard let mark = rest.first, ":：-–—".contains(mark) else { continue }
            rest = rest.dropFirst().drop { $0 == " " || $0 == "*" }
            for part in rest.split(whereSeparator: { ";；|/、\u{2022}".contains($0) }) {
                let title = part.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'“”*")))
                if SavedIdentity.normalize(title).count >= 3, title.count <= 200 { titles.append(title) }
            }
            if titles.count >= 24 { break }
        }
        return titles
    }

    private static let placeholderCreators: Set<String> = ["unknown", "na", "none", "updating", "various", "tba", "tbd", "anonymous"]

    /// Names in an author or artist field, such as "ONE, Murata Yusuke".
    public static func creators(_ field: String) -> [String] {
        field.split(whereSeparator: { ",;/&、・\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { name in
                let key = creatorKey(name)
                return key.count >= 2 && !placeholderCreators.contains(key)
            }
    }

    /// A name without case, accents or order: "Murata Yusuke" and "Yusuke Murata" match.
    public static func creatorKey(_ name: String) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let words = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0 != "and" }
        return words.sorted().joined()
    }

    /// A folded title with long vowels written one way: "Shoujo", "Shôjo" and "Shojo" match.
    public static func romanizedKey(_ title: String) -> String {
        var key = SavedIdentity.normalize(title)
        for (long, short) in [("ou", "o"), ("oo", "o"), ("oh", "o"), ("uu", "u"), ("aa", "a"), ("ii", "i"), ("ee", "e")] {
            key = key.replacingOccurrences(of: long, with: short)
        }
        return key
    }

    private static let stopwords: Set<String> = ["the", "and", "with", "from", "that", "this", "your", "for", "into", "when", "will", "manga", "manhwa", "manhua", "webtoon", "comic", "official", "colored", "novel"]

    static func words(_ title: String) -> Set<String> {
        let folded = title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 && !stopwords.contains($0) })
    }

    /// How alike two folded titles are, from 0 to 1, by shared letter pairs and shared words.
    public static func titleSimilarity(_ a: String, _ b: String) -> Double {
        let x = SavedIdentity.normalize(a), y = SavedIdentity.normalize(b)
        guard x.count >= 6, y.count >= 6 else { return x == y && !x.isEmpty ? 1 : 0 }
        if x == y { return 1 }
        let letters = MangaDuplicateFinder.dice(x, y)
        let left = words(a), right = words(b)
        let shared = left.intersection(right).count, all = left.union(right).count
        let wordScore = left.count >= 2 && right.count >= 2 && all > 0 ? Double(shared) / Double(all) : 0
        return max(letters, wordScore)
    }

    // MARK: Scoring

    private struct Prepared {
        let print: SeriesFingerprint
        let primary: Set<String>
        let keys: Set<String>
        let romanized: Set<String>
        let words: Set<String>
        let creators: Set<String>
        let catalog: Set<String>
        init(_ print: SeriesFingerprint) {
            self.print = print
            primary = Set(print.titles.prefix(1).flatMap(MangaDuplicateFinder.keys))
            keys = Set(print.titles.flatMap(MangaDuplicateFinder.keys))
            romanized = Set(print.titles.map(SeriesMatcher.romanizedKey).filter { $0.count >= 4 })
            words = Set(print.titles.flatMap(SeriesMatcher.words))
            creators = Set(print.creators.map(SeriesMatcher.creatorKey).filter { $0.count >= 2 })
            catalog = Set(print.catalogIDs)
        }
    }

    /// How two series compare, or nil when they don't look alike.
    /// `coversUsable` is false for a cover many series share, such as a source's placeholder.
    public static func compare(_ a: SeriesFingerprint, _ b: SeriesFingerprint, coversUsable: Bool = true) -> SeriesMatch? {
        compare(Prepared(a), Prepared(b), coversUsable: coversUsable)
    }

    private static func compare(_ a: Prepared, _ b: Prepared, coversUsable: Bool) -> SeriesMatch? {
        guard a.print.id != b.print.id else { return nil }
        var score = 0
        var reasons: [SeriesMatch.Reason] = []

        // The same catalog entry is as close as it gets; two different entries
        // from one catalog are two different series.
        if !a.catalog.isDisjoint(with: b.catalog) {
            score += 100; reasons.append(.catalog)
        } else {
            let providers = { (ids: Set<String>) in Set(ids.compactMap { $0.split(separator: ":").first.map(String.init) }) }
            if !providers(a.catalog).isDisjoint(with: providers(b.catalog)) { score -= 60 }
        }

        // Titles: the same title, a title the other lists as an alternative, or a near one.
        let shortKeys = { (keys: Set<String>) in keys.allSatisfy { $0.count < 5 } }
        if !a.primary.isDisjoint(with: b.primary) {
            score += shortKeys(a.primary.intersection(b.primary)) ? 35 : 60; reasons.append(.title)
        } else if !a.keys.isDisjoint(with: b.keys) {
            score += shortKeys(a.keys.intersection(b.keys)) ? 30 : 55; reasons.append(.alternativeTitle)
        } else if !a.romanized.isDisjoint(with: b.romanized) {
            score += 45; reasons.append(.similarTitle)
        } else {
            var best = 0.0
            outer: for x in a.print.titles.prefix(12) {
                for y in b.print.titles.prefix(12) {
                    best = max(best, titleSimilarity(x, y))
                    if best >= 0.97 { break outer }
                }
            }
            if best >= 0.9 { score += 45; reasons.append(.similarTitle) }
            else if best >= 0.8 { score += 30; reasons.append(.similarTitle) }
            else if best >= 0.7 { score += 15; reasons.append(.similarTitle) }
        }

        // Covers: the same picture, or one close to it.
        if coversUsable, let x = a.print.cover, let y = b.print.cover {
            let bits = CoverHash.distance(x, y)
            if bits <= sameCover { score += 40; reasons.append(.cover) }
            else if bits <= similarCover { score += 22; reasons.append(.similarCover) }
        }

        // Authors and artists, when both sources name them.
        if !a.creators.isEmpty && !b.creators.isEmpty {
            if !a.creators.isDisjoint(with: b.creators) { score += 25; reasons.append(.creator) }
            else { score -= 20; reasons.append(.differentCreator) }
        }

        guard SeriesMatch.Confidence(score: score) != nil else { return nil }
        return SeriesMatch(a.print.id, b.print.id, score: score, reasons: reasons)
    }

    /// Saved series that look like `print`, best first.
    public static func matches(for print: SeriesFingerprint, among others: [SeriesFingerprint]) -> [SeriesMatch] {
        let wanted = Prepared(print)
        let prepared = others.filter { $0.id != print.id }.map(Prepared.init)
        let placeholders = placeholderCovers(prepared.map(\.print.cover) + [print.cover])
        let ownUsable = usable(print.cover, placeholders: placeholders)
        return prepared.compactMap { other in
            compare(wanted, other, coversUsable: ownUsable && usable(other.print.cover, placeholders: placeholders))
        }.sorted(by: order)
    }

    /// Every pair of saved series that may be one series, best first. Pairs
    /// within one linked series (same `group`) and dismissed pairs are left out.
    /// Candidates come from shared titles, words, people, catalog IDs and close
    /// covers, so a large library isn't compared pair by pair.
    public static func matches(_ prints: [SeriesFingerprint], group: [String: String] = [:], ignored: Set<String> = []) -> [SeriesMatch] {
        let prepared = prints.map(Prepared.init)
        let count = prepared.count
        guard count > 1 else { return [] }
        var buckets: [String: [Int]] = [:]
        for (index, item) in prepared.enumerated() {
            var keys = Set<String>()
            keys.formUnion(item.keys.map { "t:" + $0 })
            keys.formUnion(item.romanized.map { "r:" + $0 })
            keys.formUnion(item.words.map { "w:" + $0 })
            keys.formUnion(item.creators.map { "c:" + $0 })
            keys.formUnion(item.catalog.map { "id:" + $0 })
            for key in keys { buckets[key, default: []].append(index) }
        }
        var candidates = Set<Int>()
        for (key, members) in buckets where members.count > 1 {
            // Common words and prolific authors say little on their own.
            if (key.hasPrefix("w:") || key.hasPrefix("c:")) && members.count > 40 { continue }
            for i in 0..<members.count { for j in (i + 1)..<members.count { candidates.insert(members[i] * count + members[j]) } }
        }
        let covers = prepared.map(\.print.cover)
        let placeholders = placeholderCovers(covers)
        let usable = covers.map { Self.usable($0, placeholders: placeholders) }
        for i in 0..<count {
            guard usable[i], let x = covers[i] else { continue }
            for j in (i + 1)..<count where usable[j] {
                if let y = covers[j], CoverHash.distance(x, y) <= similarCover { candidates.insert(i * count + j) }
            }
        }
        var found: [SeriesMatch] = []
        for pair in candidates {
            let i = pair / count, j = pair % count
            let a = prepared[i], b = prepared[j]
            if let x = group[a.print.id], x == group[b.print.id] { continue }
            guard let match = compare(a, b, coversUsable: usable[i] && usable[j]), !ignored.contains(match.id) else { continue }
            found.append(match)
        }
        return found.sorted(by: order)
    }

    private static func usable(_ cover: UInt64?, placeholders: [UInt64]) -> Bool {
        guard let cover else { return false }
        return !placeholders.contains { CoverHash.distance($0, cover) <= 3 }
    }

    /// Cover hashes five or more series share: a source's placeholder, not a cover.
    static func placeholderCovers(_ covers: [UInt64?]) -> [UInt64] {
        let values = covers.compactMap { $0 }
        guard values.count >= 5 else { return [] }
        var shared: [UInt64] = []
        for value in values where !shared.contains(where: { CoverHash.distance($0, value) <= 3 }) {
            if values.filter({ CoverHash.distance($0, value) <= 3 }).count >= 5 { shared.append(value) }
        }
        return shared
    }

    private static func order(_ a: SeriesMatch, _ b: SeriesMatch) -> Bool {
        if a.score != b.score { return a.score > b.score }
        return a.id < b.id
    }
}
