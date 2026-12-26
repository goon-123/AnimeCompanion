import SwiftUI
import AnimeCore

/// Create or edit a feed: name, look, display style, where it's pinned and its
/// filters, with a live preview of the real results.
struct DiscoveryFeedEditor: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @AppStorage(DiscoveryFeeds.storageKey) private var savedFeeds = ""
    private let isNew: Bool
    @State private var draft: DiscoveryFeed
    @State private var home: Bool
    @State private var explore: Bool
    @State private var preview: [MangaBakaSeries] = []
    /// How many series the filters find.
    @State private var total: Int?
    @State private var previewLoading = true
    @State private var previewError: String?
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    /// What the editor opened with, to tell whether anything would be lost.
    @State private var original: DiscoveryFeed
    @State private var originalHome: Bool
    @State private var originalExplore: Bool
    @State private var saved = 0
    /// Counts "Try again", so the preview loads once more.
    @State private var attempt = 0
    @FocusState private var naming: Bool

    /// A new feed from the current Discovery search.
    init(query: MangaBakaQuery, pinHome: Bool = false, pinExplore: Bool = true) {
        isNew = true
        let feeds = DiscoveryFeedActions.feeds.items
        // A fresh accent and icon each time, so new feeds don't all look alike.
        let accent = DiscoveryFeedAccent.allCases[feeds.count % DiscoveryFeedAccent.allCases.count]
        let symbol = DiscoveryFeed.symbols[(feeds.count * 5) % DiscoveryFeed.symbols.count]
        var feed = DiscoveryFeed(name: "", symbol: symbol, accent: accent, query: DiscoveryFeedQuery(query))
        // Left without a name, so the suggestion follows what is picked until one is typed.
        feed.name = ""
        _draft = State(initialValue: feed); _original = State(initialValue: feed)
        _home = State(initialValue: pinHome); _originalHome = State(initialValue: pinHome)
        _explore = State(initialValue: pinExplore); _originalExplore = State(initialValue: pinExplore)
    }
    init(existing: DiscoveryFeed) {
        isNew = false
        let home = DiscoveryFeedPins.home(existing.id), explore = DiscoveryFeedPins.explore(existing.id)
        _draft = State(initialValue: existing); _original = State(initialValue: existing)
        _home = State(initialValue: home); _originalHome = State(initialValue: home)
        _explore = State(initialValue: explore); _originalExplore = State(initialValue: explore)
    }
    private var full: Bool { isNew && DiscoveryFeeds(saved: savedFeeds).isFull }
    /// Unsaved changes: Cancel asks first, and a swipe down doesn't close.
    private var hasChanges: Bool { draft != original || home != originalHome || explore != originalExplore }
    /// The draft with the name it would be saved under.
    private var named: DiscoveryFeed {
        var feed = draft
        if feed.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { feed.name = feed.query.suggestedName }
        return feed
    }
    private var queryBinding: Binding<MangaBakaQuery> {
        Binding(get: { draft.query.query }, set: { draft.query = DiscoveryFeedQuery($0) })
    }

    var body: some View {
        AppNavigationStack {
            form
                .navigationTitle(isNew ? "New feed" : "Edit feed").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { if hasChanges { confirmDiscard = true } else { dismiss() } }
                            .accessibilityIdentifier("discovery-feed-cancel")
                            .confirmationDialog(isNew ? "Discard this feed?" : "Discard your changes?", isPresented: $confirmDiscard,
                                                titleVisibility: .visible) {
                                Button(isNew ? "Discard feed" : "Discard changes", role: .destructive) { dismiss() }
                                Button("Keep editing", role: .cancel) {}
                            }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(isNew ? (PhoneDesign.isOn ? "Create" : "Save") : "Done") { save() }.fontWeight(.semibold).disabled(full)
                            .accessibilityIdentifier("discovery-feed-save")
                    }
                }
                .confirmationDialog("Delete “\(named.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete feed", role: .destructive) { DiscoveryFeedActions.delete(draft.id); dismiss() }
                } message: { Text("The feed is removed from Home and Explore. Your library isn't changed.") }
                .task(id: "\(draft.query.signature(contentFilter: preferences.mangaBakaContent, limit: 12))#\(attempt)") { await loadPreview() }
                .sensoryFeedback(.selection, trigger: draft.style)
                .sensoryFeedback(.selection, trigger: draft.accent)
                .sensoryFeedback(.success, trigger: saved)
        }.presentationDetents([.large])
            .interactiveDismissDisabled(hasChanges)
    }

    @ViewBuilder private var form: some View {
        if PhoneDesign.isOn {
            PhoneFeedForm(isNew: isNew, full: full, draft: $draft, home: $home, explore: $explore, preview: preview, total: total, loading: previewLoading,
                          error: previewError, retry: { attempt += 1 }, duplicate: duplicate) { confirmDelete = true }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if full { fullNotice }
                    previewSection
                    nameSection
                    lookSection
                    styleSection
                    placementSection
                    filterSection
                    if !isNew { manageSection }
                }.padding(20).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }.background(Theme.background)
        }
    }
    private func duplicate() {
        guard let copy = DiscoveryFeedActions.duplicate(draft.id) else { return }
        // The copy is saved already: editing it starts clean.
        draft = copy; home = false; explore = false
        original = copy; originalHome = false; originalExplore = false
    }
    private var fullNotice: some View {
        Label("You have \(DiscoveryFeeds.limit) feeds, the most AniNext keeps. Delete one to save this one.",
              systemImage: "exclamationmark.circle")
            .font(.subheadline).foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityIdentifier("discovery-feed-full")
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Preview", detail: previewDetail)
            DiscoveryFeedSection(feed: named, inset: 0, preview: preview)
                .allowsHitTesting(false)
                .animation(AppMotion.content(reduceMotion), value: draft.style)
                .animation(AppMotion.content(reduceMotion), value: preview.map(\.id))
                .accessibilityIdentifier("discovery-feed-preview")
            if let previewError { Label(previewError, systemImage: "wifi.exclamationmark").font(.caption).foregroundStyle(.orange) }
        }
    }
    private var previewDetail: String {
        if previewLoading && preview.isEmpty { return "Finding series…" }
        if preview.isEmpty && previewError == nil { return "No series match these filters yet. The feed fills in as series are added." }
        return "Live results. The feed keeps itself up to date."
    }

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Name")
            HStack(spacing: 12) {
                DiscoveryFeedIcon(feed: draft, size: 44)
                TextField(draft.query.suggestedName, text: $draft.name)
                    .font(.headline).textInputAutocapitalization(.words).submitLabel(.done)
                    .focused($naming).accessibilityIdentifier("discovery-feed-name")
                    .onChange(of: draft.name) { _, value in
                        if value.count > DiscoveryFeed.nameLimit { draft.name = String(value.prefix(DiscoveryFeed.nameLimit)) }
                    }
                if !draft.name.isEmpty {
                    Button { draft.name = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                        .buttonStyle(SheetTap(.plain)).accessibilityLabel("Clear name")
                }
            }.padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var lookSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Icon & color")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(DiscoveryFeedAccent.allCases) { accent in
                        Button { draft.accent = accent } label: {
                            Circle().fill(accent.color).frame(width: 34, height: 34)
                                .overlay { if draft.accent == accent { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) } }
                                .padding(4).overlay(Circle().stroke(draft.accent == accent ? accent.color : .clear, lineWidth: 2))
                                .frame(minWidth: 44, minHeight: 44)
                        }.buttonStyle(SheetTap(.plain)).accessibilityLabel(accent.title)
                            .accessibilityAddTraits(draft.accent == accent ? .isSelected : [])
                    }
                }.padding(.horizontal, 2)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 8)], spacing: 8) {
                ForEach(DiscoveryFeed.symbols, id: \.self) { symbol in
                    Button { draft.symbol = symbol } label: {
                        Image(systemName: symbol).font(.title3).frame(width: 48, height: 48)
                            .foregroundStyle(draft.symbol == symbol ? .white : draft.accent.color)
                            .background(draft.symbol == symbol ? draft.accent.color : draft.accent.color.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }.buttonStyle(SheetTap(.plain)).accessibilityLabel(symbol.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
                        .accessibilityAddTraits(draft.symbol == symbol ? .isSelected : [])
                }
            }
        }
    }

    private var styleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Display")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: sizeClass == .regular ? 4 : 2), spacing: 10) {
                ForEach(DiscoveryFeedStyle.allCases) { style in
                    Button { withAnimation(AppMotion.content(reduceMotion)) { draft.style = style } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: style.symbol).font(.title3).foregroundStyle(draft.style == style ? draft.accent.color : .secondary)
                            Text(style.title).font(.subheadline.weight(.semibold))
                            Text(style.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            .background(draft.style == style ? draft.accent.color.opacity(0.14) : Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(draft.style == style ? draft.accent.color.opacity(0.5) : Theme.border))
                            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }.buttonStyle(SheetTap(.plain)).accessibilityAddTraits(draft.style == style ? .isSelected : [])
                        .accessibilityIdentifier("discovery-feed-style-" + style.rawValue)
                }
            }
        }
    }

    private var placementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Show on", detail: "Each page keeps its own place for the feed. Move it with Edit Home or Customize Explore.")
            VStack(spacing: 0) {
                Toggle(isOn: $home) { Label("Home", systemImage: "house") }.padding(.vertical, 10)
                    .accessibilityIdentifier("discovery-feed-pin-home")
                Divider()
                Toggle(isOn: $explore) { Label("Manga Explore", systemImage: "safari") }.padding(.vertical, 10)
                    .accessibilityIdentifier("discovery-feed-pin-explore")
                Divider()
                Toggle(isOn: $draft.excludeLibrary) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Leave out my library", systemImage: "books.vertical")
                        Text("Hide series you've saved or added to MangaBaka.").font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(.vertical, 10).accessibilityIdentifier("discovery-feed-exclude-library")
            }.padding(.horizontal, 14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .tint(draft.accent.color)
        }
    }

    private var filterSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Filters & sort")
            MangaBakaFlowLayout(spacing: 7) {
                ForEach(Array(draft.query.chips.enumerated()), id: \.offset) { _, chip in
                    Text(chip).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(chip.hasPrefix("Not ") ? Color.secondary : draft.accent.color)
                        .background((chip.hasPrefix("Not ") ? Color.secondary : draft.accent.color).opacity(0.12), in: Capsule())
                }
                if draft.query.chips.isEmpty { Text("Every series").font(.caption).foregroundStyle(.secondary) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { sortMenu; formatMenu; filterButton }
                VStack(alignment: .leading, spacing: 8) { HStack(spacing: 8) { sortMenu; formatMenu }; filterButton }
            }.buttonStyle(.bordered).font(.subheadline)
        }
    }
    private var sortMenu: some View {
        Menu {
            ForEach(MangaBakaShelf.allCases.filter { $0 != .recommended }, id: \.self) { shelf in
                Button { var query = draft.query.query; query.shelf = shelf; draft.query = DiscoveryFeedQuery(query) } label: {
                    if draft.query.query.shelf == shelf { Label(shelf.label, systemImage: "checkmark") } else { Text(shelf.label) }
                }
            }
        } label: { Label(draft.query.sortLabel, systemImage: "arrow.up.arrow.down") }.disabled(!draft.query.text.isEmpty)
    }
    private var formatMenu: some View {
        Menu {
            Button("Every format") { var query = draft.query.query; query.format = nil; draft.query = DiscoveryFeedQuery(query) }
            ForEach(MangaBakaFormat.allCases, id: \.self) { format in
                Button(format.label) {
                    var query = draft.query.query; query.format = format
                    if query.shelf.isCurated { query.shelf = .popular }
                    draft.query = DiscoveryFeedQuery(query)
                }
            }
        } label: { Label(draft.query.query.format?.label ?? "All formats", systemImage: "books.vertical") }
    }
    /// Filters, then genres and tags, push inside the editor's own stack: no
    /// second sheet on top of this one, so nothing there can close the editor,
    /// and Back always returns to the draft.
    private var filterButton: some View {
        NavigationLink { MangaBakaFilterSheet(query: queryBinding, embedded: true) } label: {
            Label("Genres, tags & status", systemImage: "slider.horizontal.3")
        }.accessibilityIdentifier("discovery-feed-filters")
    }

    private var manageSection: some View {
        VStack(spacing: 10) {
            Button(action: duplicate) { Label("Duplicate feed", systemImage: "plus.square.on.square").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).disabled(DiscoveryFeeds(saved: savedFeeds).isFull)
            Button(role: .destructive) { confirmDelete = true } label: { Label("Delete feed", systemImage: "trash").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
        }.controlSize(.large)
    }

    private func sectionTitle(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func loadPreview() async {
        previewLoading = true; previewError = nil
        // A tap right after another one replaces this search: it changes nothing any more.
        do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
        do {
            let page = try await account.api.browse(draft.query.query, page: 1, limit: 12, contentFilter: preferences.mangaBakaContent)
            guard !Task.isCancelled else { return }
            preview = page.items; total = page.total
        } catch {
            guard !Task.isCancelled else { return }
            // What an earlier choice found isn't what this one finds.
            preview = []; total = nil
            previewError = error.isCancellation ? "The search was interrupted." : error.localizedDescription
        }
        previewLoading = false
    }

    private func save() {
        var feed = named
        if isNew && draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { feed.name = DiscoveryFeedActions.feeds.unusedName(feed.name) }
        guard DiscoveryFeedActions.save(feed, home: home, explore: explore) else { return }
        saved += 1
        dismiss()
    }
}
