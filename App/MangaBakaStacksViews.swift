import SwiftUI
import AnimeCore

// MangaBaka Stacks: lists of series curated by MangaBaka's readers and staff.
// Browsing and reading stacks use MangaBaka's public routes. The MangaBaka
// sign-in carries no stack permission, so saving a stack keeps it on this
// device (and in device sync); Open on MangaBaka covers voting and following.

struct MangaBakaStacksRoute: Hashable { var shelf: MangaBakaStackShelf = .featured }
struct MangaBakaStackRoute: Hashable {
    let stack: MangaBakaStack
    static func == (left: Self, right: Self) -> Bool { left.stack.id == right.stack.id }
    func hash(into hasher: inout Hasher) { hasher.combine(stack.id) }
}

/// Stacks saved on this device, newest first.
struct SavedMangaBakaStacks: DynamicProperty {
    @AppStorage(MangaBakaSavedStacks.storageKey) private var data = Data()
    var value: MangaBakaSavedStacks { MangaBakaSavedStacks(data: data) }
    var ids: Set<Int> { Set(value.stacks.map(\.id)) }
    func toggle(_ stack: MangaBakaStack) { var next = value; next.toggle(stack); data = next.data }
    /// Keeps saved copies' titles, counts and covers current.
    func refresh(from stacks: [MangaBakaStack]) {
        var next = value
        let before = next
        next.refresh(from: stacks)
        if next != before { data = next.data }
    }
}

// MARK: Cards

/// Up to three covers fanned like a stack of books.
struct StackCollage: View {
    let stack: MangaBakaStack
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            let coverWidth = max(1, min(width * 0.46, height / 1.45 * 0.9))
            let covers = Array(stack.covers.prefix(3))
            ZStack {
                LinearGradient(colors: [Theme.accent.opacity(0.30), Theme.accent.opacity(0.06)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if covers.isEmpty {
                    Image(systemName: "square.stack.3d.up").font(.system(size: max(18, coverWidth * 0.35)))
                        .foregroundStyle(Theme.accent.opacity(0.7))
                } else {
                    ForEach(Self.slots(count: covers.count), id: \.index) { slot in
                        cover(covers[slot.index], width: coverWidth)
                            .rotationEffect(.degrees(slot.angle))
                            .offset(x: slot.shift * coverWidth * 0.56, y: abs(slot.shift) * coverWidth * 0.06)
                            .zIndex(slot.depth)
                    }
                }
            }.frame(width: width, height: height).clipped()
                // One flattened layer: three rotated covers with shadows no
                // longer cost three offscreen passes per card while scrolling.
                .drawingGroup()
        }.accessibilityHidden(true)
    }
    private func cover(_ cover: MangaBakaStackCover, width: CGFloat) -> some View {
        ArtworkImage(url: cover.thumbnailURL, pointSize: width) { $0.resizable().scaledToFill() } placeholder: {
            ZStack { Theme.surface; Image(systemName: "book.closed").foregroundStyle(.secondary) }
        }
        .frame(width: width, height: width * 1.45).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(.white.opacity(0.18), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
    }
    private struct Slot { let index: Int; let shift: CGFloat; let angle: Double; let depth: Double }
    /// Back to front: the outer covers lean out, the first cover sits on top in the middle.
    private static func slots(count: Int) -> [Slot] {
        switch count {
        case 1: return [Slot(index: 0, shift: 0, angle: 0, depth: 2)]
        case 2: return [Slot(index: 1, shift: 0.45, angle: 7, depth: 1), Slot(index: 0, shift: -0.45, angle: -7, depth: 2)]
        default: return [Slot(index: 1, shift: -1, angle: -9, depth: 1), Slot(index: 2, shift: 1, angle: 9, depth: 1),
                         Slot(index: 0, shift: 0, angle: 0, depth: 2)]
        }
    }
}

/// Featured, spoiler and saved marks over a stack's covers.
private struct StackCardBadges: View {
    let stack: MangaBakaStack
    let saved: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            if stack.isFeatured { badge("Featured", symbol: "star.fill") }
            if stack.isSpoiler { badge("Spoilers", symbol: "eye.slash") }
            Spacer(minLength: 0)
            if saved {
                Image(systemName: "bookmark.fill").font(.caption.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Theme.accent, in: Circle())
                    .accessibilityLabel("Saved")
            }
        }.padding(7)
    }
    private func badge(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol).font(.caption2.weight(.bold)).labelStyle(.titleAndIcon)
            .padding(.horizontal, 7).padding(.vertical, 4).foregroundStyle(.white)
            .background(.black.opacity(0.62), in: Capsule())
    }
}

/// Series count, then who made it.
private func stackFacts(_ stack: MangaBakaStack) -> String {
    var parts = [stack.entryCount == 1 ? "1 series" : "\(stack.entryCount.formatted()) series"]
    if stack.voteCount > 0 { parts.append("\(stack.voteCount.formatted()) votes") }
    return parts.joined(separator: " · ")
}
private func stackByline(_ stack: MangaBakaStack) -> String {
    if let owner = stack.owner?.displayName { return "by " + owner }
    return stack.kindLabel ?? "MangaBaka"
}

/// A stack in a grid or shelf. Every card has the same shape: the collage,
/// a two-line title and one line each for the count and the curator.
struct MangaBakaStackCard: View {
    let stack: MangaBakaStack
    var saved = false
    /// A fixed width for shelves; grids size cards themselves.
    var width: CGFloat? = nil
    private var titles = SeriesTitleStyle()
    init(stack: MangaBakaStack, saved: Bool = false, width: CGFloat? = nil) {
        self.stack = stack; self.saved = saved; self.width = width
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StackCollage(stack: stack)
                .aspectRatio(titles.overlaid ? 1 : 1.3, contentMode: .fit)
                .overlay { if titles.overlaid { SeriesTitleScrim() } }
                .overlay(alignment: .bottomLeading) { if titles.overlaid { overlaidTitle } }
                .overlay(alignment: .top) { StackCardBadges(stack: stack, saved: saved) }
            if !titles.overlaid { VStack(alignment: .leading, spacing: 4) {
                Text(stack.displayTitle).font(.subheadline.weight(.semibold))
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                Text(stackFacts(stack)).font(.caption).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
                Text(stackByline(stack)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(width: width)
        .seriesCardChrome()
        .accessibilityElement(children: .combine)
        .accessibilityLabel([stack.displayTitle, stackFacts(stack), stackByline(stack), saved ? "Saved" : nil].compactMap { $0 }.joined(separator: ", "))
    }
}

extension MangaBakaStackCard {
    private var overlaidTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(stack.displayTitle).font(.subheadline.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
            Text(stackFacts(stack)).font(.caption).foregroundStyle(.white.opacity(0.8)).lineLimit(1).monospacedDigit()
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.55), radius: 2, y: 1)
        .padding(9).frame(maxWidth: .infinity, alignment: .leading).allowsHitTesting(false)
    }
}

/// A stack in a list: the collage where a cover goes, the description below.
struct MangaBakaStackRow: View {
    let stack: MangaBakaStack
    var saved = false
    var posterWidth: CGFloat = 100
    var body: some View {
        SeriesListRow(posterWidth: posterWidth) {
            SeriesRowContent(title: stack.displayTitle, posterWidth: posterWidth) {
                StackCollage(stack: stack)
            } details: {
                HStack(spacing: 4) {
                    if saved { Image(systemName: "bookmark.fill").foregroundStyle(Theme.accent).accessibilityLabel("Saved") }
                    Text(stackFacts(stack)).monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
                Text(stackByline(stack)).font(.caption).foregroundStyle(.secondary)
                Text(stack.description ?? " ").font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            SeriesTagRow {
                if stack.isFeatured { SeriesTagChip(title: "Featured") }
                if let kind = stack.kindLabel { SeriesTagChip(title: kind) }
                if stack.isSpoiler { SeriesTagChip(title: "Spoilers") }
                if let rating = stack.rating, rating != .safe { SeriesTagChip(title: rating.label) }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Save, open on MangaBaka and share, wherever a stack is shown.
private struct StackActions: View {
    let stack: MangaBakaStack
    let saved: Bool
    let toggle: () -> Void
    var body: some View {
        Button(saved ? "Remove from saved stacks" : "Save stack", systemImage: saved ? "bookmark.slash" : "bookmark", action: toggle)
        Link(destination: stack.webURL) { Label("Open on MangaBaka", systemImage: "safari") }
        ShareLink(item: stack.webURL) { Label("Share stack", systemImage: "square.and.arrow.up") }
    }
}

// MARK: Explore shelf

/// Manga Explore's Stacks row: featured stacks, or trending ones when none are featured.
struct MangaBakaStacksShelf: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    /// The iPhone's page shows each stack on a tile of its own.
    private let tiles: Bool
    private var saved = SavedMangaBakaStacks()
    init(tiles: Bool = false) { self.tiles = tiles }
    @State private var stacks: [MangaBakaStack] = []
    /// Starts true: before the first load the row shows stack-sized
    /// placeholders, never "No stacks match your content ratings."
    @State private var loading = true
    @State private var error: String?
    @State private var retry = 0
    var body: some View {
        let savedIDs = saved.ids
        VStack(alignment: .leading, spacing: 14) {
            HomeWidgetHeader(title: "Stacks", detail: tiles ? nil : "Reading lists made by MangaBaka members") {
                NavigationLink(value: MangaBakaStacksRoute()) { SpotlightLink(title: "See all") }.buttonStyle(.plain)
                    .accessibilityLabel("See all MangaBaka Stacks").accessibilityIdentifier("explore-stacks-see-all")
            }
            if !stacks.isEmpty {
                HomeShelf(spacing: tiles ? 12 : 16) {
                    ForEach(Array(stacks.enumerated()), id: \.element.id) { index, stack in
                        NavigationLink(value: MangaBakaStackRoute(stack: stack)) {
                            if tiles { StackTile(stack: stack, saved: savedIDs.contains(stack.id), tint: PhoneKind.tints[index % PhoneKind.tints.count]) }
                            else { StackFan(stack: stack, saved: savedIDs.contains(stack.id)) }
                        }.buttonStyle(.plain)
                            .contextMenu { StackActions(stack: stack, saved: savedIDs.contains(stack.id)) { saved.toggle(stack) } }
                            .accessibilityIdentifier("stack-card-\(stack.id)")
                    }
                }
            } else if loading {
                HomeShelf(spacing: 16) {
                    ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Spotlight.panel).frame(width: tiles ? StackTile.size.width : StackFan.width, height: tiles ? StackTile.size.height + 52 : 232) }
                }.allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Loading stacks")
            } else if let error {
                NoticeView(message: error) { retry += 1 }
            } else {
                Text("No stacks match your content ratings.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("explore-stacks")
        .task(id: "\(preferences.mangaBakaContent)-\(retry)") { await load(refresh: retry > 0) }
    }
    private func load(refresh: Bool) async {
        // The saved copy first, so the row has its cards on the first frame
        // after a launch; the request then only replaces what changed.
        if stacks.isEmpty, !refresh {
            let filter = preferences.mangaBakaContent
            var cached = await account.api.cachedStacks(.featured, limit: 12, contentFilter: filter)?.items ?? []
            if cached.isEmpty { cached = await account.api.cachedStacks(.trending, limit: 12, contentFilter: filter)?.items ?? [] }
            if !cached.isEmpty, stacks.isEmpty { stacks = cached }
        }
        loading = true; defer { loading = false }
        do {
            var found = try await account.api.stacks(.featured, limit: 12, contentFilter: preferences.mangaBakaContent, refresh: refresh).items
            if found.isEmpty {
                found = try await account.api.stacks(.trending, limit: 12, contentFilter: preferences.mangaBakaContent, refresh: refresh).items
            }
            guard !Task.isCancelled else { return }
            if found != stacks { stacks = found }
            error = nil
            saved.refresh(from: found)
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            // Stacks already shown stay; only an empty row shows the failure.
            if stacks.isEmpty { self.error = error.localizedDescription }
        }
    }
}

/// A stack as three of its covers leaning on each other.
private struct StackFan: View {
    static let width: CGFloat = 196
    let stack: MangaBakaStack
    let saved: Bool
    private struct Place { let width: CGFloat; let angle: Double; let x: CGFloat }
    private static let places = [Place(width: 106, angle: -3, x: 6), Place(width: 98, angle: 5, x: 54), Place(width: 92, angle: 8, x: 91)]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .bottomLeading) {
                if stack.covers.isEmpty {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Spotlight.panel).frame(width: 106, height: 154)
                        .overlay { Image(systemName: "square.stack.3d.up").font(.title2).foregroundStyle(.secondary) }.padding(.leading, 6)
                }
                // Back to front: the first cover stands in front.
                ForEach(Array(zip(stack.covers.prefix(3), Self.places).enumerated()).reversed(), id: \.offset) { _, pair in
                    StackFanCover(cover: pair.0, width: pair.1.width).rotationEffect(.degrees(pair.1.angle), anchor: .bottom).offset(x: pair.1.x)
                }
            }.frame(width: Self.width, height: 168, alignment: .bottomLeading)
                // One flattened layer, instead of three tilted covers with
                // shadows drawn again while the row scrolls.
                .drawingGroup()
                .overlay(alignment: .topTrailing) {
                    if saved {
                        Image(systemName: "bookmark.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.onAccent).frame(width: 26, height: 26)
                            .background(Theme.accent, in: Circle()).accessibilityLabel("Saved")
                    }
                }
            // Always as tall as two lines and a count, so the row never changes height.
            VStack(alignment: .leading, spacing: 2) { Text("A\nA").font(.callout.weight(.bold)); Text("A").font(.subheadline) }.hidden()
                .frame(width: Self.width, alignment: .leading).overlay(alignment: .topLeading) { words }
        }.frame(width: Self.width, alignment: .topLeading).foregroundStyle(.primary).contentShape(Rectangle())
            .accessibilityElement(children: .combine)
    }
    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(stack.displayTitle).font(.callout.weight(.bold)).lineLimit(2)
            Text([stack.entryCount == 1 ? "1 title" : "\(stack.entryCount.formatted()) titles", stackByline(stack)].joined(separator: ", "))
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1).monospacedDigit()
            if stack.isSpoiler { Label("Spoilers", systemImage: "eye.slash").font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
        }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
    }
}
/// The iPhone's stack: its first cover in front of the next two, on a tile,
/// with its name underneath.
private struct StackTile: View {
    static let size = CGSize(width: 214, height: 172)
    let stack: MangaBakaStack
    let saved: Bool
    let tint: Color
    var body: some View {
        let covers = Array(stack.covers.prefix(3))
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                LinearGradient(colors: [tint, PhoneKind.ground], startPoint: .top, endPoint: .bottom)
                if covers.isEmpty { Image(systemName: "square.stack.3d.up").font(.largeTitle).foregroundStyle(.white.opacity(0.7)) }
                if covers.count > 1 { StackFanCover(cover: covers[1], width: 86).rotationEffect(.degrees(-13)).offset(x: -41, y: 11) }
                if covers.count > 2 { StackFanCover(cover: covers[2], width: 86).rotationEffect(.degrees(13)).offset(x: 41, y: 11) }
                if let front = covers.first { StackFanCover(cover: front, width: 95).offset(y: 5) }
            }.frame(width: Self.size.width, height: Self.size.height).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if saved {
                        Image(systemName: "bookmark.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.onAccent).frame(width: 26, height: 26)
                            .background(Theme.accent, in: Circle()).padding(10).accessibilityLabel("Saved")
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(stack.displayTitle).font(.callout.weight(.semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(stack.entryCount == 1 ? "1 series" : "\(stack.entryCount.formatted()) series").monospacedDigit()
                    if stack.isSpoiler { Label("Spoilers", systemImage: "eye.slash") }
                }.font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }.frame(width: Self.size.width, alignment: .topLeading).foregroundStyle(.primary).contentShape(Rectangle())
            .accessibilityElement(children: .combine)
    }
}
private struct StackFanCover: View {
    let cover: MangaBakaStackCover
    let width: CGFloat
    var body: some View {
        ArtworkImage(url: cover.thumbnailURL, pointSize: width) { $0.resizable().scaledToFill() } placeholder: {
            ZStack { Theme.surface; Image(systemName: "book.closed").foregroundStyle(.secondary) }
        }.frame(width: width, height: width * 1.45).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 5).accessibilityHidden(true)
    }
}

// MARK: Browser

/// Every public stack: featured, trending, top and new, and the ones saved here.
struct MangaBakaStacksView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @State private var shelf: MangaBakaStackShelf
    /// Every page of the list shown, each stack once, one request at a time.
    @State private var paging = MangaBakaStackPaging()
    /// The list and content settings `paging` holds, so coming back to this
    /// page shows what was there without asking again.
    @State private var loadedKey: String?
    @State private var error: String?
    @State private var width: CGFloat = 0
    private var layout = SeriesLayoutChoice(.stacks)
    private var saved = SavedMangaBakaStacks()
    private var posters = SeriesListPosterWidth()
    init(initial: MangaBakaStackShelf = .featured) { _shelf = State(initialValue: initial) }

    private var shown: [MangaBakaStack] {
        shelf == .saved ? saved.value.stacks.filter { $0.isVisible(contentFilter: preferences.mangaBakaContent) } : paging.items
    }
    private var loading: Bool { shelf != .saved && paging.pending != nil }
    private var key: String { "\(shelf.rawValue)-\(preferences.mangaBakaContent)" }
    var body: some View {
        let shown = shown, savedIDs = saved.ids
        ScrollView {
            // Not lazy: the grid and list inside are, and a lazy stack around
            // them would add and remove the page footer as cells scroll by.
            VStack(alignment: .leading, spacing: 16) {
                Text("Lists of series put together by MangaBaka's readers and staff: themes, moods, rankings and reading orders.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Picker("Stacks", selection: $shelf) {
                    ForEach(MangaBakaStackShelf.allCases) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).accessibilityIdentifier("stacks-shelf-picker")
                SeriesControlsRow(.stacks, identifier: "stacks-layout", columnsIdentifier: "stacks-columns") {
                    Text(countLabel(shown.count)).font(.caption).foregroundStyle(.secondary).lineLimit(1).accessibilityIdentifier("stacks-count")
                }
                #if DEBUG
                if PerformancePreview.pagedStacks {
                    Text("Repeated requests: \(PerformancePreview.stackRequests.repeated)").font(.caption2).foregroundStyle(.secondary)
                        .accessibilityIdentifier("stacks-repeated-requests")
                }
                #endif
                if let error, shown.isEmpty {
                    NoticeView(message: error) { Task { await reload(refresh: true) } }
                } else if shown.isEmpty && (shelf == .saved || (paging.loaded && !loading)) {
                    ContentUnavailableView(shelf == .saved ? "No saved stacks" : "No stacks", systemImage: "square.stack.3d.up",
                        description: Text(shelf == .saved ? "Save a stack from its page or by touching and holding it." : "No stacks match your content settings."))
                }
                if layout.isGrid {
                    SeriesGrid(shown, collection: .stacks, identifier: "stacks-grid") { stack in
                        link(stack) { MangaBakaStackCard(stack: stack, saved: savedIDs.contains(stack.id)) }
                    }
                } else {
                    SeriesList(items: shown, identifier: "stacks-list") { stack in
                        link(stack) { MangaBakaStackRow(stack: stack, saved: savedIDs.contains(stack.id), posterWidth: posters.width(in: width)) }
                    }
                }
                if shelf != .saved && paging.hasMore && error == nil {
                    AutomaticPageFooter(cursor: paging.loadedPage, ready: paging.canLoadMore) { await loadMore() }
                }
                if loading { ProgressView().frame(maxWidth: .infinity).padding() }
                else if let error, !shown.isEmpty { NoticeView(message: error) { Task { await loadMore() } } }
            }
            .padding(18).frame(maxWidth: 1100).frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .background(Theme.background)
        .navigationTitle("MangaBaka Stacks").navigationBarTitleDisplayMode(.inline)
        .refreshable { await reload(refresh: true) }
        .task(id: key) {
            // Back from a stack: the list, its pages and the scroll position stay.
            guard loadedKey != key || !paging.loaded else { return }
            await reload(refresh: false)
        }
        .accessibilityIdentifier("stacks-browser")
    }
    private func link<Label: View>(_ stack: MangaBakaStack, @ViewBuilder label: () -> Label) -> some View {
        let isSaved = saved.ids.contains(stack.id)
        return NavigationLink(value: MangaBakaStackRoute(stack: stack), label: label).buttonStyle(.plain)
            .contextMenu { StackActions(stack: stack, saved: isSaved) { saved.toggle(stack) } }
            .accessibilityIdentifier("stack-card-\(stack.id)")
    }
    private func countLabel(_ count: Int) -> String {
        if shelf == .saved { return count == 1 ? "1 saved stack" : "\(count) saved stacks" }
        return count == 1 ? "1 stack" : "\(count) stacks"
    }
    /// The first page again: a different list or content settings start
    /// empty, with the saved copy shown at once; a pull to refresh keeps the
    /// stacks shown until the fresh page arrives, then fetches later pages fresh too.
    private func reload(refresh: Bool) async {
        guard shelf != .saved else { paging = MangaBakaStackPaging(); loadedKey = nil; error = nil; return }
        let requested = shelf, filter = preferences.mangaBakaContent, requestedKey = key
        let ticket = paging.restart(fresh: refresh, clear: !refresh)
        if !refresh, let cached = await account.api.cachedStacks(requested, page: 1, contentFilter: filter) {
            paging.showCached(cached, for: ticket)
        }
        do {
            let result = try await account.api.stacks(requested, page: 1, contentFilter: filter, refresh: refresh)
            guard paging.receive(result, for: ticket) else { return }
            loadedKey = requestedKey; error = nil
            saved.refresh(from: result.items)
        } catch {
            paging.fail(ticket)
            guard !error.isCancellation, requested == shelf else { return }
            self.error = error.localizedDescription
        }
    }
    /// The page after the last one that arrived, unless one is on its way.
    private func loadMore() async {
        guard shelf != .saved, let ticket = paging.next() else { return }
        let requested = shelf, filter = preferences.mangaBakaContent
        do {
            let result = try await account.api.stacks(requested, page: ticket.page, contentFilter: filter, refresh: paging.fresh)
            if paging.receive(result, for: ticket) { error = nil }
        } catch {
            paging.fail(ticket)
            guard !error.isCancellation, requested == shelf else { return }
            self.error = error.localizedDescription
        }
    }
}

// MARK: Stack page

/// One stack: its covers, curator and description, then its series in the
/// stack's order with each series' library status and the curator's notes.
struct MangaBakaStackView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stack: MangaBakaStack
    @State private var detail: MangaBakaStackDetail?
    @State private var loading = false
    @State private var error: String?
    @State private var expanded = false
    @State private var filter = StackFilter.all
    @State private var width: CGFloat = 0
    private var layout = SeriesLayoutChoice(.stacks)
    private var saved = SavedMangaBakaStacks()
    private var posters = SeriesListPosterWidth()
    init(stack: MangaBakaStack) { self.stack = stack }

    enum StackFilter: String, CaseIterable, Identifiable {
        case all = "All series", notInLibrary = "Not in my library", inLibrary = "In my library"
        var id: String { rawValue }
    }
    private var current: MangaBakaStack { detail?.stack ?? stack }
    private var entries: [MangaBakaStackEntry] {
        (detail?.entries ?? []).filter { $0.series.isVisible(contentFilter: preferences.mangaBakaContent) }
    }
    private var shown: [MangaBakaStackEntry] {
        switch filter {
        case .all: return entries
        case .inLibrary: return entries.filter { account.entries[$0.series.id] != nil }
        case .notInLibrary: return entries.filter { account.entries[$0.series.id] == nil }
        }
    }
    var body: some View {
        let isSaved = saved.ids.contains(stack.id)
        let entries = entries, shown = shown
        ScrollView {
            // Not lazy: only the grid or list inside is. A lazy grid in a lazy stack
            // can come out blank after more titles load.
            VStack(alignment: .leading, spacing: 18) {
                header(isSaved: isSaved, entries: entries)
                if let error, detail == nil {
                    NoticeView(message: error) { Task { await load(refresh: true) } }
                } else if detail == nil {
                    ProgressView("Loading stack…").frame(maxWidth: .infinity).padding()
                } else {
                    SeriesControlsRow(.stacks, identifier: "stack-series-layout", columnsIdentifier: "stack-series-columns") {
                        Menu {
                            Picker("Show", selection: $filter) { ForEach(StackFilter.allCases) { Text($0.rawValue).tag($0) } }
                        } label: {
                            Label(filter == .all ? "\(entries.count) series" : "\(shown.count) of \(entries.count)",
                                  systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                                .font(.subheadline.weight(.medium)).monospacedDigit().lineLimit(1)
                        }.accessibilityIdentifier("stack-series-filter")
                    }
                    if shown.isEmpty {
                        Text(entries.isEmpty ? "None of this stack's series match your content settings." : "No series match this filter.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else if layout.isGrid {
                        SeriesGrid(shown, collection: .stacks, identifier: "stack-series-grid") { entry in
                            NavigationLink(value: MangaBakaSeriesRoute(series: entry.series)) { MangaBakaGridCard(series: entry.series) }
                                .buttonStyle(.plain).accessibilityIdentifier("stack-series-\(entry.series.id)")
                        }
                    } else {
                        SeriesList(items: shown, identifier: "stack-series-list") { entry in
                            NavigationLink(value: MangaBakaSeriesRoute(series: entry.series)) {
                                MangaBakaListRow(series: entry.series, posterWidth: posters.width(in: width), note: entry.note, rank: entry.rank)
                            }.buttonStyle(.plain).accessibilityIdentifier("stack-series-\(entry.series.id)")
                        }
                    }
                    if let unavailable = detail?.unavailable, unavailable > 0 {
                        Text(unavailable == 1 ? "1 series in this stack was merged or removed on MangaBaka." : "\(unavailable) series in this stack were merged or removed on MangaBaka.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(18).frame(maxWidth: 1100).frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .background(Theme.background)
        .navigationTitle(current.displayTitle).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu { StackActions(stack: current, saved: isSaved) { saved.toggle(current) } } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Stack options").accessibilityIdentifier("stack-options")
            }
        }
        .refreshable { await load(refresh: true) }
        .task(id: stack.id) { await load(refresh: false) }
        .sensoryFeedback(.selection, trigger: isSaved)
        .accessibilityIdentifier("stack-page")
    }
    private func header(isSaved: Bool, entries: [MangaBakaStackEntry]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            StackCollage(stack: current).aspectRatio(2.1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: SeriesCardStyle.rowCornerRadius, style: .continuous))
            Text(current.displayTitle).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("stack-title")
            HStack(spacing: 6) {
                Text(stackByline(current))
                Text("·"); Text(stackFacts(current)).monospacedDigit()
                if current.saveCount > 0 { Text("·"); Text("\(current.saveCount.formatted()) saves").monospacedDigit() }
            }.font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            if !entries.isEmpty {
                let tracked = entries.filter { account.entries[$0.series.id] != nil }.count
                if tracked > 0 {
                    Label("\(tracked) of \(entries.count) in your MangaBaka library", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium)).foregroundStyle(.mint)
                        .accessibilityIdentifier("stack-library-count")
                }
            }
            HStack(spacing: 6) {
                if current.isFeatured { SeriesTagChip(title: "Featured") }
                if let kind = current.kindLabel { SeriesTagChip(title: kind) }
                if current.isSpoiler { SeriesTagChip(title: "Spoilers") }
            }
            if let description = current.description {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.markdown(description)).font(.subheadline).lineLimit(expanded ? nil : 4)
                        .fixedSize(horizontal: false, vertical: true)
                    if description.count > 220 {
                        Button(expanded ? "Show less" : "Show more") { withAnimation(AppMotion.content(reduceMotion)) { expanded.toggle() } }
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            HStack(spacing: 10) {
                Button { saved.toggle(current) } label: {
                    Label(isSaved ? "Saved" : "Save stack", systemImage: isSaved ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("stack-save")
                Link(destination: current.webURL) {
                    Label("Open on MangaBaka", systemImage: "safari").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).accessibilityIdentifier("stack-open-web")
            }.controlSize(.large)
        }
    }
    /// Descriptions are Markdown without images: links and emphasis show, nothing loads.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
    private func load(refresh: Bool) async {
        loading = true; defer { loading = false }
        do {
            let value = try await account.api.stack(id: stack.id, refresh: refresh)
            guard !Task.isCancelled else { return }
            detail = value; error = nil
            saved.refresh(from: [value.stack])
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            self.error = error.localizedDescription
        }
    }
}

// MARK: Series pages

/// On a series page: the stacks that include it.
struct MangaBakaSeriesStacks: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    let series: MangaBakaSeries
    private var saved = SavedMangaBakaStacks()
    @State private var stacks: [MangaBakaStack] = []
    init(series: MangaBakaSeries) { self.series = series }
    var body: some View {
        let savedIDs = saved.ids
        VStack(alignment: .leading, spacing: 0) {
            if !stacks.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("In stacks").font(.title2.bold())
                    Text("Lists on MangaBaka that include this series").font(.caption).foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 14) {
                            ForEach(stacks) { stack in
                                NavigationLink(value: MangaBakaStackRoute(stack: stack)) {
                                    MangaBakaStackCard(stack: stack, saved: savedIDs.contains(stack.id), width: 196)
                                }.buttonStyle(.plain).accessibilityIdentifier("series-stack-\(stack.id)")
                            }
                        }
                    }
                }.accessibilityElement(children: .contain).accessibilityIdentifier("series-stacks")
            }
        }
        .task(id: "\(series.id)-\(preferences.mangaBakaContent)") {
            // Quietly left out when MangaBaka can't be reached: this row is extra.
            let found = (try? await account.api.stacks(.featured, limit: 12, contentFilter: preferences.mangaBakaContent, containing: series.id).items) ?? []
            guard !Task.isCancelled else { return }
            stacks = found
        }
    }
}
