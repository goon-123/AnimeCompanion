import SwiftUI
import AnimeCore

/// A series title searches enabled sources together and keeps the library-link destination.
struct MangaTitleSearchView: View {
    let titles: [String]
    let linkingTo: MangaSourceLinkTarget?
    /// The series page this search came from.
    var origin: MangaTitleReference? = nil
    @State private var query: String
    @State private var manage = false
    @State private var refresh = 0
    @FocusState private var editing: Bool
    init(titles: [String], linkingTo: MangaSourceLinkTarget? = nil, origin: MangaTitleReference? = nil) {
        self.titles = titles; self.linkingTo = linkingTo; self.origin = origin
        _query = State(initialValue: titles.first ?? "")
    }
    private var search: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let origin { originCard(origin) }
                else if let linkingTo {
                    Label("Link a source for " + linkingTo.title, systemImage: "link").font(.subheadline).foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Series title", text: $query).submitLabel(.search).autocorrectionDisabled()
                        .focused($editing).onSubmit { editing = false }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("manga-search-title")
                    Button { query = ""; editing = true } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44)
                    }.buttonStyle(.plain).opacity(query.isEmpty ? 0 : 1).disabled(query.isEmpty)
                        .accessibilityHidden(query.isEmpty).accessibilityLabel("Clear series title")
                        .accessibilityIdentifier("manga-search-clear")
                }.padding(.horizontal, 12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                if titles.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(Set(titles)).sorted(), id: \.self) { title in
                                CompanionFilterChip(title: title, selected: search == title) { query = title; editing = false }
                            }
                        }
                    }.accessibilityLabel("Alternative series titles")
                }
                InstalledMangaSearchView(query: search, compact: false, refresh: refresh, linkingTo: linkingTo, origin: origin, showAll: {})
                Text(origin == nil
                     ? "Try the original or alternative title if a source has no matches. Tap a source's arrow for all its results and source settings."
                     : "Tap a result to compare it with this series, then link it as another source, move the series there, or just open it.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(16).frame(maxWidth: 1180).frame(maxWidth: .infinity)
        }.background(Theme.background).navigationTitle(origin == nil ? "Find manga" : "Search all sources")
            .navigationBarTitleDisplayMode(.inline).tint(MangaStyle.accent)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { manage = true } label: { Image(systemName: "puzzlepiece.extension") }
                        .accessibilityLabel("Manage manga extensions")
                }
            }
            .sheet(isPresented: $manage) { MangaExtensionSheet() }
            .refreshable { refresh += 1 }
    }
    /// The series being searched for, so results are read against it.
    private func originCard(_ origin: MangaTitleReference) -> some View {
        HStack(spacing: 12) {
            MangaCover(title: origin, width: 46).frame(width: 46, height: 66).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text("Other sources for").font(.caption).foregroundStyle(.secondary)
                Text(origin.manga.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text("Now reading on " + origin.source.name).font(.caption).foregroundStyle(MangaStyle.accent).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12).background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("manga-search-origin")
    }
}
