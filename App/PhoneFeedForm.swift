import SwiftUI
import AnimeCore

/// Making or changing a feed on iPhone, on one page: what it finds stays on
/// top while genres, format and the rest are picked under it.
struct PhoneFeedForm: View {
    let isNew: Bool
    let full: Bool
    @Binding var draft: DiscoveryFeed
    @Binding var home: Bool
    @Binding var explore: Bool
    let preview: [MangaBakaSeries]
    let total: Int?
    let loading: Bool
    let error: String?
    let retry: () -> Void
    let duplicate: () -> Void
    let delete: () -> Void
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    @FocusState private var naming: Bool
    /// The page of genres and tags, or the one of filters.
    @State private var step: Step?
    private enum Step: String, Hashable, Identifiable { case genres, filters; var id: Self { self } }
    private static let statuses = ["releasing", "completed", "hiatus", "cancelled", "upcoming"]
    private var query: MangaBakaQuery { draft.query.query }
    private var queryBinding: Binding<MangaBakaQuery> {
        Binding(get: { draft.query.query }, set: { new in change { $0 = new } })
    }
    private func change(_ edit: (inout MangaBakaQuery) -> Void) {
        var value = query
        edit(&value)
        // MangaBaka's own lists can't be narrowed down.
        if value.shelf.isCurated && (value.format != nil || value.status != nil || value.hasFacets) { value.shelf = .popular }
        withAnimation(AppMotion.content(reduceMotion)) { draft.query = DiscoveryFeedQuery(value) }
    }

    var body: some View {
        VStack(spacing: 0) {
            found.padding(.horizontal, Spotlight.margin).padding(.vertical, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if full { fullNotice }
                    genres
                    formats
                    choices
                    name
                    look
                    places
                    if !isNew { manage }
                }.padding(.horizontal, Spotlight.margin).padding(.top, 14).padding(.bottom, 40).frame(maxWidth: .infinity, alignment: .leading)
            }.scrollDismissesKeyboard(.interactively).accessibilityIdentifier("discovery-feed-form")
        }
        .background(Theme.background.ignoresSafeArea()).environment(\.panelFill, Spotlight.panel)
        .task { await account.loadTaxonomy() }
        .navigationDestination(item: $step) { step in
            switch step {
            case .genres: MangaBakaTaxonomyView(selection: queryBinding)
            case .filters: MangaBakaFilterSheet(query: queryBinding, embedded: true)
            }
        }
    }

    // MARK: What it finds

    private var count: String {
        if loading { return "Finding series…" }
        if let error { return error }
        if preview.isEmpty { return "Nothing matches" }
        guard let total, total >= preview.count else { return "Live results" }
        return total == 1 ? "1 series found" : "\(total.formatted()) series found"
    }
    /// What was found, without the person's own series when those stay out.
    private var covers: [MangaBakaSeries] {
        guard draft.excludeLibrary else { return preview }
        let library = DiscoveryFeedLibrary.make(account: account, reading: reading, links: links)
        return preview.filter { !library.contains($0) }
    }
    private var found: some View {
        let covers = self.covers
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                DiscoveryFeedIcon(feed: draft, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(draft.name.isEmpty ? draft.query.suggestedName : draft.name).font(.headline).lineLimit(1)
                    Text(count).font(.footnote).foregroundStyle(error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).lineLimit(2).monospacedDigit()
                }
                Spacer(minLength: 0)
                if loading { ProgressView().controlSize(.small) }
            }
            // The keyboard and very large text need the space more.
            if !naming && !textSize.isAccessibilitySize {
                Group {
                    if !covers.isEmpty || loading {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 9) {
                                if covers.isEmpty { ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)).frame(width: 74, height: 107) } }
                                else { ForEach(covers) { MangaBakaCover(series: $0, width: 74, cornerRadius: 9) } }
                            }
                        }.contentMargins(.horizontal, 14, for: .scrollContent).padding(.horizontal, -14).opacity(loading ? 0.5 : 1)
                    } else if error != nil {
                        Button(action: retry) { SpotlightChip(title: "Try again", symbol: "arrow.clockwise") }.buttonStyle(SheetTap(.plain))
                    } else {
                        Text(preview.isEmpty ? "No series has everything picked below. Take something out to find more." : "Everything at the top is in your library already.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }.frame(maxWidth: .infinity).frame(height: 108)
            }
        }.padding(14).background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .animation(AppMotion.content(reduceMotion), value: naming)
            .animation(AppMotion.content(reduceMotion), value: covers.map(\.id))
            .accessibilityElement(children: .combine).accessibilityIdentifier("discovery-feed-preview")
    }
    private var fullNotice: some View {
        Label("You have \(DiscoveryFeeds.limit) feeds, the most AniNext keeps. Delete one to save this one.", systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityIdentifier("discovery-feed-full")
    }

    // MARK: What is in it

    private func chip(_ title: String, selected: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { SpotlightChip(title: title, selected: selected) }.buttonStyle(SheetTap(.plain))
            .accessibilityAddTraits(selected ? .isSelected : []).accessibilityIdentifier(identifier)
    }
    /// Something picked on another page; a tap takes it out again.
    private func picked(_ title: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) { SpotlightChip(title: title, symbol: "xmark", selected: true) }.buttonStyle(SheetTap(.plain)).accessibilityLabel("Remove " + title)
    }
    private var genres: some View {
        let query = self.query
        let popular = ReadingFormatsAndGenres.popular(account.catalogGenres, limit: 9)
        let others = query.genres.filter { genre in !popular.contains { $0.value == genre.value } }
        return VStack(alignment: .leading, spacing: 12) {
            heading("Genres")
            MangaBakaFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(popular) { genre in
                    let selected = query.genres.contains { $0.value == genre.value }
                    chip(genre.label, selected: selected, identifier: "discovery-feed-genre-" + genre.value) {
                        change { if selected { $0.genres.removeAll { $0.value == genre.value } } else { $0.genres.append(genre) } }
                    }
                }
                ForEach(others) { genre in picked(genre.label) { change { $0.genres.removeAll { $0.value == genre.value } } } }
                ForEach(query.tags, id: \.self) { tag in picked(tag.label) { change { $0.tags.removeAll { $0 == tag } } } }
                ForEach(query.excludedTags, id: \.self) { tag in picked("Not " + tag.label) { change { $0.excludedTags.removeAll { $0 == tag } } } }
                if let publisher = query.publisher { picked(publisher.name) { change { $0.publisher = nil } } }
                if !query.text.isEmpty { picked("“\(query.text)”") { change { $0.text = "" } } }
            }
            if popular.isEmpty {
                if let error = account.taxonomyError { NoticeView(message: error) { Task { await account.loadTaxonomy(refresh: true) } } }
                else { ProgressView("Loading genres…").font(.subheadline) }
            }
            card {
                Button { step = .genres } label: { PhoneFootRow(title: "All genres and tags") }.buttonStyle(SheetTap(.plain))
                    .accessibilityIdentifier("discovery-feed-all-genres")
                line
                Button { step = .filters } label: { PhoneFootRow(title: "More filters") }.buttonStyle(SheetTap(.plain))
                    .accessibilityIdentifier("discovery-feed-filters")
            }
        }
    }
    private var formats: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Format")
            MangaBakaFlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(MangaBakaFormat.allCases, id: \.self) { format in
                    let selected = query.format == format
                    chip(format.label, selected: selected, identifier: "discovery-feed-format-" + format.rawValue) { change { $0.format = selected ? nil : format } }
                }
            }
        }
    }
    private var choices: some View {
        card {
            Menu {
                ForEach(MangaBakaShelf.allCases.filter { $0 != .recommended }, id: \.self) { shelf in
                    Button { change { $0.shelf = shelf } } label: { if query.shelf == shelf { Label(shelf.label, systemImage: "checkmark") } else { Text(shelf.label) } }
                        .disabled(shelf.isCurated && (query.format != nil || query.status != nil || query.hasFacets))
                }
            } label: { PhoneFootRow(title: "Order", value: draft.query.sortLabel) }.buttonStyle(.plain).disabled(!draft.query.text.isEmpty).accessibilityIdentifier("discovery-feed-order")
            line
            Menu {
                Picker("Status", selection: Binding(get: { query.status }, set: { value in change { $0.status = value } })) {
                    Text("Any").tag(String?.none)
                    ForEach(Self.statuses, id: \.self) { Text(PublicationStatus(name: $0).label).tag(Optional($0)) }
                }
            } label: { PhoneFootRow(title: "Status", value: query.status.map { PublicationStatus(name: $0).label } ?? "Any") }.buttonStyle(.plain).accessibilityIdentifier("discovery-feed-status")
            line
            toggle("Leave out my library", isOn: $draft.excludeLibrary, identifier: "discovery-feed-exclude-library")
        }
    }

    // MARK: Its name and place

    private var name: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Name")
            card {
                HStack(spacing: 8) {
                    TextField(draft.query.suggestedName, text: $draft.name).textInputAutocapitalization(.words).submitLabel(.done).focused($naming)
                        .frame(minHeight: 52).staysAboveKeyboard(naming, text: draft.name).accessibilityIdentifier("discovery-feed-name")
                        .onChange(of: draft.name) { _, value in
                            if value.count > DiscoveryFeed.nameLimit { draft.name = String(value.prefix(DiscoveryFeed.nameLimit)) }
                        }
                    if !draft.name.isEmpty {
                        Button { draft.name = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary).frame(width: 44, height: 44) }
                            .buttonStyle(SheetTap(.plain)).accessibilityLabel("Clear name")
                    }
                }.padding(.leading, 16).padding(.trailing, draft.name.isEmpty ? 16 : 4)
            }
        }
    }
    private var look: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Color and icon")
            row {
                ForEach(DiscoveryFeedAccent.allCases) { accent in
                    Button { draft.accent = accent } label: {
                        Circle().fill(accent.color).frame(width: 36, height: 36)
                            .overlay { if draft.accent == accent { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                            .padding(4).overlay(Circle().stroke(draft.accent == accent ? accent.color : .clear, lineWidth: 2))
                    }.buttonStyle(SheetTap(.plain)).accessibilityLabel(accent.title).accessibilityAddTraits(draft.accent == accent ? .isSelected : [])
                }
            }
            row {
                ForEach(DiscoveryFeed.symbols, id: \.self) { symbol in
                    let selected = draft.symbol == symbol
                    Button { draft.symbol = symbol } label: {
                        Image(systemName: symbol).font(.title3).frame(width: 48, height: 48).foregroundStyle(selected ? Color.white : Color.primary)
                            .background(selected ? draft.accent.color : Spotlight.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }.buttonStyle(SheetTap(.plain)).accessibilityLabel(symbol.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
    private var places: some View {
        VStack(alignment: .leading, spacing: 12) {
            heading("Where it shows")
            card {
                toggle("Explore", isOn: $explore, identifier: "discovery-feed-pin-explore")
                line
                toggle("Home", isOn: $home, identifier: "discovery-feed-pin-home")
                if home {
                    line
                    Menu {
                        Picker("Look on Home", selection: $draft.style) { ForEach(DiscoveryFeedStyle.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
                    } label: { PhoneFootRow(title: "Look on Home", value: draft.style.title) }.buttonStyle(.plain).accessibilityIdentifier("discovery-feed-style")
                }
            }
            Text(explore || home ? "On Explore the feed is a button in For you." : "The feed is kept in All feeds: hold + in For you.").font(.footnote).foregroundStyle(.secondary)
        }.animation(AppMotion.content(reduceMotion), value: home)
    }
    private var manage: some View {
        card {
            Button(action: duplicate) { action("Copy this feed", symbol: "plus.square.on.square") }.buttonStyle(SheetTap(.plain))
                .disabled(DiscoveryFeeds(saved: savedFeeds).isFull).accessibilityIdentifier("discovery-feed-duplicate")
            line
            Button(action: delete) { action("Delete feed", symbol: "trash").foregroundStyle(.red) }.buttonStyle(SheetTap(.plain)).accessibilityIdentifier("discovery-feed-delete")
        }
    }

    // MARK: Pieces

    private func heading(_ title: String) -> some View { Text(title).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader) }
    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content).background(Spotlight.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private var line: some View { Rectangle().fill(Spotlight.line).frame(height: 1).padding(.leading, 16).accessibilityHidden(true) }
    private func toggle(_ title: String, isOn: Binding<Bool>, identifier: String) -> some View {
        Toggle(title, isOn: isOn).tint(.green).padding(.horizontal, 16).frame(minHeight: 52).accessibilityIdentifier(identifier)
    }
    private func action(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) { Image(systemName: symbol).frame(width: 24); Text(title); Spacer(minLength: 0) }.padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
    }
    /// A sideways row that reaches the edges of the screen.
    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 10, content: content).padding(.vertical, 2) }
            .contentMargins(.horizontal, Spotlight.margin, for: .scrollContent).padding(.horizontal, -Spotlight.margin)
    }
}
