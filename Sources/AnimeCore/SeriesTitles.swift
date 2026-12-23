import Foundation

// One place for what a series is called: search-friendly titles, alternative
// titles from descriptions, and the ordered choices every title search offers.
// Nothing here changes a source's own title.

// MARK: Cleaning a title for search

public enum SeriesTitleCleaner {
    /// Words that say how a source publishes a title, not what it is called.
    private static let notes: Set<String> = [
        "raw", "raws", "uncensored", "decensored", "censored", "uncut", "official", "unofficial", "fanmade", "fan",
        "colored", "coloured", "color", "colour", "full", "hd", "hq", "webtoon", "manhwa", "manhua", "manga", "comic", "comics",
        "translated", "translation", "translations", "scan", "scans", "scanlation", "scanlations", "scanlator", "sub", "subs",
        "team", "group", "version", "ver", "edition", "digital", "complete", "completed", "ongoing", "updated", "update", "new",
        "sin", "censura", "traducido", "oficial"
    ]
    private static let languages: Set<String> = [
        "english", "eng", "en", "spanish", "espanol", "esp", "es", "latino", "castellano", "portuguese", "portugues", "ptbr", "pt", "br",
        "french", "francais", "fr", "german", "deutsch", "de", "italian", "italiano", "it", "russian", "ru", "indonesian", "indonesia", "id",
        "vietnamese", "vi", "thai", "th", "turkish", "tr", "arabic", "ar", "polish", "pl",
        "korean", "kr", "ko", "japanese", "jp", "ja", "chinese", "cn", "zh", "日本語", "한국어", "中文"
    ]
    /// Words that name a translation group when they end a bracketed note: "(Moon Scans)".
    private static let groups: Set<String> = ["scan", "scans", "scanlation", "scanlations", "scanlator", "subs", "team", "group", "translations", "fansub", "toons"]

    private static let chapterNote = #"(?:chapters?|chap|ch|episodes?|eps?|cap[ií]tulos?|cap|vol(?:ume)?|tomo)\.?\s*#?\d+(?:\.\d+)?(?:\s*[-–~]\s*\d+(?:\.\d+)?)?"#
    private static let cjkChapterNote = #"第?\s*\d+(?:\.\d+)?\s*(?:話|话|章|回|巻|卷|화|회|권)"#

    /// The title as someone would search for it: without RAW and Uncensored
    /// marks, language and group notes, chapter numbers and stray symbols.
    /// Words that belong to the name stay, and a title that is nothing but
    /// notes comes back as it was.
    public static func clean(_ title: String) -> String {
        let original = collapse(title)
        var text = unbracket(original)
        // Ornaments sources add around a title.
        text = text.map { "★☆♥♡❤◆◇■□●○▶►※†|_~～〜".contains($0) ? " " : String($0) }.joined()
        text = collapse(text)
        var previous = ""
        while previous != text {
            previous = text
            for pattern in [
                #"(?i)[\s\-–—:,]+(?:new\s+|latest\s+)?"# + chapterNote + "$",
                #"[\s\-–—:,]*"# + cjkChapterNote + "$",
                // "Title RAW", and "Title - English" with a separator before a language.
                #"(?i)[\s\-–—:,]+(?:raws?|uncensored|decensored|uncut|sin censura)$"#,
                #"(?i)\s+[-–—]\s+(?:english|spanish|español|portuguese|french|korean|japanese|chinese|official|colou?red)$"#,
                // "RAW - Title", never "RAW Hero".
                #"(?i)^(?:raws?|uncensored)\s*[-–—:]\s+"#
            ] {
                let next = collapse(text.replacingOccurrences(of: pattern, with: "", options: .regularExpression))
                if !SavedIdentity.normalize(next).isEmpty { text = next }
            }
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:,;/\\"))
        return SavedIdentity.normalize(text).isEmpty ? original : text
    }

    /// Drops bracketed notes such as "(RAW)", "[Moon Scans]" or "(Chapter 120)" and
    /// keeps the words of any other bracket, like "[Oshi no Ko]".
    private static func unbracket(_ title: String) -> String {
        let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}", "【": "】", "（": "）", "「": "」", "『": "』", "《": "》", "〈": "〉", "<": ">"]
        var result = "", held = ""
        var closing: Character?
        for character in title {
            if let end = closing {
                if character == end {
                    if !isNote(held) { result += " " + held + " " } else { result += " " }
                    held = ""; closing = nil
                } else { held.append(character) }
            } else if let end = pairs[character] {
                closing = end
            } else { result.append(character) }
        }
        // A bracket that never closes is part of the text.
        return closing == nil ? result : result + " " + held
    }

    private static func isNote(_ text: String) -> Bool {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        let trimmed = collapse(folded)
        if trimmed.isEmpty { return true }
        if trimmed.range(of: #"^(?:latest\s+|new\s+)?(?:"# + chapterNote + "|" + cjkChapterNote + ")$", options: .regularExpression) != nil { return true }
        let words = trimmed.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !words.isEmpty else { return true }
        if words.count > 1, let last = words.last, groups.contains(last) { return true }
        let joined = words.joined()
        return words.allSatisfy { notes.contains($0) || languages.contains($0) || $0.allSatisfy(\.isNumber) && words.count > 1 }
            || notes.contains(joined) || languages.contains(joined)
    }

    static func collapse(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

// MARK: Alternative titles in a description

/// Reads the titles a source lists in a description, under labels such as
/// "Alternative Names", "Associated Names", "Nombres alternativos" or "別名".
/// Only labelled lists are read, so prose never becomes a title.
public enum AlternativeTitleParser {
    /// Labels, longest first, folded like the text they are compared with.
    private static let labels: [String] = [
        "alternative titles", "alternative title", "alternative names", "alternative name", "alternative",
        "alternate titles", "alternate title", "alternate names", "alternate name",
        "alt titles", "alt title", "alt names", "alt name", "alternative(s)", "alternatives",
        "associated names", "associated name", "associated titles", "associated title",
        "also known as", "aka", "a.k.a.", "a.k.a", "other names", "other name", "other titles", "other title", "synonyms",
        "english title", "english name", "japanese title", "japanese name", "korean title", "korean name", "chinese title", "chinese name",
        "original title", "original name", "native title", "native name", "romaji", "romanized title", "romanised title",
        "nombres alternativos", "nombre alternativo", "títulos alternativos", "título alternativo", "otros nombres", "otro nombre",
        "otros títulos", "otro título", "nombres asociados", "también conocido como", "también conocida como", "título original", "sinónimos",
        "nomes alternativos", "outros nomes", "noms alternatifs", "titres alternatifs", "judul alternatif",
        "別名", "別題", "別タイトル", "原題", "英題", "他の名前", "其他名称", "其他名稱", "其他名字", "又名", "别名", "原名",
        "다른 이름", "다른 제목", "원제", "별칭", "별명"
    ].map(fold).sorted { $0.count > $1.count }
    /// Labels clear enough to be read in the middle of a line, when a source drops its line breaks.
    private static let inlineLabels: [String] = labels.filter { $0.contains(" ") || $0.unicodeScalars.contains { $0.value > 0x2E80 } }
    /// Fields that end a list of titles.
    private static let fields: [String] = [
        "author", "authors", "author(s)", "artist", "artists", "artist(s)", "status", "genre", "genres", "genre(s)", "type", "released", "release",
        "year", "publisher", "publishers", "serialization", "summary", "synopsis", "description", "tags", "tag", "rating", "rank", "views", "updated",
        "chapters", "links", "note", "notes", "source", "format", "demographic", "themes", "theme",
        "autor", "autores", "artista", "artistas", "estado", "género", "géneros", "generos", "sinopsis", "resumen", "descripción", "tipo", "editorial", "año",
        "作者", "作家", "ジャンル", "あらすじ", "状态", "類型", "简介", "작가", "장르", "줄거리"
    ].map(fold)
    private static let placeholders: Set<String> = ["none", "na", "unknown", "updating", "tba", "tbd", "null", "ninguno", "noalternativetitles", "noalternativenames"]
    private static let limit = 24

    public static func titles(in description: String) -> [String] {
        guard !description.isEmpty else { return [] }
        let key = description as NSString
        if let known = cache.object(forKey: key) { return known.titles }
        let found = parse(String(description.prefix(12_000)))
        cache.setObject(Entry(found), forKey: key)
        return found
    }

    /// Descriptions are read again by every list, match and search; each is parsed once.
    private final class Entry { let titles: [String]; init(_ titles: [String]) { self.titles = titles } }
    nonisolated(unsafe) private static let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.countLimit = 1500
        return cache
    }()

    private static func parse(_ description: String) -> [String] {
        let lines = plain(description).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(200).map { trim(String($0)) }
        var result: [String] = [], seen = Set<String>()
        func add(_ titles: [String]) {
            for title in titles where result.count < limit && seen.insert(title.lowercased()).inserted { result.append(title) }
        }
        var index = 0
        while index < lines.count, result.count < limit {
            let line = lines[index]
            index += 1
            guard !line.isEmpty, let rest = labelled(line) else { continue }
            if !rest.isEmpty { add(split(rest)); continue }
            // The label stands alone: the titles are on the lines that follow.
            var taken = 0
            while index < lines.count, taken < 16 {
                let next = lines[index]
                if next.isEmpty { index += 1; if taken > 0 { break } else { continue } }
                if labelled(next) != nil || startsField(next) { break }
                let titles = split(next)
                // One line of prose ends the list.
                guard !titles.isEmpty else { break }
                add(titles); taken += 1; index += 1
            }
        }
        return result
    }

    // MARK: Text

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Without HTML tags, entities, Markdown marks and links. Tags that break a line become line breaks.
    static func plain(_ text: String) -> String {
        var value = text
        func replace(_ pattern: String, _ with: String) {
            value = value.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        if value.contains("<") {
            replace(#"(?i)<\s*(?:br|/p|/div|/li|li|/h[1-6]|/tr|/ul|/ol|ul|ol)\b[^>]*>"#, "\n")
            replace(#"</?[a-zA-Z][^>\n]{0,300}>"#, "")
        }
        if value.contains("&") {
            for (entity, character) in [("&nbsp;", " "), ("&quot;", "\""), ("&apos;", "'"), ("&#39;", "'"), ("&#x27;", "'"), ("&#039;", "'"),
                                        ("&rsquo;", "’"), ("&lt;", "<"), ("&gt;", ">"), ("&bull;", "•"), ("&middot;", "·"), ("&amp;", "&")] {
                value = value.replacingOccurrences(of: entity, with: character, options: .caseInsensitive)
            }
        }
        value = value.replacingOccurrences(of: "\\n", with: "\n")
        replace(#"!?\[([^\]\n]{1,200})\]\((?:https?:|/)[^)\s]*\)"#, "$1")
        replace(#"\*\*|__|`"#, "")
        replace(#"(?m)^\s{0,3}#{1,6}\s+"#, "")
        return value
    }

    /// A line without list marks, emphasis and surrounding space.
    private static func trim(_ line: String) -> String {
        var text = line.trimmingCharacters(in: .whitespaces)
        text = text.replacingOccurrences(of: #"^(?:[-*+•·▪►>]+\s*)+"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"^\d{1,2}[.)]\s+"#, with: "", options: .regularExpression)
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " \t*\u{A0}\u{200B}"))
    }

    /// The text after a label in `line`, empty when the label stands alone, or nil without one.
    private static func labelled(_ line: String) -> String? {
        let folded = fold(line)
        // Offsets carry over only while folding keeps every character.
        guard folded.count == line.count else { return nil }
        for label in labels where folded.hasPrefix(label) {
            let rest = String(line.dropFirst(label.count))
            if let value = afterMark(rest) { return ended(value) }
            if rest.trimmingCharacters(in: CharacterSet(charactersIn: " *")).isEmpty { return "" }
        }
        for label in inlineLabels {
            guard let range = folded.range(of: label), range.lowerBound > folded.startIndex else { continue }
            let before = folded[folded.index(before: range.lowerBound)]
            guard !before.isLetter else { continue }
            let offset = folded.distance(from: folded.startIndex, to: range.upperBound)
            let rest = String(line.dropFirst(offset))
            // Mid-line, only a colon marks a list.
            guard let mark = rest.first(where: { !$0.isWhitespace && $0 != "*" }), ":：".contains(mark), let value = afterMark(rest), !value.isEmpty else { continue }
            return ended(value)
        }
        return nil
    }

    private static func afterMark(_ rest: String) -> String? {
        let text = rest.drop { $0 == " " || $0 == "*" || $0 == "\u{A0}" }
        guard let mark = text.first else { return nil }
        let spaced = rest.first?.isWhitespace == true
        guard ":：".contains(mark) || (spaced && "-–—".contains(mark)) else { return nil }
        return text.dropFirst().trimmingCharacters(in: CharacterSet(charactersIn: " *:\u{A0}"))
    }

    private static func startsField(_ line: String) -> Bool {
        let folded = fold(line)
        return fields.contains { field in
            guard folded.hasPrefix(field) else { return false }
            let rest = folded.dropFirst(field.count).drop { $0 == " " || $0 == "*" }
            return rest.isEmpty || ":：".contains(rest.first!)
        }
    }

    /// Stops at the next field on the same line: "A, B Author: C".
    private static func ended(_ text: String) -> String {
        let folded = fold(text)
        guard folded.count == text.count else { return text }
        var end = folded.count
        for field in fields + inlineLabels {
            var from = folded.startIndex
            while let range = folded.range(of: field, range: from..<folded.endIndex) {
                from = range.upperBound
                let clear = range.lowerBound == folded.startIndex || !folded[folded.index(before: range.lowerBound)].isLetter
                let next = folded[range.upperBound...].first { $0 != " " && $0 != "*" }
                if clear, let next, ":：".contains(next) {
                    end = min(end, folded.distance(from: folded.startIndex, to: range.lowerBound)); break
                }
            }
        }
        return String(text.prefix(end)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Splitting a list

    private static func split(_ text: String) -> [String] {
        var parts = text.components(separatedBy: CharacterSet(charactersIn: ";；•|｜\u{2022}\n"))
        if parts.count == 1 { parts = pieces(text, #"\s+[/／·]\s+|、"#) }
        if parts.count == 1, isEastAsian(text) { parts = pieces(text, #"\s*[/／]\s*"#) }
        if parts.count == 1 { parts = commaParts(text) }
        return parts.compactMap(title)
    }

    private static func pieces(_ text: String, _ pattern: String) -> [String] {
        text.replacingOccurrences(of: pattern, with: "\n", options: .regularExpression).components(separatedBy: "\n")
    }

    /// Commas separate titles, unless what follows continues the same one
    /// ("Goodbye, my dear"): the next part then starts in lowercase.
    private static func commaParts(_ text: String) -> [String] {
        var parts: [String] = []
        for part in pieces(text, #"\s*，\s*|,\s+|,(?=[^\d\s])"#) {
            if let first = part.first, first.isLowercase, let last = parts.last { parts[parts.count - 1] = last + ", " + part }
            else { parts.append(part) }
        }
        return parts
    }

    private static func title(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”„«»*,")))
        if text.hasPrefix("'"), text.hasSuffix("'"), text.count > 2 { text = String(text.dropFirst().dropLast()) }
        // "Japanese: 俺だけ…" inside a list keeps only the title.
        text = text.replacingOccurrences(of: #"(?i)^(?:english|japanese|korean|chinese|spanish|romaji|native|original|inglés|japonés|coreano|chino)\s*[:：]\s*"#,
                                         with: "", options: .regularExpression)
        let folded = SavedIdentity.normalize(text)
        guard folded.count >= (isEastAsian(text) ? 2 : 3), text.count <= 150, !placeholders.contains(folded), !text.contains("://") else { return nil }
        // Sentences are prose, not titles.
        let words = text.split(separator: " ")
        guard words.count <= 24 else { return nil }
        if text.range(of: #"[a-z]{3,}[.!?]\s+[A-ZÁÉÍÓÚ]"#, options: .regularExpression) != nil && words.count > 8 { return nil }
        if text.hasSuffix("."), !text.hasSuffix("..."), words.count > 6 { return nil }
        return text
    }

    static func isEastAsian(_ text: String) -> Bool { text.unicodeScalars.contains { SeriesTitleScript.eastAsian($0) } }
}

/// The writing system of a title.
public enum SeriesTitleScript: String, Sendable {
    case japanese, korean, chinese, latin, other

    public init(_ text: String) {
        var kana = 0, hangul = 0, han = 0, latin = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF, 0xFF66...0xFF9F: kana += 1
            case 0xAC00...0xD7A3, 0x1100...0x11FF, 0x3130...0x318F: hangul += 1
            case 0x3400...0x9FFF, 0xF900...0xFAFF: han += 1
            default: if scalar.properties.isAlphabetic && scalar.value < 0x250 { latin += 1 }
            }
        }
        if hangul > 0 && hangul >= kana { self = .korean }
        else if kana > 0 { self = .japanese }
        else if han > 0 { self = .chinese }
        else { self = latin > 0 ? .latin : .other }
    }
    public var isEastAsian: Bool { self == .japanese || self == .korean || self == .chinese }
    static func eastAsian(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0xAC00...0xD7A3, 0x3400...0x9FFF, 0xF900...0xFAFF: return true
        default: return false
        }
    }
}

// MARK: The titles a search can use

/// One title to search with, and where it came from.
public struct SeriesTitleOption: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case cleaned, original, english, known, extracted, native, romanized, translated, manual

        public var label: String {
            switch self {
            case .cleaned: return "Cleaned"
            case .original: return "Original"
            case .english: return "English"
            case .known: return "Other name"
            case .extracted: return "From description"
            case .native: return "Native"
            case .romanized: return "Romanized"
            case .translated: return "Auto-translated"
            case .manual: return "Your search"
            }
        }
    }
    public let text: String
    public let kind: Kind
    public var id: String { SeriesTitleOption.key(text) }
    public init(_ text: String, _ kind: Kind) { self.text = text; self.kind = kind }
    /// Titles that differ only in case, accents or spacing are one option.
    public static func key(_ text: String) -> String {
        SeriesTitleCleaner.collapse(text).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

/// Every known title of a series in the order a search should try them:
/// the cleaned title, known names, names from the description, native and
/// romanized names, then automatic translations. The source's own title is
/// always kept as a choice.
public enum SeriesTitleOptions {
    public static let limit = 24

    public static func make(title: String, description: String = "", known: [String] = [], series: MangaBakaSeries? = nil,
                            translated: [String] = []) -> [SeriesTitleOption] {
        var english: [String] = [], names = known, native: [String] = [], romanized: [String] = []
        if let series {
            native += [series.nativeTitle].compactMap { $0 }
            romanized += [series.romanizedTitle].compactMap { $0 }
            english += series.titles.filter { $0.language.lowercased().hasPrefix("en") }.map(\.title)
            names += [series.displayTitle, series.title] + series.titles.map(\.title)
        }
        let extracted = AlternativeTitleParser.titles(in: description)
        var result: [SeriesTitleOption] = [], seen = Set<String>()
        func add(_ text: String, _ kind: SeriesTitleOption.Kind) {
            let text = SeriesTitleCleaner.collapse(text)
            guard text.count <= 200, !SavedIdentity.normalize(text).isEmpty || SeriesTitleScript(text).isEastAsian,
                  seen.insert(SeriesTitleOption.key(text)).inserted else { return }
            result.append(.init(text, kind))
        }
        let own = SeriesTitleCleaner.collapse(title), cleaned = SeriesTitleCleaner.clean(title)
        if !own.isEmpty, SeriesTitleOption.key(cleaned) != SeriesTitleOption.key(own) { add(cleaned, .cleaned) } else { add(own, .original) }
        // A name in another script belongs with the native titles, wherever it was found.
        for text in english { add(text, .english) }
        for text in names where !SeriesTitleScript(text).isEastAsian && !romanized.contains(text) { add(text, .known) }
        for text in extracted where !SeriesTitleScript(text).isEastAsian { add(text, .extracted) }
        for text in native + (names + extracted).filter({ SeriesTitleScript($0).isEastAsian }) { add(text, .native) }
        for text in romanized { add(text, .romanized) }
        for text in translated { add(text, .translated) }
        // The title as the source writes it, when a cleaned one goes first.
        if !own.isEmpty, !result.contains(where: { $0.id == SeriesTitleOption.key(own) }) {
            result = Array(result.prefix(limit - 1))
            result.insert(.init(own, .original), at: min(1, result.count))
        }
        return Array(result.prefix(limit))
    }

    /// The titles "Search all titles" asks for: the first few, without ones
    /// that a search treats the same, so a source isn't asked twice.
    public static func searchAll(_ options: [SeriesTitleOption], limit: Int = 6) -> [String] {
        var seen = Set<String>(), result: [String] = []
        for option in options {
            let key = SavedIdentity.normalize(SeriesTitleCleaner.clean(option.text))
            guard seen.insert(key.isEmpty ? option.id : key).inserted else { continue }
            result.append(option.kind == .original ? SeriesTitleCleaner.clean(option.text) : option.text)
            if result.count == limit { break }
        }
        return result
    }
}

// MARK: What a series is

/// Where a comic comes from, when a source or the catalog says so.
public enum SeriesKind: String, Codable, Sendable {
    case manga, manhwa, manhua, novel

    /// Reads a catalog type or a source's genre field.
    public init?(field: String) {
        let words = Set(field.lowercased().split { !$0.isLetter }.map(String.init))
        if words.contains("novel") || words.contains("novels") { self = .novel }
        else if words.contains("manhwa") { self = .manhwa }
        else if words.contains("manhua") { self = .manhua }
        else if words.contains("manga") { self = .manga }
        else { return nil }
    }
    public var label: String { rawValue.capitalized }
}

extension SeriesFingerprint {
    /// A catalog series to compare with a source's title.
    public init(series: MangaBakaSeries, cover: UInt64? = nil) {
        var ids = ["mb:\(series.id)"]
        if let value = series.anilistID, value > 0 { ids.append("al:\(value)") }
        if let value = series.malID, value > 0 { ids.append("mal:\(value)") }
        self.init(id: "mb:\(series.id)", titles: series.everyTitle, creators: (series.authors + series.artists).flatMap(SeriesMatcher.creators),
                  catalogIDs: ids, cover: cover)
        year = series.year
        kind = SeriesKind(field: series.type)
        finished = Self.isFinished(series.status)
    }

    static func isFinished(_ status: String?) -> Bool? {
        guard let status = status?.lowercased() else { return nil }
        if status.contains("complete") || status.contains("finished") { return true }
        if status.contains("releasing") || status.contains("ongoing") || status.contains("publishing") { return false }
        return nil
    }

    /// A year a source states as a field ("Released: 2019"), never one from the story.
    static func statedYear(in description: String) -> Int? {
        guard let range = description.range(of: #"(?i)(?:released?|release year|year|published|publication|año)\s*\**\s*[:：]\s*\**\s*(?:19|20)\d{2}"#, options: .regularExpression) else { return nil }
        return Int(description[range].suffix(4))
    }
}

extension MangaBakaSeries {
    /// Every name the catalog knows, the shown one first.
    public var everyTitle: [String] {
        var seen = Set<String>()
        return ([displayTitle, title, nativeTitle ?? "", romanizedTitle ?? ""] + titles.map(\.title)).filter {
            !$0.isEmpty && seen.insert(SeriesTitleOption.key($0)).inserted
        }
    }
}

/// A catalog result with how it compares to the series being linked.
public struct MangaBakaMatch: Identifiable, Sendable {
    public let series: MangaBakaSeries
    public let match: SeriesMatch?
    public var id: Int { series.id }
    public init(series: MangaBakaSeries, match: SeriesMatch?) { self.series = series; self.match = match }
}

public enum MangaBakaMatcher {
    /// Results most like `original` first; the rest keep the catalog's order.
    /// The person still confirms every link.
    public static func rank(_ results: [MangaBakaSeries], for original: SeriesFingerprint, covers: [Int: UInt64] = [:]) -> [MangaBakaMatch] {
        var seen = Set<Int>()
        let scored = results.filter { seen.insert($0.id).inserted }.enumerated().map { index, series in
            (index, MangaBakaMatch(series: series, match: SeriesMatcher.compare(original, SeriesFingerprint(series: series, cover: covers[series.id]))))
        }
        return scored.sorted { a, b in
            let x = a.1.match?.score ?? 0, y = b.1.match?.score ?? 0
            return x != y ? x > y : a.0 < b.0
        }.map(\.1)
    }
}
