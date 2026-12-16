import SwiftUI
import AnimeCore

// MARK: Shared pieces

extension SeriesMatch.Reason {
    var icon: String {
        switch self {
        case .catalog: return "checkmark.seal.fill"
        case .title: return "textformat"
        case .alternativeTitle: return "character.book.closed"
        case .similarTitle: return "textformat.alt"
        case .cover, .similarCover: return "photo"
        case .creator: return "person.fill"
        case .differentCreator: return "exclamationmark.triangle.fill"
        }
    }
}

extension SeriesMatch.Confidence {
    var tint: Color {
        switch self {
        case .veryLikely: return MangaStyle.accent
        case .likely: return MangaStyle.accent.opacity(0.8)
        case .possible: return .secondary
        }
    }
}

/// Three bars and a label: how sure the match is.
struct MatchConfidenceLabel: View {
    let confidence: SeriesMatch.Confidence
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(SeriesMatch.Confidence.allCases, id: \.self) { level in
                    Capsule().fill(level <= confidence ? confidence.tint : Color.white.opacity(0.14))
                        .frame(width: 12, height: 5)
                }
            }
            Text(confidence.label).font(.subheadline.weight(.semibold))
                .foregroundStyle(confidence == .possible ? Color.primary : MangaStyle.accent)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(confidence.label)
    }
}

/// What suggests the match, and anything that argues against it.
struct MatchReasonChips: View {
    let reasons: [SeriesMatch.Reason]
    var body: some View {
        MangaBakaFlowLayout(spacing: 6) {
            ForEach(reasons, id: \.self) { reason in
                Label(reason.label, systemImage: reason.icon)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .foregroundStyle(reason.isCaution ? Color.orange : Color.primary.opacity(0.85))
                    .background(reason.isCaution ? Color.orange.opacity(0.14) : Color.white.opacity(0.07), in: Capsule())
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A linked series opens its one series page; others open the source they read from.
struct SavedSeriesDestination: View {
    let entry: MangaLibraryEntry
    let link: MangaSourceLink?
    var body: some View {
        if let link { LinkedSavedStoryView(link: link) } else { MangaTitleDetailView(title: entry.primary.title) }
    }
}

// MARK: Review

/// Saved series that may be one series, grouped by how sure the match is.
/// Nothing is linked until the person confirms.
struct DuplicateReviewList: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let pairs: [SeriesMatchPair]
    let link: (MangaLibraryEntry) -> MangaSourceLink?
    let linkPair: ([MangaLibraryEntry]) -> Void
    let linkAll: ([SeriesMatchPair]) -> Void
    let ignore: (SeriesMatchPair) -> Void
    let remove: (MangaLibraryEntry) -> Void
    @State private var confirmingAll = false

    /// Very likely pairs with nothing against them, the ones offered together.
    private var sure: [SeriesMatchPair] {
        pairs.filter { $0.match.confidence == .veryLikely && !$0.match.reasons.contains(where: \.isCaution) }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            if pairs.isEmpty {
                ContentUnavailableView {
                    Label("No duplicates found", systemImage: "square.on.square")
                } description: {
                    Text("Series that look like one series show up here: by catalog entry, title, other titles, authors and covers kept on this device.")
                }
            } else {
                summary
                ForEach(Array(SeriesMatch.Confidence.allCases.reversed()), id: \.self) { level in
                    let shown = pairs.filter { $0.match.confidence == level }
                    if !shown.isEmpty {
                        Section {
                            // One pair per row on a phone, two side by side on a wide screen.
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                                ForEach(shown) { pair in
                                    SeriesMatchCard(pair: pair, link: link, linkPair: linkPair, ignore: ignore, remove: remove)
                                        .transition(.asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.96))))
                                }
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Text(level == .possible ? "Possible matches" : level.label).font(.headline)
                                Text("\(shown.count)").font(.caption.weight(.semibold)).monospacedDigit()
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(.white.opacity(0.08), in: Capsule()).foregroundStyle(.secondary)
                            }.padding(.top, 4)
                        }
                    }
                }
            }
        }
        .animation(AppMotion.content(reduceMotion), value: pairs.map(\.id))
        .confirmationDialog("Link \(sure.count) very likely matches?", isPresented: $confirmingAll, titleVisibility: .visible) {
            Button("Link \(sure.count) matches") { linkAll(sure) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Each match becomes one series with both sources. Reading progress, bookmarks and categories are kept, and you can unlink a source at any time.")
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(pairs.count == 1 ? "1 possible duplicate" : "\(pairs.count) possible duplicates").font(.title3.bold())
            Text("Matched by catalog entries, other titles, authors and covers kept on this device. Nothing is linked until you confirm.")
                .font(.subheadline).foregroundStyle(.secondary)
            if sure.count > 1 {
                Button { confirmingAll = true } label: {
                    Label("Link all very likely (\(sure.count))", systemImage: "link")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(MangaStyle.accent)
                .accessibilityIdentifier("saved-duplicates-link-all")
            }
        }
    }
}

/// Two saved series side by side, with what suggests they are one series.
struct SeriesMatchCard: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    let pair: SeriesMatchPair
    let link: (MangaLibraryEntry) -> MangaSourceLink?
    let linkPair: ([MangaLibraryEntry]) -> Void
    let ignore: (SeriesMatchPair) -> Void
    let remove: (MangaLibraryEntry) -> Void

    private var fits: Bool { pair.first.sources.count + pair.second.sources.count <= MangaSeriesGroup.maximumMembers }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                MatchConfidenceLabel(confidence: pair.match.confidence)
                Spacer(minLength: 4)
                Menu {
                    ForEach([pair.first, pair.second], id: \.id) { entry in
                        Section(entry.primary.title.manga.title) {
                            Button("Remove from saved", systemImage: "bookmark.slash", role: .destructive) { remove(entry) }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.subheadline.weight(.semibold))
                        .frame(width: 32, height: 32).background(Color.white.opacity(0.06), in: Circle())
                        .contentShape(Circle())
                }
                .accessibilityLabel("More")
            }
            HStack(alignment: .top, spacing: 12) {
                side(pair.first)
                Image(systemName: "arrow.left.arrow.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                    .frame(width: 16).padding(.top, coverWidth * 0.7).accessibilityHidden(true)
                side(pair.second)
            }
            MatchReasonChips(reasons: pair.match.reasons)
            HStack(spacing: 10) {
                Button { linkPair([pair.first, pair.second]) } label: {
                    Label("Link as one series", systemImage: "link").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(MangaStyle.accent).foregroundStyle(.black)
                .disabled(!fits)
                .accessibilityIdentifier("saved-duplicate-link")
                Button { ignore(pair) } label: { Text("Not the same").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("saved-duplicate-ignore")
            }
            .font(.subheadline.weight(.semibold)).controlSize(.large).buttonBorderShape(.capsule)
            if !fits {
                Text("Together they'd have more than \(MangaSeriesGroup.maximumMembers) sources, the most one series can link.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.keepsArtwork, true)
    }

    private var coverWidth: CGFloat { sizeClass == .regular ? 150 : 128 }

    private func side(_ entry: MangaLibraryEntry) -> some View {
        let record = entry.primary
        let creators = SeriesMatcher.creators(record.title.manga.author) + SeriesMatcher.creators(record.title.manga.artist)
        let names = creators.reduce(into: [String]()) { list, name in
            if !list.contains(where: { SeriesMatcher.creatorKey($0) == SeriesMatcher.creatorKey(name) }) { list.append(name) }
        }
        return VStack(alignment: .leading, spacing: 6) {
            NavigationLink { SavedSeriesDestination(entry: entry, link: link(entry)) } label: {
                Color.clear.aspectRatio(2.0 / 3, contentMode: .fit)
                    .overlay { MangaCover(title: record.title, width: coverWidth) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        SeriesBadge(sources: entry.sources.count, tracked: link(entry) != nil, compact: true).padding(6)
                    }
                    .frame(maxWidth: coverWidth)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open " + record.title.manga.title)
            Text(record.title.manga.title).font(.subheadline.weight(.semibold)).lineLimit(3)
            Text(entry.hasSeveralSources ? "\(record.title.source.name) +\(entry.sources.count - 1)" : record.title.source.name)
                .font(.caption.weight(.medium)).foregroundStyle(MangaStyle.accent).lineLimit(1)
            Text(LinkedSourceText.summary(record)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            if !names.isEmpty {
                Label(names.prefix(2).joined(separator: ", "), systemImage: "person")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let url = record.lastChapterURL, let point = record.position(for: url) {
                Text("Read to " + point.chapterName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
