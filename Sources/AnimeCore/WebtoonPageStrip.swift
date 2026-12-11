/// A reader session uses one scroll coordinate space. Each chapter keeps its
/// own page numbers even when earlier and later chapters share that space.
public struct WebtoonPageStrip: Sendable {
    public struct Chapter: Sendable {
        public let chapter: SourceMangaChapter
        public let range: Range<Int>
        public var count: Int { range.count }
        public func localPage(_ index: Int) -> Int { index - range.lowerBound }
    }

    public private(set) var chapters: [Chapter] = []
    public private(set) var pages: [SourceMangaImage] = []
    public init() {}

    @discardableResult
    public mutating func append(_ chapter: SourceMangaChapter, pages newPages: [SourceMangaImage]) -> Bool {
        guard !newPages.isEmpty, self.chapter(url: chapter.url) == nil else { return false }
        let start = pages.count
        pages.append(contentsOf: newPages)
        chapters.append(Chapter(chapter: chapter, range: start..<pages.count))
        return true
    }

    public func chapter(url: String) -> Chapter? {
        chapters.last { $0.chapter.url == url }
    }

    public func chapter(at page: Int) -> Chapter? {
        guard pages.indices.contains(page) else { return nil }
        return chapters.last { $0.range.lowerBound <= page }
    }

    public mutating func truncate(after url: String) {
        guard let index = chapters.firstIndex(where: { $0.chapter.url == url }), index < chapters.count - 1 else { return }
        pages.removeSubrange(chapters[index].range.upperBound...)
        chapters.removeSubrange((index + 1)...)
    }
}
