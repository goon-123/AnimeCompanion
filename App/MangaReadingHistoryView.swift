import SwiftUI
import AnimeCore

/// Every title read from an installed source, newest first and grouped by
/// day. Removing an entry, or clearing everything, only hides it from
/// history: saved titles and chapter positions are kept.
struct MangaReadingHistoryView: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var preferences: AppStore
    @State private var query = ""
    @State private var confirmClear = false
    @State private var clearing = false

    private var showMature: Bool { preferences.mangaBakaContent.allowsMatureSources }

    private var records: [MangaReadingRecord] {
        reading.state.records.filter { record in
            let mature = record.title.source.adult || extensions.installed(record.title.source.extensionID)?.descriptor.adult == true
            return record.lastReadAt != nil && (showMature || !mature) &&
                (query.isEmpty || record.title.manga.title.localizedCaseInsensitiveContains(query)
                    || record.title.source.name.localizedCaseInsensitiveContains(query))
        }.sorted { ($0.lastReadAt ?? .distantPast) > ($1.lastReadAt ?? .distantPast) }
    }

    private var hasHistory: Bool { reading.state.records.contains { $0.lastReadAt != nil } }

    private struct HistoryGroup: Identifiable { let title: String; let records: [MangaReadingRecord]; var id: String { title } }
    private var groups: [HistoryGroup] {
        let calendar = Calendar.current
        let now = Date()
        var order: [String] = []
        var buckets: [String: [MangaReadingRecord]] = [:]
        for record in records {
            guard let date = record.lastReadAt else { continue }
            let key: String
            if calendar.isDateInToday(date) { key = "Today" }
            else if calendar.isDateInYesterday(date) { key = "Yesterday" }
            else if let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day, days < 7 { key = "This week" }
            else if calendar.isDate(date, equalTo: now, toGranularity: .month) { key = "Earlier this month" }
            else { key = date.formatted(.dateTime.month(.wide).year()) }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(record)
        }
        return order.map { HistoryGroup(title: $0, records: buckets[$0] ?? []) }
    }

    var body: some View {
        Group {
            if reading.loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if records.isEmpty {
                ContentUnavailableView {
                    Label(query.isEmpty ? "No reading history yet" : "No matching titles", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text(query.isEmpty ? "Chapters you read from your sources appear here." : "Try another title or source name.")
                }
            } else {
                List {
                    ForEach(groups) { group in
                        Section(group.title) {
                            ForEach(group.records) { record in
                                NavigationLink { MangaTitleDetailView(title: record.title, resumeOnOpen: true) } label: {
                                    MangaHistoryRow(record: record)
                                }
                                .accessibilityIdentifier("manga-history-" + record.id)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) { Task { await reading.removeFromHistory(record.id) } } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button(role: .destructive) { Task { await reading.removeFromHistory(record.id) } } label: {
                                        Label("Remove from history", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }.listStyle(.insetGrouped).scrollContentBackground(.hidden)
            }
        }
        .background(Theme.background)
        .navigationTitle("Reading history").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, prompt: "Find a title or source")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmClear = true } label: {
                    if clearing { ProgressView() } else { Text("Clear") }
                }
                .disabled(clearing || reading.unreadable || !hasHistory)
                .accessibilityLabel("Clear reading history")
                .accessibilityIdentifier("manga-clear-history")
            }
        }
        .confirmationDialog("Clear reading history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear history", role: .destructive) {
                clearing = true
                Task { await reading.clearHistory(); clearing = false }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes every title from History and Continue reading. Saved series and chapter progress are kept.")
        }
        .task {
            await reading.load()
            await extensions.load(refreshCatalog: false)
        }
    }
}

private struct MangaHistoryRow: View {
    let record: MangaReadingRecord
    private var position: MangaReadingPosition? { record.lastChapterURL.flatMap { record.position(for: $0) } }

    var body: some View {
        HStack(spacing: 12) {
            MangaCover(title: record.title, width: 52).frame(width: 52, height: 75)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(record.title.manga.title.trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.subheadline.weight(.semibold)).lineLimit(2)
                if let position {
                    HStack(spacing: 6) {
                        Text(position.chapterName).lineLimit(1).foregroundStyle(.secondary)
                        if position.pageCount > 0 {
                            Text(position.completed ? "Finished" : "p. \(position.pageIndex + 1)/\(position.pageCount)")
                                .monospacedDigit().foregroundStyle(Theme.accent).fixedSize()
                        }
                    }.font(.caption)
                }
                HStack(spacing: 6) {
                    Text(record.title.source.name)
                    if let date = record.lastReadAt {
                        Text("·")
                        Text(date, format: .relative(presentation: .named))
                    }
                }.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }.padding(.vertical, 4)
    }
}
