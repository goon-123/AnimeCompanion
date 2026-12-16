import XCTest
@testable import AnimeCore

final class SeriesMatchingTests: XCTestCase {
    private let alpha = MangaSourceReference(extensionID: "ext.alpha", sourceID: "1", name: "Alpha", language: "en", homeURL: "https://alpha.example")

    // MARK: Covers

    /// A made-up cover: blocks of tone, so each half of a pair of neighbors differs clearly.
    private func picture(seed: UInt64, width: Int = 72, height: Int = 96) -> [UInt8] {
        var random = Generator(seed: seed)
        var design: [Int] = []
        for row in 0..<8 {
            var previous: Int?
            for _ in 0..<9 {
                var value = 20 + random.next(141)
                if let previous, abs(value - previous) < 30 { value = (value - 20 + 70) % 141 + 20 }
                design.append(value + row * 12)
                previous = value
            }
        }
        let blockWidth = width / 9, blockHeight = height / 8
        return (0..<height).flatMap { y in (0..<width).map { x in UInt8(design[(y / blockHeight) * 9 + x / blockWidth]) } }
    }

    private struct Generator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    private func half(_ pixels: [UInt8], width: Int, height: Int) -> [UInt8] {
        (0..<(height / 2)).flatMap { y in
            (0..<(width / 2)).map { x in
                let sum = Int(pixels[2 * y * width + 2 * x]) + Int(pixels[2 * y * width + 2 * x + 1])
                    + Int(pixels[(2 * y + 1) * width + 2 * x]) + Int(pixels[(2 * y + 1) * width + 2 * x + 1])
                return UInt8(sum / 4)
            }
        }
    }

    func testCoverHashIgnoresSizeQualityAndPlainBorders() throws {
        let cover = picture(seed: 7)
        let hash = try XCTUnwrap(CoverHash.make(luminance: cover, width: 72, height: 96))

        let smaller = try XCTUnwrap(CoverHash.make(luminance: half(cover, width: 72, height: 96), width: 36, height: 48))
        XCTAssertLessThanOrEqual(CoverHash.distance(hash, smaller), SeriesMatcher.sameCover, "Half the size is the same picture")

        var random = Generator(seed: 3)
        let noisy = cover.map { UInt8(min(255, max(0, Int($0) + random.next(17) - 8))) }
        let recompressed = try XCTUnwrap(CoverHash.make(luminance: noisy, width: 72, height: 96))
        XCTAssertLessThanOrEqual(CoverHash.distance(hash, recompressed), SeriesMatcher.sameCover, "Compression noise is the same picture")

        let band = [UInt8](repeating: 250, count: 72 * 8)
        let letterboxed = try XCTUnwrap(CoverHash.make(luminance: band + cover + band, width: 72, height: 112))
        XCTAssertLessThanOrEqual(CoverHash.distance(hash, letterboxed), SeriesMatcher.sameCover, "Plain bands are trimmed")

        for seed in [12, 99] as [UInt64] {
            let other = try XCTUnwrap(CoverHash.make(luminance: picture(seed: seed), width: 72, height: 96))
            XCTAssertGreaterThan(CoverHash.distance(hash, other), SeriesMatcher.similarCover, "Another picture is not similar")
        }
    }

    func testBlankOrTinyPicturesHaveNoHash() {
        XCTAssertNil(CoverHash.make(luminance: [UInt8](repeating: 128, count: 72 * 96), width: 72, height: 96))
        XCTAssertNil(CoverHash.make(luminance: [1, 2, 3], width: 3, height: 1))
    }

    // MARK: Text

    func testAlternativeTitlesComeFromTheDescriptionsLabelledLines() {
        let description = """
        Ten years ago, gates opened.
        Alternative : 나 혼자만 레벨업 ; Ore dake Level Up na Ken
        **Associated Names:** Solo Leveling / Only I Level Up
        Akane is a hunter too.
        """
        let titles = SeriesMatcher.alternativeTitles(in: description)
        XCTAssertEqual(titles, ["나 혼자만 레벨업", "Ore dake Level Up na Ken", "Solo Leveling", "Only I Level Up"])
        XCTAssertTrue(SeriesMatcher.alternativeTitles(in: "Akane: a girl who reads.").isEmpty)
    }

    func testCreatorsIgnorePlaceholdersCaseAndNameOrder() {
        XCTAssertEqual(SeriesMatcher.creators("ONE, Murata Yusuke"), ["ONE", "Murata Yusuke"])
        XCTAssertEqual(SeriesMatcher.creatorKey("Murata Yusuke"), SeriesMatcher.creatorKey("YUSUKE MURATA"))
        XCTAssertTrue(SeriesMatcher.creators("Unknown").isEmpty)
        XCTAssertTrue(SeriesMatcher.creators("N/A").isEmpty)
    }

    // MARK: Scoring

    private func print(_ id: String, _ titles: [String], creators: [String] = [], ids: [String] = [], cover: UInt64? = nil) -> SeriesFingerprint {
        SeriesFingerprint(id: id, titles: titles, creators: creators, catalogIDs: ids, cover: cover)
    }

    func testTranslatedTitleWithTheSameCoverAndAuthorIsLikely() throws {
        let a = print("a", ["Only I Level Up"], creators: ["Chugong"], cover: 0xF0F0_1234_ABCD_0000)
        let b = print("b", ["Na Honjaman Rebeleop"], creators: ["chugong"], cover: 0xF0F0_1234_ABCD_0007)
        let match = try XCTUnwrap(SeriesMatcher.compare(a, b))
        XCTAssertEqual(match.confidence, .likely)
        XCTAssertEqual(Set(match.reasons), [.cover, .creator])
    }

    func testACoverAloneIsOnlyAPossibleMatch() throws {
        let a = print("a", ["Only I Level Up"], cover: 0xAAAA_5555_0000_FFFF)
        let b = print("b", ["Na Honjaman Rebeleop"], cover: 0xAAAA_5555_0000_FFFF)
        let match = try XCTUnwrap(SeriesMatcher.compare(a, b))
        XCTAssertEqual(match.confidence, .possible)
        XCTAssertEqual(match.reasons, [.cover])
    }

    func testTheSameTitleByDifferentAuthorsIsOnlyPossible() throws {
        let match = try XCTUnwrap(SeriesMatcher.compare(print("a", ["The Hero Returns"], creators: ["Kim"]), print("b", ["The Hero Returns!"], creators: ["Park"])))
        XCTAssertEqual(match.confidence, .possible)
        XCTAssertTrue(match.reasons.contains(.differentCreator))
        let same = try XCTUnwrap(SeriesMatcher.compare(print("a", ["The Beginning After the End"], creators: ["TurtleMe"]),
                                                       print("b", ["The Beginning After The End"], creators: ["TurtleMe", "Fuyuki23"])))
        XCTAssertEqual(same.confidence, .veryLikely)
    }

    func testAnAlternativeTitleInTheDescriptionMatches() throws {
        let solo = MangaTitleReference(source: alpha, manga: SourceManga(url: "/solo", title: "Solo Leveling",
                                                                          description: "Alternative: Only I Level Up; Na Honjaman Rebeleop"))
        let only = MangaTitleReference(source: alpha, manga: SourceManga(url: "/only", title: "Only I Level Up"))
        let match = try XCTUnwrap(SeriesMatcher.compare(SeriesFingerprint(title: solo), SeriesFingerprint(title: only)))
        XCTAssertEqual(match.reasons, [.alternativeTitle])
        XCTAssertEqual(match.confidence, .likely)
    }

    func testCatalogEntriesDecide() throws {
        let same = try XCTUnwrap(SeriesMatcher.compare(print("a", ["Omniscient Reader"], ids: ["mb:7"]), print("b", ["Jeonjijeok Dokja Sijeom"], ids: ["mb:7"])))
        XCTAssertEqual(same.confidence, .veryLikely)
        XCTAssertNil(SeriesMatcher.compare(print("a", ["Omniscient Reader"], ids: ["mb:7"]), print("b", ["Omniscient Reader"], ids: ["mb:8"])),
                     "Two catalog entries are two series, such as a manga and its novel")
    }

    func testRomanizedSpellingsMatch() throws {
        let match = try XCTUnwrap(SeriesMatcher.compare(print("a", ["Shoujo Shuumatsu Ryokou"], creators: ["Tsukumizu"]),
                                                        print("b", ["Shōjo Shūmatsu Ryokō"], creators: ["Tsukumizu"])))
        XCTAssertTrue(match.reasons.contains(.similarTitle) || match.reasons.contains(.title))
        XCTAssertGreaterThanOrEqual(match.confidence, .likely)
    }

    func testASequelIsNotMatchedByItsTitleAlone() {
        XCTAssertNil(SeriesMatcher.compare(print("a", ["Solo Leveling"]), print("b", ["Solo Leveling: Ragnarok"])))
    }

    // MARK: Libraries

    func testASharedPlaceholderCoverMatchesNothing() {
        let names = ["Alpha Story", "Bright Night", "Crimson Lake", "Distant Shore", "Endless Road", "Frozen Garden"]
        let prints = names.enumerated().map { print("s\($0.offset)", [$0.element], cover: 0x1234_5678_9ABC_DEF0) }
        XCTAssertTrue(SeriesMatcher.matches(prints).isEmpty)
        XCTAssertTrue(SeriesMatcher.matches(for: print("new", ["Golden Hour"], cover: 0x1234_5678_9ABC_DEF0), among: prints).isEmpty)
    }

    func testLibraryMatchesLeaveOutLinkedAndDismissedPairs() {
        let prints = [print("a", ["Tower of God"]), print("b", ["Tower of God"]), print("c", ["Tower of God"]), print("d", ["Lore Olympus"])]
        let found = SeriesMatcher.matches(prints, group: ["a": "g", "b": "g"], ignored: ["a:c"])
        XCTAssertEqual(found.map(\.id), ["b:c"])
    }

    func testMatchesForOneSeriesComeBestFirst() {
        let saved = [print("x", ["Tower of God"], creators: ["SIU"]), print("y", ["Tower of Gods"]), print("z", ["Lore Olympus"])]
        let found = SeriesMatcher.matches(for: print("new", ["Tower of God"], creators: ["SIU"]), among: saved)
        XCTAssertEqual(found.map { $0.other(than: "new") }, ["x", "y"])
        XCTAssertEqual(found.first?.confidence, .veryLikely)
    }
}
