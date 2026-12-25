import SwiftUI
import AnimeCore

// My Library's one bar, just above the tabs: which part of the library, which
// of its lists, and search. Everything else is behind the sliders button.

/// A status or category in the bar.
struct LibraryBarChoice: Identifiable, Equatable {
    let id: String
    let title: String
    var count: Int? = nil
    let identifier: String
}

/// A button at the end of the choices, such as Local's category editor.
struct LibraryBarAction {
    let title: String
    let symbol: String
    let identifier: String
    let action: () -> Void
}

struct LibraryBar<Above: View>: View {
    @ObservedObject var page: LibraryPageState
    let lists: LibraryLists
    /// What has to be seen now, such as Undo after a change.
    @ViewBuilder let above: () -> Above
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.libraryStyle) private var style
    @FocusState private var focused: Bool
    private var choices: [LibraryBarChoice] { lists.choices }
    private var chosen: String { lists.chosen }

    var body: some View {
        // The iPhone's lists are on the page itself.
        if style == .wall { bar } else { VStack(spacing: 0) { above() }.padding(.vertical, 6) }
    }
    private var bar: some View {
        VStack(alignment: .leading, spacing: 10) {
            above()
            if page.searching && !choices.isEmpty { search.transition(.opacity) } else { row.transition(.opacity) }
        }
        .frame(maxWidth: 900).frame(maxWidth: .infinity)
        .padding(.top, 9).padding(.bottom, 9)
        .background { LibraryBarGround() }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(AppMotion.catalogSwitch(reduceMotion), value: page.searching)
        .accessibilityElement(children: .contain).accessibilityIdentifier("library-bar")
    }

    // MARK: Lists

    private var row: some View {
        HStack(spacing: 0) {
            LibrarySectionMenu().padding(.leading, 16)
            // An account that isn't connected yet has no lists, and nothing to search.
            if choices.isEmpty { Spacer(minLength: 0) } else {
                words
                Button { page.searching = true } label: { SpotlightRound(symbol: "magnifyingglass", size: 45) }
                    .buttonStyle(.plain).padding(.trailing, 14)
                    .accessibilityLabel("Search this list").accessibilityIdentifier("library-search-open")
            }
        }
    }
    private var words: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(choices) { choice in word(choice).id(choice.id) }
                    if let action = lists.action {
                        Button(action: action.action) {
                            Label(action.title, systemImage: action.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1).fixedSize()
                                .padding(.horizontal, 9).frame(minHeight: 45).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier(action.identifier)
                    }
                }.padding(.leading, 8).padding(.trailing, 22)
            }
            // Runs out softly on both sides, so it reads as something that scrolls.
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 10)
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 26)
                }
            }
            .onAppear { proxy.scrollTo(chosen, anchor: .center) }
            .onChange(of: chosen) { _, id in withAnimation(AppMotion.page(reduceMotion)) { proxy.scrollTo(id, anchor: .center) } }
        }
    }
    private func word(_ choice: LibraryBarChoice) -> some View {
        let selected = choice.id == chosen
        return Button { lists.choose(choice.id) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(choice.title).narrowText(20, relativeTo: .body)
                if let count = choice.count { Text(count, format: .number.grouping(.never)).narrowText(14, weight: .semibold, relativeTo: .footnote).opacity(selected ? 0.72 : 0.9) }
            }
            .lineLimit(1).fixedSize().foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.52))
            .padding(.horizontal, 9).frame(minHeight: 45).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title).accessibilityValue(choice.count.map { "\($0)" } ?? "")
        .accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier(choice.identifier)
    }

    // MARK: Search

    private var prompt: String {
        if let searchPrompt = lists.searchPrompt { return searchPrompt }
        return choices.first { $0.id == chosen }.map { "Search in \($0.title)" } ?? "Search"
    }
    private var search: some View {
        HStack(spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(prompt, text: $page.query).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.search).focused($focused).onSubmit { focused = false }.accessibilityIdentifier(lists.searchIdentifier)
                if !page.query.isEmpty {
                    Button { page.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 32, height: 44).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Clear library search")
                }
            }.padding(.leading, 15).padding(.trailing, 7).frame(minHeight: 45).background(Spotlight.panel, in: Capsule())
            Button("Cancel") { focused = false; page.endSearch() }.font(.body.weight(.semibold)).foregroundStyle(Theme.accent)
                .frame(minHeight: 45).padding(.horizontal, 6).accessibilityIdentifier("library-search-cancel")
        }.padding(.leading, 16).padding(.trailing, 10)
            .onAppear { if page.query.isEmpty { focused = true } }
    }
}

/// The page's color under the bar and the tabs, fading into the covers above.
struct LibraryBarGround: View {
    var body: some View {
        Theme.background.ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) {
                LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom).frame(height: 24).offset(y: -24)
            }
            // A tap beside the words never opens the cover underneath.
            .contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true)
    }
}

/// The part of the library being shown. Opens the others with how much each holds.
struct LibrarySectionMenu: View {
    @EnvironmentObject private var anime: AppStore
    @EnvironmentObject private var books: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @AppStorage(LibrarySection.storageKey) private var mode = LibrarySection.all.rawValue
    private var section: LibrarySection { LibrarySection(rawValue: mode) ?? .all }
    var body: some View {
        Menu {
            ForEach(LibrarySection.allCases) { value in
                Button { mode = value.rawValue } label: {
                    Text(value.title)
                    if let count = count(value) { Text(count == 1 ? "1 title" : "\(count) titles") }
                    if value == section { Image(systemName: "checkmark") }
                }
                .accessibilityLabel(value == .saved ? "Local, saved on this device" : value.title)
                .accessibilityIdentifier("library-section-" + value.rawValue)
            }
        } label: {
            HStack(spacing: 8) {
                Text(section.shortTitle).lineLimit(1)
                Image(systemName: "chevron.up").font(.caption.weight(.heavy)).accessibilityHidden(true)
            }.font(.callout.weight(.semibold)).foregroundStyle(Theme.onAccent).fixedSize()
                .padding(.horizontal, 15).frame(minHeight: 45).background(Theme.accent, in: Capsule()).contentShape(Capsule())
        }
        .menuOrder(.fixed).buttonStyle(.plain)
        .accessibilityLabel("Library section").accessibilityValue(section.title).accessibilityIdentifier("library-section")
    }
    private var animeCount: Int? { anime.isSignedIn ? anime.visibleEntries.count : nil }
    private var bookCount: Int? { books.connected ? books.readingList?.entries.count ?? (books.library.isEmpty ? nil : books.library.count) : nil }
    private func count(_ section: LibrarySection) -> Int? {
        switch section {
        case .all: return animeCount == nil && bookCount == nil ? nil : (animeCount ?? 0) + (bookCount ?? 0)
        case .anime: return animeCount
        case .written: return bookCount
        case .saved: return reading.loading ? nil : reading.libraryEntries(showMature: anime.mangaBakaContent.allowsMatureSources).count
        }
    }
}
