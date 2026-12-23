import XCTest
@testable import AnimeCore

final class SeriesTitlesTests: XCTestCase {
    // MARK: Cleaning

    func testCleaningRemovesSourceNotesAndKeepsTheName() {
        for (title, expected) in [
            ("The Glass Harbor (RAW)", "The Glass Harbor"),
            ("The Glass Harbor RAW", "The Glass Harbor"),
            ("RAW - The Glass Harbor", "The Glass Harbor"),
            ("The Glass Harbor [Uncensored] (English)", "The Glass Harbor"),
            ("The Glass Harbor (Moon Scans)", "The Glass Harbor"),
            ("[Moon Scans] The Glass Harbor - Chapter 120", "The Glass Harbor"),
            ("The Glass Harbor Ch. 12.5", "The Glass Harbor"),
            ("The Glass Harbor (Latest Chapter 88)", "The Glass Harbor"),
            ("El puerto de cristal - Capítulo 14", "El puerto de cristal"),
            ("The Glass Harbor - Spanish", "The Glass Harbor"),
            ("★ The Glass Harbor ★", "The Glass Harbor"),
            ("나 혼자만 레벨업 120화", "나 혼자만 레벨업"),
            ("ガラスの港 第12話", "ガラスの港"),
            // Words that are part of a name stay.
            ("RAW Hero", "RAW Hero"),
            ("[Oshi no Ko]", "Oshi no Ko"),
            ("【推しの子】", "推しの子"),
            ("The Glass Harbor (Remake)", "The Glass Harbor Remake"),
            ("The Glass Harbor Season 2", "The Glass Harbor Season 2"),
            ("Re:Zero", "Re:Zero"),
            ("Let's Learn English", "Let's Learn English"),
            ("1/2 Prince", "1/2 Prince"),
            ("Raw", "Raw"),
            ("86", "86")
        ] { XCTAssertEqual(SeriesTitleCleaner.clean(title), expected, title) }
    }

    // MARK: Descriptions

    func testReadsLabelledTitlesInSeveralLanguagesAndFormats() {
        func titles(_ text: String) -> [String] { AlternativeTitleParser.titles(in: text) }
        XCTAssertEqual(titles("A quiet story.\n\nAlternative Names: Glass Port, El puerto de cristal, ガラスの港"),
                       ["Glass Port", "El puerto de cristal", "ガラスの港"])
        XCTAssertEqual(titles("Nombres alternativos: El puerto; La bahía de cristal\nAutor: Alguien"), ["El puerto", "La bahía de cristal"])
        XCTAssertEqual(titles("**Títulos Alternativos:** Uno Dos • Tres Cuatro"), ["Uno Dos", "Tres Cuatro"])
        XCTAssertEqual(titles("Otros Nombres\n- Primer puerto\n- Segundo puerto\n\nUna historia sobre el mar."), ["Primer puerto", "Segundo puerto"])
        XCTAssertEqual(titles("<p>A story.</p><b>Associated Names</b><br>Glass Port<br>유리 항구<br><br>Text"), ["Glass Port", "유리 항구"])
        XCTAssertEqual(titles("<strong>Also Known As:</strong> Glass Port &amp; Sea; 玻璃港"), ["Glass Port & Sea", "玻璃港"])
        XCTAssertEqual(titles("別名：ガラスの港、硝子港"), ["ガラスの港", "硝子港"])
        XCTAssertEqual(titles("다른 이름: 유리 항구 / 유리항"), ["유리 항구", "유리항"])
        XCTAssertEqual(titles("## Other Names\n* [Glass Port](https://example.com/a)\n* Harbor of Glass"), ["Glass Port", "Harbor of Glass"])
        // Source descriptions without line breaks.
        XCTAssertEqual(titles("A story of the sea. Alternative Titles: Glass Port, Sea Glass Author: Someone Status: Ongoing"), ["Glass Port", "Sea Glass"])
    }

    func testKeepsCommasInsideTitlesAndIgnoresProse() {
        func titles(_ text: String) -> [String] { AlternativeTitleParser.titles(in: text) }
        XCTAssertEqual(titles("Alternative: Goodbye, my dear harbor, Glass Port"), ["Goodbye, my dear harbor", "Glass Port"])
        XCTAssertEqual(titles("Alternative Names: Fate/stay harbor; Other"), ["Fate/stay harbor", "Other"])
        for prose in ["A boy also known as the Demon King wakes up in a harbor.", "An alternative-history story about ships.",
                      "Other names were carved into the wall, but nobody remembered them.", "Alternative Names: N/A", "Alternative Names: Updating", ""] {
            XCTAssertEqual(titles(prose), [], prose)
        }
        // A label followed by the story isn't a list of titles.
        XCTAssertEqual(titles("Alternative Names:\nA long time ago a ferry left the quiet harbor and never came back. Now its lights appear again every night."), [])
    }

    // MARK: Options

    func testOptionsOrderTitlesForSearchAndKeepTheOriginal() {
        let options = SeriesTitleOptions.make(title: "The Glass Harbor (RAW)", description: "Alternative Names: Glass Port; ガラスの港",
                                              known: ["The Glass Harbor", "Harbor of Glass"], translated: ["Puerto de cristal", "glass port"])
        XCTAssertEqual(options.map(\.text), ["The Glass Harbor", "The Glass Harbor (RAW)", "Harbor of Glass", "Glass Port", "ガラスの港", "Puerto de cristal"])
        XCTAssertEqual(options.map(\.kind), [.cleaned, .original, .known, .extracted, .native, .translated])
        // The original is searched as its cleaned form, so it isn't asked for twice.
        XCTAssertEqual(SeriesTitleOptions.searchAll(options), ["The Glass Harbor", "Harbor of Glass", "Glass Port", "ガラスの港", "Puerto de cristal"])
        XCTAssertEqual(SeriesTitleOptions.make(title: "The Glass Harbor").map(\.kind), [.original])
    }

    // MARK: Matching

    private func series(_ id: Int, _ title: String, native: String? = nil, type: String = "manga", year: Int? = nil, authors: [String] = [], status: String = "completed") throws -> MangaBakaSeries {
        var value: [String: Any] = ["id": id, "title": title, "type": type, "authors": authors, "status": status]
        value["native_title"] = native; value["year"] = year
        return try JSONDecoder().decode(MangaBakaSeries.self, from: JSONSerialization.data(withJSONObject: value))
    }

    func testRawTitlesMatchTheirCatalogEntryAndBetterEvidenceComesFirst() throws {
        let source = MangaSourceReference(extensionID: "x", sourceID: "1", name: "X", language: "en", homeURL: "https://x.invalid")
        let raw = MangaTitleReference(source: source, manga: SourceManga(url: "/a", title: "The Glass Harbor RAW", author: "Someone",
                                                                          description: "Released: 2019", genre: "Manhwa, Drama", status: 2))
        let print = SeriesFingerprint(title: raw)
        XCTAssertEqual(print.year, 2019); XCTAssertEqual(print.kind, .manhwa); XCTAssertEqual(print.finished, true)
        let results = [try series(1, "Silent Tide"), try series(2, "The Glass Harbor", type: "novel", year: 2015),
                       try series(3, "The Glass Harbor", type: "manhwa", year: 2019, authors: ["Someone"])]
        let ranked = MangaBakaMatcher.rank(results, for: print)
        XCTAssertEqual(ranked.map(\.id), [3, 2, 1])
        XCTAssertNil(ranked[2].match)
        XCTAssertEqual(ranked[0].match?.confidence, .veryLikely)
        XCTAssertTrue(try XCTUnwrap(ranked[0].match).reasons.contains(.year))
        XCTAssertTrue(try XCTUnwrap(ranked[1].match).reasons.contains(.differentKind))
        // The same facts about a different story never make a match.
        XCTAssertNil(SeriesMatcher.compare(print, SeriesFingerprint(series: try series(4, "Orbit Runner", type: "manhwa", year: 2019))))
    }
}
