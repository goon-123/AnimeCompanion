import Foundation

/// Only an actual reading gesture/motion may advance a chapter. Image layout,
/// restored offsets, zooming and repeated delegate callbacks cannot skip ahead.
public struct WebtoonChapterContinuation: Sendable {
    private var chapter = ""
    private var interacted = false
    private var issued = false
    public init() {}
    public mutating func reset(chapter: String) { self.chapter = chapter; interacted = false; issued = false }
    public mutating func didScroll() { interacted = true }
    public mutating func clearReadingIntent() { interacted = false }
    public var hasReadingIntent: Bool { interacted }
    public mutating func claim(chapter: String, enabled: Bool, hasNext: Bool, atEnd: Bool,
        readingTailReady: Bool, allowed: Bool, zoomed: Bool) -> Bool {
        guard chapter == self.chapter, !chapter.isEmpty, !issued, interacted,
              enabled, hasNext, atEnd, readingTailReady, allowed, !zoomed else { return false }
        issued = true
        return true
    }

    public static func readingTailReady(from readingPage: Int, chapter: Range<Int>, visible: ClosedRange<Int>,
                                        loaded: Set<Int>, failures: Set<Int>) -> Bool {
        guard chapter.contains(readingPage) else { return false }
        return !failures.contains(where: visible.contains) && (readingPage..<chapter.upperBound).allSatisfy(loaded.contains)
    }
}

public enum WebtoonReadingPosition {
    /// Page offsets are in unscaled scroll coordinates. The last offset is
    /// the end of the last page and does not include the footer.
    public static func displayPage(top: CGFloat, viewport: CGFloat, maxScrollY: CGFloat,
                                   offsets: [CGFloat], pages: Range<Int>) -> Int {
        guard !pages.isEmpty, pages.lowerBound >= 0, pages.upperBound < offsets.count else { return 0 }
        guard pages.count > 1, maxScrollY > 0 else { return pages.lowerBound }
        let start = offsets[pages.lowerBound]
        let travelled = max(0, top - start)
        let progress = min(1, travelled / maxScrollY)
        if travelled > 0 && travelled + 0.5 >= maxScrollY { return pages.upperBound - 1 }
        return page(at: top + max(0, viewport) * progress, offsets: offsets, pages: pages)
    }

    public static func page(at y: CGFloat, offsets: [CGFloat], pages: Range<Int>) -> Int {
        var lower = pages.lowerBound, upper = max(lower, pages.upperBound - 1)
        let aligned = y + 0.5
        while lower < upper {
            let mid = (lower + upper + 1) / 2
            if offsets[mid] <= aligned { lower = mid } else { upper = mid - 1 }
        }
        return lower
    }
}

public enum WebtoonReadAhead {
    public static let concurrentLoads = 5
    public static let pages = 8
    public static func distance(viewport: CGFloat, speed: Double) -> CGFloat {
        max(viewport * 4, CGFloat(speed) * 5)
    }
}
