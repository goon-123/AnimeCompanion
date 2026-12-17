import SwiftUI
import AnimeCore

extension SourceManga {
    /// The publication status a source gives, in words.
    var statusText: String? {
        switch status {
        case 1: return "Ongoing"
        case 2: return "Completed"
        case 3: return "Licensed"
        case 4: return "Finished"
        case 5: return "Cancelled"
        case 6: return "On hiatus"
        default: return nil
        }
    }
}

// MARK: Side by side

/// A series on its current source and on a possible replacement, side by side:
/// covers, titles, sources, status and chapters, so the person can tell whether
/// they're the same story. Used by the comparison page and the migration review.
struct MigrationSideBySide: View {
    let from: MangaTitleReference
    let fromRecord: MangaReadingRecord?
    var health: SeriesSourceHealth? = nil
    let to: MangaTitleReference?
    /// The replacement's chapters, once loaded.
    let chapters: [SourceMangaChapter]?
    var loading = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            column(from, role: "Now", count: fromRecord?.chapterDigest?.count,
                   latest: fromRecord?.chapterDigest?.latestName, read: fromRecord?.readListedCount, badge: health)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("migration-compare-from")
            Image(systemName: "arrow.right").font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                .frame(width: 22).padding(.top, 70).accessibilityHidden(true)
            if let to {
                let digest = chapters.map { MangaChapterDigest(chapters: $0, checkedAt: Date()) }
                column(to, role: "Replacement", count: digest?.count, latest: digest?.latestName, read: nil, badge: nil, loading: loading)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("migration-compare-to")
            } else {
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 12).fill(Theme.surface).aspectRatio(0.68, contentMode: .fit)
                        .overlay { Image(systemName: "questionmark").font(.title2).foregroundStyle(.tertiary) }
                    Text("No replacement yet").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity)
            }
        }
    }

    private func column(_ title: MangaTitleReference, role: String, count: Int?, latest: String?, read: Int?,
                        badge: SeriesSourceHealth?, loading: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(role.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary).tracking(0.6)
            MangaCover(title: title, width: 160).aspectRatio(0.68, contentMode: .fill)
                .frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.08)))
            Text(title.manga.title).font(.subheadline.weight(.semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            Text(title.source.name + " · " + title.source.language.uppercased()).font(.caption.weight(.medium))
                .foregroundStyle(Theme.accent).lineLimit(1)
            if !title.manga.author.isEmpty { Text(title.manga.author).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            if let status = title.manga.statusText { Text(status).font(.caption).foregroundStyle(.secondary) }
            if loading { ProgressView().controlSize(.small) }
            else if let count {
                Text(count == 1 ? "1 chapter" : "\(count) chapters").font(.caption.weight(.semibold)).monospacedDigit()
                if let latest, !latest.isEmpty { Text("Latest: " + latest).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            } else {
                Text("Chapters not loaded").font(.caption).foregroundStyle(.tertiary)
            }
            if let read, read > 0 { Text("\(read) read").font(.caption2).foregroundStyle(.secondary) }
            if let badge, badge != .ok { SourceHealthBadge(health: badge) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// What would carry over to the new source, line by line.
struct MigrationCarryList: View {
    let transfer: MangaMigrationTransfer
    let fromName: String
    var categories = 0
    var mangaBaka = false
    var mode: MangaMigrationMode = .replace

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What comes along").font(.headline)
            if transfer.chapterCount == 0 {
                row("exclamationmark.triangle.fill", "This source lists no chapters", tone: .orange)
            } else if !transfer.compatible && transfer.hasProgress {
                row("exclamationmark.triangle.fill", "Chapter numbers don't line up, so read chapters can't carry over. They stay on \(fromName).", tone: .orange)
            }
            if transfer.readBefore > 0 && transfer.compatible {
                row("checkmark.circle", "\(transfer.readMatched) of \(transfer.readBefore) read chapters",
                    tone: transfer.readMissing > 0 ? .orange : .green)
            }
            if transfer.bookmarksBefore > 0 && transfer.compatible {
                row("bookmark", "\(transfer.bookmarksMatched) of \(transfer.bookmarksBefore) bookmarks",
                    tone: transfer.bookmarksMissing > 0 ? .orange : .green)
            }
            if let name = transfer.resumeName {
                row("play.circle", (transfer.resumeCompleted ? "Picks up after " : "Continues ") + name, tone: .green)
            } else if transfer.resumeMissing {
                row("play.circle", "The chapter you were on isn't listed here", tone: .orange)
            }
            if categories > 0 { row("folder", categories == 1 ? "1 category" : "\(categories) categories", tone: .green) }
            if mangaBaka && mode == .replace { row("link", "MangaBaka link and automatic progress", tone: .green) }
            row("clock.arrow.circlepath", mode == .replace ? "Saved state and reading history" : "Saved state; \(fromName) stays linked", tone: .green)
            if transfer.readMissing > 0 || transfer.bookmarksMissing > 0 {
                Text("Chapters this source doesn't list keep their marks on \(fromName), which stays on this device.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("migration-carry-list")
    }

    private func row(_ icon: String, _ text: String, tone: Color) -> some View {
        Label {
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: icon).foregroundStyle(tone)
        }
    }
}

/// Why two titles look like the same series, as chips.
struct MigrationMatchChips: View {
    let match: SeriesMatch?
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let match {
                    chip(match.confidence.label, tint: match.confidence == .possible ? .orange : .green, strong: true)
                    ForEach(match.reasons, id: \.self) { reason in
                        chip(reason.label, tint: reason.isCaution ? .orange : .secondary, strong: false)
                    }
                } else {
                    chip("Titles differ", tint: .orange, strong: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("migration-match")
        }
        .scrollClipDisabled()
    }
    private func chip(_ text: String, tint: Color, strong: Bool) -> some View {
        Text(text).font(.caption2.weight(strong ? .bold : .medium)).lineLimit(1)
            .foregroundStyle(tint).padding(.horizontal, 8).padding(.vertical, 4)
            .background(tint.opacity(0.13), in: Capsule())
    }
}

// MARK: Comparing one replacement

/// A series and one possible replacement, side by side, with what would carry
/// over. The person can link it as another source, replace the old source with
/// it, or just open it. Nothing changes until they confirm.
struct MigrationCompareView: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var catalog: SavedCatalog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let from: MangaTitleReference
    let to: MangaTitleReference
    @State private var book: MigrationBookCache.Book?
    @State private var loading = false
    @State private var error: String?
    @State private var needsVerification = false
    @State private var verifying = false
    @State private var confirming: MangaMigrationMode?
    @State private var working = false
    @State private var outcome: SeriesMigrationOutcome?
    @State private var undone = false
    @State private var failed = false
    @State private var web: SeriesWebPage?
    @State private var covers: (UInt64?, UInt64?) = (nil, nil)

    private var record: MangaReadingRecord? { reading.record(from.id) }
    private var shownFrom: MangaTitleReference { record?.title ?? from }
    private var candidate: MangaTitleReference { book.map { MangaTitleReference(source: to.source, manga: $0.manga) } ?? to }
    private var transfer: MangaMigrationTransfer? {
        guard let book else { return nil }
        return MangaMigration.transfer(from: record ?? MangaReadingRecord(title: from), to: book.chapters)
    }
    private var match: SeriesMatch? {
        SeriesMatcher.compare(SeriesFingerprint(title: shownFrom, identity: catalog.identities[from.id], cover: covers.0),
                              SeriesFingerprint(title: candidate, cover: covers.1))
    }
    /// The series is in Saved, from this source or one linked with it.
    private var inLibrary: Bool { reading.linkedSources(of: from.id).contains(where: \.saved) }
    private var alreadyLinked: Bool { reading.group(containing: from.id)?.members.contains(to.id) == true }
    private var full: Bool { (reading.group(containing: from.id)?.members.count ?? 1) >= MangaSeriesGroup.maximumMembers }
    private var categoryCount: Int { reading.categories.value.categories(for: from.id).count }
    private var mangaBakaLinked: Bool { links.state.links.values.contains { $0.title.id == from.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                MigrationSideBySide(from: shownFrom, fromRecord: record, health: record.map {
                    SeriesSourceHealth.of($0, extensions: extensions, checked: [:])
                }, to: candidate, chapters: book?.chapters, loading: loading)
                MigrationMatchChips(match: match)
                if let error { failure(error) }
                if let outcome { result(outcome) }
                // After Undo the choices come back, so the person can pick the other one.
                if outcome == nil || undone {
                    if let transfer, inLibrary || transfer.hasProgress {
                        MigrationCarryList(transfer: transfer, fromName: from.source.name, categories: categoryCount,
                                           mangaBaka: mangaBakaLinked)
                    }
                    actions
                }
            }
            .padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
            .animation(AppMotion.content(reduceMotion), value: outcome?.id)
            .animation(AppMotion.content(reduceMotion), value: book == nil)
        }
        .background(Theme.background)
        .navigationTitle("Compare sources").navigationBarTitleDisplayMode(.inline)
        .tint(MangaStyle.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-compare")
        .task { await load() }
        .seriesWebBrowser($web)
        .sheet(isPresented: $verifying) {
            MangaSourceSessionView(source: to.source, verifying: true) { Task { await load(force: true) } }
        }
        .confirmationDialog(confirmTitle, isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { mode in
            Button(mode == .replace ? "Replace source" : "Link source") { migrate(mode) }
                .accessibilityIdentifier("migration-confirm")
            Button("Cancel", role: .cancel) {}
        } message: { mode in Text(confirmMessage(mode)) }
        .alert("Couldn't move this series", isPresented: $failed) { Button("OK") {} } message: {
            Text("Nothing was changed. Try again, or choose another source.")
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 10) {
            if inLibrary && alreadyLinked {
                Label("Already linked with this series", systemImage: "link").font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if inLibrary {
                Button { confirming = .replace } label: {
                    Label("Replace \(from.source.name)", systemImage: "arrow.triangle.swap").frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 14)).foregroundStyle(.black)
                .disabled(book == nil || working)
                .accessibilityIdentifier("migration-replace")
                Button { confirming = .link } label: {
                    Label("Link as another source", systemImage: "link.badge.plus").frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(book == nil || working || full)
                .accessibilityIdentifier("migration-link")
            } else {
                Text("Save this series to link sources or move it to another source.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                NavigationLink(value: MangaTitleRoute(title: candidate)) {
                    Label("Open series", systemImage: "book").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
                    .accessibilityIdentifier("migration-open-series")
                if let page = SeriesWebPage.source(candidate, extensions: extensions) {
                    Button { web = page } label: {
                        Label("Website", systemImage: "globe").frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 14))
                        .accessibilityIdentifier("migration-open-web")
                }
            }
            if working { ProgressView("Moving…").padding(.top, 4) }
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(needsVerification ? "\(to.source.name) wants a website check" : "Couldn't load \(to.source.name)",
                  systemImage: needsVerification ? "checkmark.shield" : "exclamationmark.triangle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
            Text(needsVerification ? "Complete it once, then the chapters load." : message).font(.caption).foregroundStyle(.secondary)
            HStack {
                if needsVerification { Button("Verify website") { verifying = true }.buttonStyle(.bordered) }
                Button("Try again") { Task { await load(force: true) } }.buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 18))
    }

    private func result(_ outcome: SeriesMigrationOutcome) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(undone ? "Move undone" : outcome.result.mode == .replace ? "Now reading on \(to.source.name)" : "Linked \(to.source.name)",
                  systemImage: undone ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill")
                .font(.headline).foregroundStyle(undone ? Color.secondary : Color.green)
            if !undone {
                MigrationCarryList(transfer: outcome.result.transfer, fromName: from.source.name, categories: categoryCount,
                                   mangaBaka: outcome.movedLinks > 0, mode: outcome.result.mode)
                HStack(spacing: 10) {
                    NavigationLink(value: MangaTitleRoute(title: outcome.to)) {
                        Label("Open series", systemImage: "book").frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).foregroundStyle(.black)
                    Button {
                        Task { working = true; undone = await SeriesMigrator.undo(outcome, reading: reading, links: links); working = false }
                    } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered).disabled(working).accessibilityIdentifier("migration-undo")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("migration-result")
    }

    private var confirmTitle: String {
        confirming == .link ? "Link \(to.source.name) as another source?" : "Replace \(from.source.name) with \(to.source.name)?"
    }
    private func confirmMessage(_ mode: MangaMigrationMode) -> String {
        switch mode {
        case .replace:
            return "Read chapters, bookmarks, categories\(mangaBakaLinked ? ", the MangaBaka link" : "") and history move to \(to.source.name). \(from.source.name)'s progress stays on this device, and you can undo right after."
        case .link:
            return "\(to.source.name) joins this series and opens first. Read chapters carry over by chapter number, and \(from.source.name) stays linked."
        }
    }

    private func load(force: Bool = false) async {
        loading = true; error = nil; needsVerification = false
        defer { loading = false }
        do {
            book = try await MigrationBookCache.shared.load(to, extensions: extensions, force: force)
            // Covers count once both are on the device.
            covers = (await CoverFingerprints.ofShownCover(shownFrom, extensions: extensions),
                      await CoverFingerprints.ofShownCover(candidate, extensions: extensions))
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
            needsVerification = MangaExtensionError.needsWebsiteVerification(error)
        }
    }

    private func migrate(_ mode: MangaMigrationMode) {
        guard let book, !working else { return }
        working = true
        let title = candidate
        Task {
            defer { working = false }
            if let done = await SeriesMigrator.apply(from: from, to: title, chapters: book.chapters, mode: mode,
                                                     reading: reading, links: links) {
                outcome = done; undone = false
            } else {
                failed = true
            }
        }
    }
}
