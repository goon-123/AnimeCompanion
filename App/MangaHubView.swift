import SwiftUI
import AnimeCore

struct MangaHubView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var contentPreferences: AppStore
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    var destination: MangaReadingDestination = .saved
    @State private var query = ""
    @State private var language = ""
    @State private var manage = false
    @AppStorage("manga.sources.tab") private var sourcesTab = "read"
    @State private var confirmClearHistory = false
    @State private var clearingHistory = false
    private var sources: [MangaSourceReference] {
        extensions.state.installations.filter { $0.enabled && (showMature || !$0.descriptor.adult) }.flatMap { entry in
            entry.activeSources.map { MangaSourceReference(installation: entry, source: $0) }
        }.filter { MangaLanguages.matches($0.language, filter: language) &&
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    private var records: [MangaReadingRecord] {
        reading.state.records.filter { (showMature || !$0.title.source.adult) &&
            (query.isEmpty || $0.title.manga.title.localizedCaseInsensitiveContains(query)) }
    }
    private var history: [MangaReadingRecord] { records.filter { $0.lastReadAt != nil }.sorted { $0.lastReadAt! > $1.lastReadAt! } }
    var body: some View {
        VStack(spacing: 0) {
            if reading.loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if destination == .sources { sourceList }
            else if destination == .history { historyList }
            else { SavedSeriesLibraryView(query: query, history: history) }
        }.background(Theme.background).navigationTitle(destination.title).navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar).tint(MangaStyle.accent)
            .searchable(text: $query, prompt: destination == .sources ? "Find a source or extension" : "Find a title")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        NavigationLink(value: MangaSearchRoute(titles: [])) { Label("Search installed sources", systemImage: "magnifyingglass") }
                        NavigationLink(value: MangaReadingDestination.sources) { Label("Installed sources", systemImage: "square.stack.3d.up") }
                        NavigationLink(value: MangaReadingDestination.history) { Label("Reading history", systemImage: "clock") }
                        Button("Manage sources", systemImage: "puzzlepiece.extension") {
                            if destination == .sources { sourcesTab = "extensions" } else { manage = true }
                        }
                    } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("Reading options").accessibilityIdentifier("local-reading-options")
                }
            }
            .sheet(isPresented: $manage) { MangaExtensionSheet() }
            .confirmationDialog("Clear manga history?", isPresented: $confirmClearHistory, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) {
                    clearingHistory = true
                    Task { await reading.clearHistory(); clearingHistory = false }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes all titles from History and Continue reading, including hidden titles. Saved stories and chapter progress are kept.")
            }
            .task {
                async let saved: Void = reading.load()
                async let sources: Void = extensions.load(refreshCatalog: false)
                async let linked: Void = links.load()
                _ = await (saved, sources, linked)
            }
            .alert("Manga", isPresented: Binding(get: { reading.error != nil }, set: { if !$0 { reading.error = nil } })) {
                Button("OK") { reading.error = nil }
            } message: { Text(reading.error ?? "") }
    }
    private func pageHeading(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title2.bold()).foregroundStyle(.primary)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
        }.padding(.top, 4)
    }
    private var historyList: some View {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 16) {
            pageHeading("Recently read", subtitle: "Pick up where you left off, in any source.")
            Button(role: .destructive) { confirmClearHistory = true } label: {
                Label(clearingHistory ? "Clearing history…" : "Clear manga history", systemImage: "trash")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }.disabled(clearingHistory || reading.unreadable || !reading.state.records.contains { $0.lastReadAt != nil })
                .accessibilityIdentifier("manga-clear-history")
                .accessibilityHint("Asks for confirmation. Saved titles and reading progress are kept.")
            if history.isEmpty { ContentUnavailableView("No reading history yet", systemImage: "clock", description: Text("The chapters you read will appear here.")) }
            ForEach(history) { record in
                NavigationLink { MangaTitleDetailView(title: record.title) } label: {
                    HStack(spacing: 14) {
                        MangaCover(title: record.title, width: 60).frame(width: 60, height: 86).clipShape(RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 5) {
                            Text(record.title.manga.title).font(.headline).lineLimit(2)
                            if let url = record.lastChapterURL, let point = record.position(for: url) {
                                Text(point.chapterName + (point.completed ? " · Finished" : " · Page \(point.pageIndex + 1)"))
                                    .font(.caption).foregroundStyle(MangaStyle.accent)
                            }
                            if let date = record.lastReadAt { Text(date, style: .relative).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                    }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(MangaStyle.surface, in: RoundedRectangle(cornerRadius: 18))
                }.buttonStyle(.plain)
            }
          }.padding(18).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }.accessibilityIdentifier("manga-history")
    }
    private var sourceList: some View {
        MangaInstalledSourcesView(query: query)
    }
}

struct MangaExtensionSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        AppNavigationStack {
            MangaExtensionsView().toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }.tint(MangaStyle.accent)
    }
}

struct MangaTitleCard: View {
    let title: MangaTitleReference
    let saved: Bool
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottomLeading) {
                MangaCover(title: title, width: geometry.size.width)
                LinearGradient(colors: [.clear, .black.opacity(0.90)], startPoint: .center, endPoint: .bottom)
                Text(title.manga.title).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.white).padding(12)
            }.overlay(alignment: .topLeading) {
                if saved { Image(systemName: "bookmark.fill").font(.caption).padding(8).background(MangaStyle.accent, in: Capsule()).foregroundStyle(.black).padding(8) }
            }
        }.aspectRatio(2.0 / 3, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .ignore).accessibilityLabel(title.manga.title + (saved ? ", in library" : ""))
    }
}
