import SwiftUI
import AnimeCore

// MARK: Linked indicator

/// One look for "this series is linked to MangaBaka", used on covers, in
/// library rows and on series pages. Mint matches the app's other link cues.
/// A link alone isn't tracking: see `SeriesTracking`.
enum LinkStyle {
    static let tint = Color.mint
}

/// A small mark for the corner of a cover: the same badge Saved series uses.
struct LinkedMark: View {
    var diameter: CGFloat = 24
    var tracking: SeriesTracking = .init(state: .unchecked)
    var body: some View {
        SeriesBadge(sources: 1, tracking: tracking.state, syncFailed: tracking.syncFailed, compact: diameter < 22)
    }
}

/// A saved series and MangaBaka: its link, whether it's in the reading list,
/// and how its last progress sync went.
struct SeriesTracking: Equatable {
    var state: MangaBakaTrackingState
    /// The connected account's link, when there is one.
    var link: MangaSourceLink? = nil
    var sync: MangaBakaSyncRecord? = nil
    static let local = SeriesTracking(state: .local)
    /// A sync that failed, or that never finished (the app closed while sending).
    var syncFailed: Bool {
        guard let sync else { return false }
        return sync.outcome == .failed || (sync.outcome == .pending && sync.at < Date().addingTimeInterval(-600))
    }
}

extension MangaBakaStore {
    /// `byTitle` maps saved source ids to their links, from every account.
    func tracking(memberIDs: [String], byTitle: [String: [MangaSourceLink]]) -> SeriesTracking {
        let all = memberIDs.flatMap { byTitle[$0] ?? [] }
        guard !all.isEmpty else { return .local }
        let id = connected ? profile?.id : nil
        let link = all.filter { $0.library.accountID == id }.max(by: { $0.updatedAt < $1.updatedAt })
        return SeriesTracking(state: trackingState(all), link: link, sync: syncRecord(link))
    }
}

extension MangaSourceLinkStore {
    /// Every link by saved source id, for every account.
    var linksByTitle: [String: [MangaSourceLink]] { Dictionary(grouping: state.links.values, by: \.title.id) }
    /// Source titles linked to this MangaBaka account.
    func linkedTitles(for accountID: String?) -> Set<String> {
        guard let accountID else { return [] }
        return Set(state.links.values.lazy.filter { $0.library.accountID == accountID }.map(\.title.id))
    }
}

/// A capsule with the link glyph and a short label, for text rows and headers.
struct LinkedPill: View {
    let text: String
    var compact = false
    var showsChevron = false
    var body: some View {
        HStack(spacing: compact ? 4 : 6) {
            Image(systemName: "link").font(.system(size: compact ? 9 : 11, weight: .bold))
            Text(text).lineLimit(1)
            if showsChevron { Image(systemName: "chevron.right").font(.system(size: compact ? 8 : 10, weight: .bold)).opacity(0.7) }
        }
        .font(compact ? .caption2.weight(.semibold) : .caption.weight(.semibold))
        .foregroundStyle(LinkStyle.tint)
        .padding(.horizontal, compact ? 7 : 10).padding(.vertical, compact ? 3 : 6)
        .background(LinkStyle.tint.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(LinkStyle.tint.opacity(0.30), lineWidth: 1))
    }
}

// MARK: Card

/// A saved series in the grid: the shared card, with the title under the
/// cover. Narrow columns keep the cover and title only.
/// `record` is the source the series opens with; `sources` counts every linked source.
struct SavedSeriesCard: View {
    let record: MangaReadingRecord
    var tracking: SeriesTracking = .local
    var sources = 1
    var showsDetails = true
    var selecting = false
    var selected = false
    private var reader = SeriesCardDetailReader()
    init(record: MangaReadingRecord, tracking: SeriesTracking = .local, sources: Int = 1, showsDetails: Bool = true,
         selecting: Bool = false, selected: Bool = false) {
        self.record = record; self.tracking = tracking; self.sources = sources
        self.showsDetails = showsDetails; self.selecting = selecting; self.selected = selected
    }
    var body: some View {
        let compact = reader.detail == .compact
        VStack(alignment: .leading, spacing: 0) {
            SeriesCardCover { GeometryReader { MangaCover(title: record.title, width: $0.size.width) } }
                .overlay { SeriesCoverProgress(value: SavedSeriesText.progress(record)) }
                .overlay(alignment: .topTrailing) {
                    if !selecting {
                        SeriesBadge(sources: sources, tracking: tracking.state, syncFailed: tracking.syncFailed, compact: compact)
                            .padding(compact ? 5 : 8)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .topLeading) {
                    if selecting { SelectionMark(selected: selected, compact: compact).transition(.scale.combined(with: .opacity)) }
                }
            SeriesCardInfo(title: record.title.manga.title, showsDetails: showsDetails) { detail in
                SavedSourceLine(record: record, sources: sources)
                if detail.detailLines > 1 { SeriesTrackingLine(tracking: tracking, font: .caption) }
            }
        }
        .seriesCardChrome(highlighted: selecting && selected)
        .scaleEffect(selecting && selected ? 0.96 : 1)
        .animation(.snappy(duration: 0.22), value: selected)
        .animation(.snappy(duration: 0.22), value: selecting)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SavedSeriesText.accessibility(record, sources: sources, tracking: tracking))
        .accessibilityAddTraits(selecting && selected ? .isSelected : [])
    }
}

/// A saved series in the list: the same row shape as the rest of My Library.
struct SavedSeriesRow: View {
    let record: MangaReadingRecord
    var tracking: SeriesTracking = .local
    var sources = 1
    var posterWidth: CGFloat = 100
    var selecting = false
    var selected = false
    var body: some View {
        SeriesListRow(posterWidth: posterWidth) {
            SeriesRowContent(title: record.title.manga.title, posterWidth: posterWidth, reservesFooter: false) {
                MangaCover(title: record.title, width: posterWidth)
                    .overlay { SeriesCoverProgress(value: SavedSeriesText.progress(record)) }
                    .overlay(alignment: .topLeading) { if selecting { SelectionMark(selected: selected, compact: true) } }
            } details: {
                SavedSourceLine(record: record, sources: sources)
                if let url = record.lastChapterURL, let point = record.position(for: url) {
                    Text("Read to " + point.chapterName).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(LinkedSourceText.summary(record)).font(.caption).foregroundStyle(.secondary)
                }
                SeriesTrackingLine(tracking: tracking, font: .caption)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !selecting { SeriesBadge(sources: sources, tracking: tracking.state, syncFailed: tracking.syncFailed, compact: true).padding(8) }
        }
        .overlay {
            if selecting && selected {
                RoundedRectangle(cornerRadius: SeriesCardStyle.rowCornerRadius, style: .continuous).strokeBorder(Theme.accent, lineWidth: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SavedSeriesText.accessibility(record, sources: sources, tracking: tracking))
        .accessibilityAddTraits(selecting && selected ? .isSelected : [])
    }
}

/// The source a saved series opens with, how many more it has, and unread chapters.
struct SavedSourceLine: View {
    let record: MangaReadingRecord
    let sources: Int
    var body: some View {
        HStack(spacing: 6) {
            Text(record.title.source.name + (sources > 1 ? " +\(sources - 1)" : ""))
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            if let unread = record.unreadCount, unread > 0 {
                Text("\(unread) unread").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent).monospacedDigit()
                    .layoutPriority(1)
            }
        }
    }
}

/// The checkmark on a card while selecting.
struct SelectionMark: View {
    let selected: Bool
    var compact = false
    var body: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: compact ? 18 : 24, weight: .semibold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(selected ? Color.black : Color.white, selected ? Theme.accent : Color.black.opacity(0.35))
            .shadow(color: .black.opacity(0.3), radius: 3)
            .padding(compact ? 5 : 8)
            .accessibilityHidden(true)
    }
}

enum SavedSeriesText {
    static func progress(_ record: MangaReadingRecord) -> Double? {
        guard let url = record.lastChapterURL, let point = record.position(for: url) else { return nil }
        let value = point.completed ? 1 : Double(point.pageIndex + 1) / Double(max(point.pageCount, 1))
        return value < 1 ? value : nil
    }
    static func accessibility(_ record: MangaReadingRecord, sources: Int, tracking: SeriesTracking) -> String {
        var parts = [record.title.manga.title, record.title.source.name]
        if sources > 1 { parts.append("\(sources) linked sources") }
        if let text = SeriesTrackingText.accessibility(tracking.state) { parts.append(text) }
        if tracking.syncFailed { parts.append("Last MangaBaka sync failed") }
        if let unread = record.unreadCount, unread > 0 { parts.append("\(unread) unread") }
        return parts.joined(separator: ", ")
    }
}

/// The larger card shown above a saved series' touch-and-hold actions. Its
/// size is fixed and it gets the cover store passed in, because the system
/// shows it outside the grid's screen.
struct SavedSeriesPreview: View {
    let entry: MangaLibraryEntry
    var tracking: SeriesTracking = .local
    private var record: MangaReadingRecord { entry.primary }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Color.clear.frame(width: 232, height: 348)
                .overlay { MangaCover(title: record.title, width: 232) }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    SeriesBadge(sources: entry.sources.count, tracking: tracking.state, syncFailed: tracking.syncFailed).padding(8)
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(record.title.manga.title).font(.headline).lineLimit(2)
                Text(entry.hasSeveralSources ? "\(record.title.source.name) +\(entry.sources.count - 1)" : record.title.source.name)
                    .font(.caption.weight(.medium)).foregroundStyle(MangaStyle.accent).lineLimit(1)
                Text(LinkedSourceText.summary(record)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let url = record.lastChapterURL, let point = record.position(for: url) {
                    Text("Read to " + point.chapterName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                SeriesTrackingLine(tracking: tracking, font: .caption)
            }
            .frame(width: 232, alignment: .leading)
        }
        .padding(12)
        .background(Theme.surface)
    }
}

/// The card line under a saved series: its MangaBaka status in the status
/// colour, "Not in MangaBaka list", or a failed sync. Nothing for a link
/// that hasn't been checked, or a series saved only on this device.
struct SeriesTrackingLine: View {
    let tracking: SeriesTracking
    var font: Font = .caption2.weight(.medium)
    var body: some View {
        if tracking.syncFailed {
            Label("Sync failed", systemImage: "exclamationmark.circle.fill").labelStyle(.titleAndIcon)
                .font(font).foregroundStyle(StatusPalette.orange).lineLimit(1)
        } else if let text = SeriesTrackingText.card(tracking.state) {
            HStack(spacing: 4) {
                if let entry = tracking.state.entry { TrackingStatusDot(tone: TrackingStatusTone(reading: entry.state)) }
                Text(text).lineLimit(1)
            }
            .font(font)
            .foregroundStyle(tracking.state.entry.map { TrackingStatusTone(reading: $0.state).color } ?? .secondary)
        }
    }
}
