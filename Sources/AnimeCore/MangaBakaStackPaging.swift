import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The pages of one stack list (Featured, Trending, Top or New) as the browser
/// shows them: the server's order, each stack once, one request at a time.
///
/// Every request is a `Ticket`. A refresh or a switch to another list starts a
/// new generation, and an answer for an older ticket is dropped, so a slow page
/// from before a refresh can never be appended to the fresh list. A page that is
/// loaded is never requested again; the next page is always the one after the
/// last page that arrived.
public struct MangaBakaStackPaging: Sendable {
    /// One request the pager handed out.
    public struct Ticket: Hashable, Sendable {
        public let page: Int
        let generation: Int
    }

    /// Stop after this many pages in a row that add nothing new: either the
    /// server repeats itself, or content settings hide everything it sends.
    static let fruitlessLimit = 3
    /// MangaBaka's last page number.
    static let lastPage = 500

    public private(set) var items: [MangaBakaStack] = []
    /// The last page that arrived, 0 before the first.
    public private(set) var loadedPage = 0
    /// Whether the server said there is more after `loadedPage`.
    public private(set) var hasMore = false
    /// The request on its way, if any.
    public private(set) var pending: Ticket?
    /// Set by `restart(fresh:)` for a pull to refresh, so the later pages are
    /// fetched again too, instead of mixing a fresh first page with older ones.
    public private(set) var fresh = false
    private var ids: Set<Int> = []
    private var generation = 0
    private var fruitless = 0

    public init() {}

    /// Whether at least one page arrived since the last restart.
    public var loaded: Bool { loadedPage > 0 }
    /// Whether the end of the list may still be ahead.
    public var canLoadMore: Bool { loaded && hasMore && pending == nil }

    /// Forgets the list and hands out the ticket for its first page. Any answer
    /// for an earlier ticket is dropped from now on. The stacks shown stay
    /// until the first page arrives, unless `clear` is set.
    public mutating func restart(fresh: Bool = false, clear: Bool = false) -> Ticket {
        generation += 1
        self.fresh = fresh
        if clear { items = []; ids = []; loadedPage = 0; hasMore = false }
        let ticket = Ticket(page: 1, generation: generation)
        pending = ticket
        return ticket
    }

    /// The ticket for the next page, or nil while a request is on its way,
    /// before the first page, or at the end.
    public mutating func next() -> Ticket? {
        guard canLoadMore, loadedPage < Self.lastPage else { return nil }
        let ticket = Ticket(page: loadedPage + 1, generation: generation)
        pending = ticket
        return ticket
    }

    /// Shows a saved copy of the first page while its request is on its way.
    /// Only before anything else arrived, and only for the current generation.
    public mutating func showCached(_ page: MangaBakaPage<MangaBakaStack>, for ticket: Ticket) {
        guard ticket.generation == generation, ticket.page == 1, !loaded, items.isEmpty else { return }
        (items, ids) = Self.unique(page.items)
    }

    /// Applies an answer. Returns false when it belongs to an older generation
    /// and was dropped.
    @discardableResult
    public mutating func receive(_ page: MangaBakaPage<MangaBakaStack>, for ticket: Ticket) -> Bool {
        guard ticket.generation == generation, pending == ticket else { return false }
        pending = nil
        if ticket.page == 1 {
            (items, ids) = Self.unique(page.items)
            fruitless = items.isEmpty ? 1 : 0
        } else {
            let added = page.items.filter { ids.insert($0.id).inserted }
            items += added
            fruitless = added.isEmpty ? fruitless + 1 : 0
        }
        loadedPage = ticket.page
        hasMore = page.hasNext && page.received > 0 && fruitless < Self.fruitlessLimit && ticket.page < Self.lastPage
        return true
    }

    /// Ends a request that failed or was cancelled. The list stays as it was,
    /// and the same page can be asked for again.
    public mutating func fail(_ ticket: Ticket) {
        guard ticket.generation == generation, pending == ticket else { return }
        pending = nil
    }

    private static func unique(_ stacks: [MangaBakaStack]) -> ([MangaBakaStack], Set<Int>) {
        var seen = Set<Int>()
        return (stacks.filter { seen.insert($0.id).inserted }, seen)
    }
}

extension Error {
    /// A request that was called off rather than failed: a cancelled task or a
    /// cancelled URL load. Never worth an error message.
    public var isCancellation: Bool {
        if self is CancellationError { return true }
        if let url = self as? URLError { return url.code == .cancelled }
        return false
    }
}
