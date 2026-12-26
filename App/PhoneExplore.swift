import SwiftUI
import UIKit
import AnimeCore

/// The iPhone has calmer pages of its own for Explore, My Library and Sources.
/// iPad has the ones with room for more. Settings can turn either on for either device.
enum PhoneDesign {
    static let onTablet: Bool = { UIDevice.current.userInterfaceIdiom == .pad }()
    /// Changes only in `refresh`, so a page never mixes the two.
    private(set) static var isOn = saved == .phone
    private static var saved: DeviceView { DeviceView(saved: UserDefaults.standard.string(forKey: DeviceView.storageKey), isTablet: onTablet) }
    /// iPad's pages on an iPad, with room for a sidebar and side-by-side pages.
    static var wide: Bool { onTablet && !isOn }
    /// The iPhone's pages on an iPad, which then lays out like one large iPhone.
    static var enlarged: Bool { onTablet && isOn }
    /// Takes up the view chosen in Settings. True when it changed.
    @MainActor static func refresh() -> Bool {
        let next = saved == .phone
        guard next != isOn else { return false }
        isOn = next; return true
    }
    /// My Library has its own choice.
    static var libraryShelves: Bool { shelves(UserDefaults.standard.string(forKey: LibraryLook.storageKey)) }
    /// So has Explore's Manga & Novels page.
    static var phoneReading: Bool { phoneReading(UserDefaults.standard.string(forKey: ReadingPageLook.storageKey)) }
    static func phoneReading(_ look: String?) -> Bool { ReadingPageLook(saved: look).shown(in: isOn ? .phone : .tablet) == .phone }
    static func shelves(_ look: String?) -> Bool { LibraryLook(saved: look).usesShelves(in: isOn ? .phone : .tablet) }
}
private struct EnlargedPhoneView: ViewModifier {
    let applies: Bool
    func body(content: Content) -> some View {
        if applies { content.environment(\.horizontalSizeClass, .compact) } else { content }
    }
}
extension View {
    /// iPad then puts its tabs at the bottom and uses the iPhone's sizes.
    func enlargedPhoneView() -> some View { modifier(EnlargedPhoneView(applies: PhoneDesign.enlarged)) }
    /// One of the iPhone's pages, in the iPhone's sizes wherever it is.
    func phoneSizes() -> some View { modifier(EnlargedPhoneView(applies: PhoneDesign.onTablet)) }
}
extension ExploreSurface {
    /// Where Explore's anime page and its manga page keep their rows on this device.
    @MainActor static var animePage: Self { PhoneDesign.isOn ? .phoneAnime : .anime }
    @MainActor static var readingPage: Self { PhoneDesign.phoneReading ? .phoneReading : .reading }
    /// The iPhone's pages used to share iPad's arrangement: what was added or
    /// hidden there comes along once.
    @MainActor static func startPages() {
        if PhoneDesign.isOn { copyShared(to: .phoneAnime) }
        startReadingPage()
    }
    @MainActor static func startReadingPage() {
        let defaults = UserDefaults.standard
        guard PhoneDesign.phoneReading else {
            // iPad's manga page had its feeds in a row of links and as rows. They
            // are inside For you since build 248; the ones made before go there once.
            let flag = "explore.reading.feedsInForYou.v1"
            let feeds = DiscoveryFeeds(saved: defaults.string(forKey: DiscoveryFeeds.storageKey) ?? "").arranged.map(\.id)
            guard !defaults.bool(forKey: flag), !feeds.isEmpty else { return }
            var value = ExplorePreferences(surface: .reading, saved: defaults.string(forKey: Self.reading.storageKey) ?? "")
            value.gatherFeeds(feeds)
            defaults.set(value.saved, forKey: Self.reading.storageKey); defaults.set(true, forKey: flag)
            return
        }
        copyShared(to: .phoneReading)
    }
    private static func copyShared(to surface: ExploreSurface) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: surface.storageKey) == nil, let saved = defaults.string(forKey: surface.shared.storageKey), !saved.isEmpty else { return }
        if let value = ExplorePreferences.phone(surface, from: ExplorePreferences(surface: surface.shared, saved: saved)) { defaults.set(value.saved, forKey: surface.storageKey) }
    }
}

// MARK: The header

/// Anime, and Manga & Novels, in Explore's header. The one on screen is
/// bright, with a line under it.
struct PhoneExploreTabs: View {
    let written: Bool
    let change: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            words(18, spacing: 20)
            words(17, spacing: 16)
            words(15, spacing: 12)
            words(15, spacing: 12, reading: "Manga")
        }.accessibilityElement(children: .contain).accessibilityIdentifier("explore-media-switch")
    }
    private func words(_ size: CGFloat, spacing: CGFloat, reading: String = "Manga & Novels") -> some View {
        HStack(spacing: spacing) {
            word("Anime", size: size, selected: !written).accessibilityIdentifier("explore-media-anime")
            word(reading, size: size, selected: written).accessibilityLabel("Manga & Novels").accessibilityIdentifier("explore-media-written")
        }
    }
    private func word(_ title: String, size: CGFloat, selected: Bool) -> some View {
        Button { if !selected { change() } } label: {
            Text(title).font(.system(size: size, weight: .bold)).foregroundStyle(.primary.opacity(selected ? 1 : 0.72)).lineLimit(1).fixedSize()
                .frame(minHeight: 44)
                .overlay(alignment: .bottom) { if selected { Capsule().fill(Theme.accent).frame(height: 3).padding(.bottom, 6) } }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected, .isHeader] : [])
    }
}

// MARK: The top of a page

/// One of the tiles a page opens with.
struct PhoneKind: Identifiable {
    let id: String
    let title: String
    let detail: String
    let tint: Color
    /// Colors that stay calm under white words, for tiles and stacks.
    static let tints = [Color(red: 0.09, green: 0.25, blue: 0.25), Color(red: 0.15, green: 0.19, blue: 0.42), Color(red: 0.35, green: 0.13, blue: 0.19),
                        Color(red: 0.33, green: 0.23, blue: 0.09), Color(red: 0.09, green: 0.25, blue: 0.42), Color(red: 0.29, green: 0.12, blue: 0.36)]
    static let ground = Color(red: 0.157, green: 0.161, blue: 0.188)
}

/// The page's question over its tiles, two across.
struct PhoneGreeting<Route: Hashable>: View {
    let question: String
    let kinds: [PhoneKind]
    let covers: [String: HomeArtwork]
    let identifier: String
    let route: (PhoneKind) -> Route
    var body: some View {
        VStack(spacing: 18) {
            PhoneQuestion(text: question)
            PhoneKindGrid(kinds: kinds, covers: covers, identifier: identifier, route: route)
        }.padding(.horizontal, Spotlight.margin)
    }
}
struct PhoneQuestion: View {
    let text: String
    var body: some View {
        Text(text).wideText(28, relativeTo: .title).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
    }
}
struct PhoneKindGrid<Route: Hashable>: View {
    let kinds: [PhoneKind]
    let covers: [String: HomeArtwork]
    let identifier: String
    let route: (PhoneKind) -> Route
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
            ForEach(kinds) { kind in
                NavigationLink(value: route(kind)) { PhoneKindTile(kind: kind, cover: covers[kind.id]) }.buttonStyle(.plain)
                    .accessibilityLabel(kind.title + ", " + kind.detail)
                    .accessibilityIdentifier(identifier + kind.id)
            }
        }
    }
}
struct PhoneKindTile: View {
    let kind: PhoneKind
    let cover: HomeArtwork?
    /// One of three across.
    var small = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: small ? 16 : 18, style: .continuous)
        VStack(alignment: .leading, spacing: 2) {
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Text(kind.title).font(.headline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                if !small { Image(systemName: "chevron.right").font(.footnote.weight(.bold)) }
            }
            Text(kind.detail).font(.footnote).foregroundStyle(.white.opacity(0.86)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        .padding(.horizontal, small ? 11 : 14).padding(.vertical, small ? 10 : 13).frame(maxWidth: .infinity, minHeight: small ? 92 : 112, alignment: .bottomLeading)
        .background {
            LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.62), location: 1)], startPoint: .top, endPoint: .bottom)
        }
        .background(alignment: .trailing) {
            if let cover {
                HomeCover(artwork: cover, width: small ? 60 : 86, cornerRadius: small ? 8 : 10).rotationEffect(.degrees(12)).offset(x: small ? 16 : 14, y: small ? -8 : 0).transition(.opacity)
            }
        }
        .background { LinearGradient(colors: [PhoneKind.ground, kind.tint], startPoint: .topLeading, endPoint: .trailing) }
        .clipShape(shape).contentShape(shape)
    }
}

/// A picture for each tile: a title of that kind the page has already, or the
/// most popular one there is.
@MainActor final class PhoneKindCovers: ObservableObject {
    @Published private(set) var covers: [String: HomeArtwork] = [:]
    private var key = ""
    /// `known` wins; `find` is only asked for a tile that would stay empty.
    func fill(_ ids: [String], key: String, known: [String: HomeArtwork], find: @escaping @MainActor (String) async -> HomeArtwork?) async {
        if self.key != key { self.key = key; covers = [:] }
        // A tile keeps its picture while the page is open.
        for id in ids where covers[id] == nil { if let cover = known[id] { covers[id] = cover } }
        for id in ids where covers[id] == nil {
            let cover = await find(id)
            guard !Task.isCancelled, self.key == key else { return }
            if let cover, covers[id] == nil { covers[id] = cover }
        }
    }
}

// MARK: Genres

struct PhoneGenre: Identifiable {
    let id: String
    let title: String
}
/// Every genre behind one card, and the ones people look for most beside it.
struct PhoneGenres<All: View, Route: Hashable>: View {
    let detail: String
    let genres: [PhoneGenre]
    let identifier: String
    @ViewBuilder let all: () -> All
    let route: (String) -> Route
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageLink { all() } label: {
                HStack(spacing: 14) {
                    Image(systemName: "tag.fill").font(.title3).foregroundStyle(Theme.accent).frame(width: 30).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Explore genres & tags").font(.headline)
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }.padding(.horizontal, 16).padding(.vertical, 14).frame(minHeight: 72)
                    .background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous)).contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityIdentifier("explore-all-tags")
            if !genres.isEmpty {
                HomeShelf(spacing: 8) {
                    ForEach(genres) { genre in
                        NavigationLink(value: route(genre.id)) { SpotlightChip(title: genre.title) }.buttonStyle(.plain).accessibilityIdentifier(identifier + genre.id)
                    }
                }
            }
        }.padding(.horizontal, Spotlight.margin).accessibilityElement(children: .contain).accessibilityIdentifier("explore-genres")
    }
}

/// Every anime genre on a page of its own.
struct PhoneAnimeGenresPage: View {
    var body: some View {
        ScrollView { AnimeGenreWords().padding(Spotlight.margin).frame(maxWidth: .infinity, alignment: .leading) }
            .background(Theme.background.ignoresSafeArea()).navigationTitle("Anime genres").navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar).accessibilityIdentifier("explore-anime-genres-page")
    }
}

// MARK: The end of a page

/// One row of the card that ends a page.
struct PhoneFootRow: View {
    let title: String
    var value: String? = nil
    var body: some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
        }.padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
    }
}
/// The end of Manga & Novels: two settings, and who the catalog is from.
struct PhoneReadingFoot: View {
    let customize: () -> Void
    @State private var credits = false
    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                Button(action: customize) { PhoneFootRow(title: "Customize this page") }.buttonStyle(.plain)
                    .accessibilityLabel("Customize Explore").accessibilityIdentifier("explore-customize-page")
                Rectangle().fill(Spotlight.line).frame(height: 1).padding(.leading, 16).accessibilityHidden(true)
                MangaBakaContentButton(title: "Content ratings", row: true)
            }.background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button { credits = true } label: {
                Text("Catalog from MangaBaka, CC BY-NC-SA 4.0 · Credits").font(.footnote).foregroundStyle(.secondary).minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("explore-credits")
        }
        .sheet(isPresented: $credits) {
            AppNavigationStack {
                Form { Section { MangaBakaAttribution(large: true).padding(.vertical, 6) }.listRowBackground(Theme.surface) }
                    .scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
                    .navigationTitle("Credits").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { credits = false }.accessibilityIdentifier("explore-credits-done") } }
            }.presentationDetents([.medium, .large])
        }
    }
}
