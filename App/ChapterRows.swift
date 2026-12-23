import SwiftUI
import AnimeCore

/// One chapter in a list: its name, then only what isn't the same on every row.
/// Read chapters are dimmed; there is no permanent circle or play button,
/// because the whole row opens the chapter.
struct ChapterRowLabel: View {
    let chapter: SourceMangaChapter
    let read: Bool
    var current = false
    var bookmarked = false
    var isNew = false
    /// "Page 3 of 20" for a chapter left part-way.
    var progress: String?
    /// Nil when every chapter comes from the same group.
    var group: String?
    /// Selecting: whether this one is picked.
    var picked: Bool?

    var body: some View {
        HStack(spacing: 12) {
            if let picked {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(picked ? MangaStyle.accent : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .transition(.move(edge: .leading).combined(with: .opacity))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(chapter.name.isEmpty ? "Chapter" : chapter.name)
                        .font(.subheadline.weight(read ? .regular : .semibold))
                        .foregroundStyle(read ? Color.secondary : Color.primary)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    if isNew { Text("New").font(.caption2.weight(.bold)).foregroundStyle(MangaStyle.accent) }
                }
                if !details.isEmpty {
                    HStack(spacing: 4) {
                        if let progress { Text(progress).foregroundStyle(MangaStyle.accent) }
                        let rest = [date, group].compactMap { $0 }.joined(separator: " · ")
                        if !rest.isEmpty { Text((progress == nil ? "" : "· ") + rest).foregroundStyle(.secondary) }
                    }.font(.caption).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if bookmarked {
                Image(systemName: "bookmark.fill").font(.caption).foregroundStyle(.orange).accessibilityLabel("Bookmarked")
            }
            if read && picked == nil {
                Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .background(alignment: .leading) {
            if current { Capsule().fill(MangaStyle.accent).frame(width: 3).padding(.vertical, 10) }
        }
        .background((picked == true ? MangaStyle.accent.opacity(0.10) : current ? MangaStyle.accent.opacity(0.06) : .clear))
        .contentShape(Rectangle())
    }
    private var date: String? {
        guard chapter.uploadedAt > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(chapter.uploadedAt) / 1000).formatted(date: .abbreviated, time: .omitted)
    }
    private var details: String { [progress, date, group].compactMap { $0 }.joined() }
}

/// Takes the chapter toolbar's place while chapters are being picked, so its
/// actions stay in view however long the list is.
struct ChapterSelectionBar: View {
    let count: Int
    let total: Int
    let busy: Bool
    var stuck = false
    let cancel: () -> Void
    let selectAll: () -> Void
    let selectUnread: () -> Void
    let mark: (_ read: Bool) -> Void
    let bookmark: (_ on: Bool) -> Void
    var body: some View {
        HStack(spacing: 4) {
            button("xmark", "Stop selecting", id: "chapter-selection-cancel", action: cancel)
            Text(count == 0 ? "Select chapters" : "\(count) selected").font(.subheadline.weight(.semibold)).monospacedDigit()
                .lineLimit(1).contentTransition(.numericText())
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("chapter-selection-count")
            Group {
                button("checkmark.circle", "Mark as read", id: "chapter-selection-read") { mark(true) }
                button("circle.dashed", "Mark as unread", id: "chapter-selection-unread") { mark(false) }
                button("bookmark", "Bookmark", id: "chapter-selection-bookmark") { bookmark(true) }
            }.disabled(count == 0 || busy)
            Menu {
                Button("Select all \(total) shown", systemImage: "checklist") { selectAll() }.accessibilityIdentifier("chapter-selection-all")
                Button("Select unread", systemImage: "circle") { selectUnread() }
                Divider()
                Button("Remove bookmarks", systemImage: "bookmark.slash") { bookmark(false) }.disabled(count == 0 || busy)
            } label: { icon("ellipsis") }
                .accessibilityLabel("More selection actions").accessibilityIdentifier("chapter-selection-more")
        }
        .padding(.vertical, 6)
        .modifier(StuckBarBackground(stuck: stuck))
        .accessibilityElement(children: .contain).accessibilityIdentifier("chapter-selection-bar")
    }
    private func button(_ symbol: String, _ label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(symbol) }.buttonStyle(.plain)
            .accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(MangaStyle.accent)
            .frame(width: 42, height: 44).contentShape(Rectangle())
    }
}

/// Opaque once a list's bar sticks, reaching up under a see-through navigation
/// bar, so rows don't show through.
struct StuckBarBackground: ViewModifier {
    let stuck: Bool
    func body(content: Content) -> some View {
        content.background {
            if stuck {
                Rectangle().fill(Theme.background).padding(.horizontal, -20).padding(.top, -160)
                    .overlay(alignment: .bottom) { Divider().padding(.horizontal, -20) }
            }
        }
    }
}
