import SwiftUI
import AnimeCore

// My Library on iPhone: every list is a shelf of covers with a page behind it.
// iPad keeps the wall of covers and its bar.

/// How a part of My Library is laid out.
enum LibraryStyle {
    /// Covers from edge to edge, with the lists in a bar below. iPad.
    case wall
    /// One shelf for each list. iPhone.
    case shelves
    /// One list on a page of its own, opened from a shelf. iPhone.
    case list
}
private struct LibraryStyleKey: EnvironmentKey { static let defaultValue = LibraryStyle.wall }
extension EnvironmentValues {
    var libraryStyle: LibraryStyle {
        get { self[LibraryStyleKey.self] }
        set { self[LibraryStyleKey.self] = newValue }
    }
}

/// The lists of one part of the library, and how it is searched.
struct LibraryLists {
    let choices: [LibraryBarChoice]
    let chosen: String
    let choose: (String) -> Void
    /// Such as Local's category editor.
    var action: LibraryBarAction? = nil
    let searchIdentifier: String
    /// Local searches what is saved, so its field says so.
    var searchPrompt: String? = nil
    var title: String { choices.first { $0.id == chosen }?.title ?? "My Library" }
}

/// One list, opened from its shelf.
struct PhoneLibraryList: View {
    let section: LibrarySection
    @StateObject private var page: LibraryPageState
    init(section: LibrarySection, list: String, query: String = "") {
        self.section = section
        _page = StateObject(wrappedValue: LibraryPageState(section: section, list: list, query: query))
    }
    var body: some View { LibrarySections(page: page, fixed: section).environment(\.libraryStyle, .list) }
}

// MARK: The page

/// "My Library" in large type with its two buttons. It stays while the page scrolls.
struct PhoneLibraryHeader: View {
    var refreshing = false
    let selecting: LibrarySelecting?
    let options: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            PageCloseButton()
            Text("My Library").font(.system(size: 34, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 4)
            if refreshing { ProgressView().frame(width: 32, height: 44).accessibilityLabel("Refreshing") }
            if let selecting {
                Button(action: selecting.action) {
                    Text(selecting.title).font(.callout.weight(.semibold)).lineLimit(1).fixedSize().padding(.horizontal, 16).frame(minHeight: 44)
                        .background(Theme.surface, in: Capsule()).contentShape(Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("saved-series-select")
            }
            Button(action: options) {
                Image(systemName: "slider.horizontal.3").font(.system(size: 18, weight: .medium)).frame(width: 44, height: 44).background(Theme.surface, in: Circle()).contentShape(Circle())
            }.buttonStyle(.plain).accessibilityLabel("Library options").accessibilityIdentifier("library-controls")
            AccountSwitcherButton().background(Theme.surface, in: Circle())
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, Spotlight.margin).padding(.top, 6).padding(.bottom, 8)
        .background { Theme.background.ignoresSafeArea(edges: .top).contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true) }
        .accessibilityElement(children: .contain)
    }
}

/// The search field and the four parts of the library, above its shelves.
struct PhoneLibraryTop: View {
    @ObservedObject var page: LibraryPageState
    let lists: LibraryLists
    @AppStorage(LibrarySection.storageKey) private var mode = LibrarySection.all.rawValue
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 12) {
            if !lists.choices.isEmpty {
                HStack(spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                        TextField("Search your library", text: $page.query).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.search).focused($focused).onSubmit { focused = false }.accessibilityIdentifier(lists.searchIdentifier)
                        if !page.query.isEmpty {
                            Button { page.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 32, height: 44).contentShape(Rectangle()) }
                                .buttonStyle(.plain).accessibilityLabel("Clear library search")
                        }
                    }.padding(.leading, 14).padding(.trailing, 6).frame(minHeight: 44).background(Color.primary.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if focused || !page.query.isEmpty {
                        Button("Cancel") { focused = false; page.endSearch() }.foregroundStyle(Theme.accent).frame(minHeight: 44).padding(.leading, 8)
                            .accessibilityIdentifier("library-search-cancel").transition(.opacity)
                    }
                }.animation(.easeOut(duration: 0.18), value: focused)
            }
            Picker("Library section", selection: $mode) {
                ForEach(LibrarySection.allCases) { Text($0 == .written ? "Reading" : $0.title).tag($0.rawValue) }
            }.pickerStyle(.segmented).controlSize(.large).accessibilityIdentifier("library-section")
        }.padding(.horizontal, Spotlight.margin).padding(.top, 4)
    }
}

// MARK: Shelves

struct LibraryShelf<Item: Identifiable>: Identifiable {
    let id: String
    let title: String
    let items: [Item]
    let identifier: String
}

/// The lists as rows of covers. The first one, usually what is being watched
/// or read, is larger than the rest.
struct LibraryShelves<Item: Identifiable, Tile: View>: View {
    let shelves: [LibraryShelf<Item>]
    let section: LibrarySection
    /// The page with every list together, after the last shelf.
    var everything: LibraryBarChoice? = nil
    /// One title and the size its cover gets.
    @ViewBuilder let tile: (Item, CoverWallPlace) -> Tile
    /// More are behind "See all".
    private static var limit: Int { 24 }
    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(Array(shelves.enumerated()), id: \.element.id) { index, shelf in
                let width: CGFloat = index == 0 ? 150 : 112
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(shelf.title).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 12)
                        PageLink { PhoneLibraryList(section: section, list: shelf.id) } label: {
                            Text("See all \(shelf.items.count)").foregroundStyle(Theme.accent).lineLimit(1).fixedSize().frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("See all, " + shelf.title).accessibilityValue("\(shelf.items.count)").accessibilityIdentifier(shelf.identifier)
                    }.padding(.horizontal, Spotlight.margin)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(shelf.items.prefix(Self.limit)) { tile($0, CoverWallPlace(width: width, height: (width * 1.45).rounded(), look: .shelf)) }
                        }.scrollTargetLayout()
                    }.contentMargins(.horizontal, Spotlight.margin, for: .scrollContent).scrollTargetBehavior(.viewAligned)
                }.accessibilityElement(children: .contain).accessibilityIdentifier("library-shelf-" + shelf.id)
            }
            if let everything {
                PageLink { PhoneLibraryList(section: section, list: everything.id) } label: {
                    HStack(spacing: 8) {
                        Text(everything.title)
                        Spacer(minLength: 8)
                        if let count = everything.count { Text(count, format: .number).foregroundStyle(.secondary) }
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }.padding(.horizontal, 16).frame(minHeight: 52).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(everything.title).accessibilityValue(everything.count.map { "\($0)" } ?? "").accessibilityIdentifier(everything.identifier)
                    .padding(.horizontal, Spotlight.margin)
            }
        }.padding(.top, 14).accessibilityElement(children: .contain).accessibilityIdentifier("library-shelves")
    }
}

extension LibraryLists {
    /// The lists that hold something, the one the library opens on first.
    func shelves<Item: Identifiable>(first: String, except everything: String = "all", items: (String) -> [Item]) -> [LibraryShelf<Item>] {
        let ordered = choices.filter { $0.id == first } + choices.filter { $0.id != first && $0.id != everything }
        return ordered.compactMap { choice in
            let values = items(choice.id)
            return values.isEmpty ? nil : LibraryShelf(id: choice.id, title: choice.title, items: values, identifier: choice.identifier)
        }
    }
}

// MARK: Local

/// The last chapter read, one tap away, and the history behind it.
struct PhoneContinueReading: View {
    let record: MangaReadingRecord
    private var position: MangaReadingPosition? { record.lastChapterURL.flatMap { record.position(for: $0) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Continue").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                NavigationLink(value: MangaReadingDestination.history) { Text("History").foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Reading history").accessibilityIdentifier("saved-continue-history")
            }
            NavigationLink(value: MangaTitleRoute(title: record.title, resume: true)) {
                HStack(spacing: 14) {
                    MangaCover(title: record.title, width: 46).frame(width: 46, height: 66).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.title.manga.title).font(.callout.weight(.semibold)).lineLimit(1)
                        if let position { Text(CoverCaption.place(position)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "play.fill").font(.title3).foregroundStyle(Theme.accent).padding(.trailing, 6).accessibilityHidden(true)
                }.padding(10).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Continues reading").accessibilityIdentifier("saved-continue-0")
        }.padding(.horizontal, Spotlight.margin).padding(.top, 14).accessibilityElement(children: .contain).accessibilityIdentifier("saved-continue")
    }
}

/// Local's lists that come from how far each series was read.
enum PhoneLocalList: String, CaseIterable {
    case reading, unread, finished
    var title: String { switch self { case .reading: return "Reading now"; case .unread: return "Not started"; case .finished: return "Finished" } }
    static func of(_ entry: MangaLibraryEntry) -> Self {
        if CoverCaption.saved(entry.primary)?.tone == .caughtUp { return .finished }
        return entry.lastReadAt == nil ? .unread : .reading
    }
}
