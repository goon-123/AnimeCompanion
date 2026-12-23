import SwiftUI
import AnimeCore

/// A series page's status, one line when closed: saved on this device, its
/// sources, its MangaBaka link, whether it's in the reading list, and how its
/// last progress sync went. Open, each has its own row and the action that
/// fixes it (check the list, add to the list, retry a sync).
///
/// A source's own page adds its source and link controls (`manage`) and always
/// shows the card, so everything about where a series is saved, linked and
/// tracked is in one place.
struct SeriesStatusCard<Manage: View>: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Any source of the series.
    let titleID: String
    var title = "Status"
    var alwaysShown = false
    /// Links the series. With it, the summary line carries a pill that always
    /// says how the series stands with MangaBaka.
    var link: (() -> Void)?
    /// Opens the page's sources sheet.
    var openSources: (() -> Void)?
    /// Kept on the page while the card is closed, told whether it's open.
    @ViewBuilder let manage: (_ expanded: Bool) -> Manage
    @State private var expanded = false
    @State private var choosing: AddChoice?
    @State private var working = false
    @State private var message: String?
    @State private var messageIsError = false
    @State private var connecting = false

    private struct AddChoice: Identifiable {
        let status: MangaBakaReadingStatus?
        var id: String { status?.rawValue ?? "automatic" }
    }
    private var records: [MangaReadingRecord] { reading.linkedSources(of: titleID) }
    private var saved: Bool { records.contains(where: \.saved) }
    private var tracking: SeriesTracking {
        let ids = records.map(\.id)
        return account.tracking(memberIDs: ids.contains(titleID) ? ids : ids + [titleID], byTitle: links.linksByTitle)
    }
    private var localChapter: Double? { MangaBakaTrackingCheck.localChapter(records) }

    var body: some View {
        let tracking = tracking
        if alwaysShown || saved || tracking.state != .local {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(AppMotion.content(reduceMotion)) { expanded.toggle() }
                    } label: { header(tracking) }
                        .buttonStyle(.plain)
                        .accessibilityHint(expanded ? "Hides the status details" : "Shows the status details")
                        .accessibilityIdentifier("series-status-toggle")
                    if let link { mangaBakaPill(tracking, link: link) }
                }
                manage(expanded)
                if expanded {
                    VStack(alignment: .leading, spacing: 0) {
                        Divider().padding(.vertical, 12)
                        rows(tracking)
                    }.transition(.opacity)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityElement(children: .contain).accessibilityIdentifier("series-status-card")
            .confirmationDialog("Add to your MangaBaka list?", isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }),
                                titleVisibility: .visible, presenting: choosing) { choice in
                Button("Add to MangaBaka") { add(choice.status, tracking: tracking) }.accessibilityIdentifier("series-status-confirm-add")
                Button("Cancel", role: .cancel) {}
            } message: { choice in Text(addMessage(choice.status, tracking: tracking)) }
            .sheet(isPresented: $connecting) {
                AppNavigationStack {
                    MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { connecting = false } } }
                }
            }
        }
    }

    // MARK: Summary

    /// Not linked, linked, tracked with its list status, or a sync problem.
    @ViewBuilder private func mangaBakaPill(_ tracking: SeriesTracking, link: @escaping () -> Void) -> some View {
        let unlinked = tracking.state == .local || tracking.state == .otherAccount
        let look: (text: String, symbol: String, tint: Color) = {
            if unlinked { return ("Link MangaBaka", "link.badge.plus", .secondary) }
            if tracking.syncFailed { return ("Sync problem", "exclamationmark.triangle.fill", StatusPalette.orange) }
            if let entry = tracking.state.entry {
                let tone = TrackingStatusTone(reading: entry.state)
                return (entry.label, tone.symbol(reading: true), tone.color)
            }
            return ("Linked", "link", LinkStyle.tint)
        }()
        Button {
            if unlinked { link() } else { withAnimation(AppMotion.content(reduceMotion)) { expanded.toggle() } }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: look.symbol).font(.system(size: 11, weight: .bold))
                Text(look.text).lineLimit(1)
            }
            .font(.caption.weight(.semibold)).foregroundStyle(unlinked ? Color.primary : look.tint)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(unlinked ? Color.primary.opacity(0.09) : look.tint.opacity(0.15), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(unlinked ? "Link to MangaBaka" : "MangaBaka, " + look.text)
        .accessibilityValue(unlinked ? "Not linked" : "")
        .accessibilityIdentifier(unlinked ? "manga-link-to-library" : "manga-mangabaka-state")
    }

    private func header(_ tracking: SeriesTracking) -> some View {
        HStack(spacing: 12) {
            Image(systemName: headerSymbol(tracking)).font(.subheadline.weight(.bold)).foregroundStyle(headerTint(tracking))
                .frame(width: 32, height: 32).background(headerTint(tracking).opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                summary(tracking).font(.caption).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(expanded ? 180 : 0))
        }.contentShape(Rectangle())
    }

    private func summary(_ tracking: SeriesTracking) -> Text {
        var parts: [Text] = [Text(saved ? "Saved" : "Not saved").foregroundStyle(.secondary)]
        if records.count > 1 { parts.append(Text("\(records.count) sources").foregroundStyle(.secondary)) }
        // The pill beside it already says the rest.
        if link != nil, tracking.state != .notInList { return parts.dropFirst().reduce(parts[0]) { $0 + Text(" · ").foregroundStyle(.tertiary) + $1 } }
        switch tracking.state {
        case .local: parts.append(Text("Not linked").foregroundStyle(.secondary))
        case .otherAccount: parts.append(Text("Linked, other account").foregroundStyle(.secondary))
        case .unchecked: parts.append(Text("Linked").foregroundStyle(LinkStyle.tint))
        case .notInList: parts.append(Text("Not in MangaBaka list").foregroundStyle(LinkStyle.tint))
        case .tracked(let entry): parts.append(Text(entry.label).foregroundStyle(TrackingStatusTone(reading: entry.state).color))
        }
        if tracking.syncFailed { parts.append(Text("Sync failed").foregroundStyle(StatusPalette.orange)) }
        else if tracking.sync?.outcome == .pending { parts.append(Text("Syncing").foregroundStyle(.secondary)) }
        else if tracking.sync?.outcome == .synced, tracking.state.isTracked { parts.append(Text("Synced").foregroundStyle(.secondary)) }
        return parts.dropFirst().reduce(parts[0]) { $0 + Text(" · ").foregroundStyle(.tertiary) + $1 }
    }

    private func headerSymbol(_ tracking: SeriesTracking) -> String {
        // Layers for sources on a source's page; the bookmark there means saving, and only that.
        if alwaysShown { return "square.3.layers.3d" }
        if tracking.syncFailed { return "exclamationmark.circle.fill" }
        if let entry = tracking.state.entry { return TrackingStatusTone(reading: entry.state).symbol(reading: true) }
        return tracking.state == .local ? "square.3.layers.3d" : "link"
    }
    private func headerTint(_ tracking: SeriesTracking) -> Color {
        if alwaysShown { return MangaStyle.accent }
        if tracking.syncFailed { return StatusPalette.orange }
        if let entry = tracking.state.entry { return TrackingStatusTone(reading: entry.state).color }
        return tracking.state == .local ? MangaStyle.accent : LinkStyle.tint
    }

    // MARK: Rows

    private var sourceNames: String { records.map(\.title.source.name).joined(separator: ", ") }

    @ViewBuilder private func rows(_ tracking: SeriesTracking) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            row("iphone", "Saved on this device") {
                Text(saved ? "Yes" : "No").foregroundStyle(saved ? Color.primary : .secondary)
            }
            if records.count > 1 {
                if let openSources {
                    row("square.3.layers.3d", "Linked sources", interactive: true) {
                        Button(action: openSources) {
                            HStack(spacing: 5) {
                                Text(sourceNames).multilineTextAlignment(.trailing)
                                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("series-status-sources")
                    }
                } else {
                    row("square.3.layers.3d", "Linked sources") { Text(sourceNames).multilineTextAlignment(.trailing) }
                }
            }
            row("link", "MangaBaka link") { linkValue(tracking) }
            if tracking.state != .local { listRow(tracking) }
            if let link = tracking.link { syncRows(link, tracking: tracking) }
            if let message {
                Label(message, systemImage: messageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(messageIsError ? StatusPalette.orange : StatusPalette.green)
                    .accessibilityIdentifier("series-status-message")
            }
        }.font(.subheadline)
    }

    /// A row reads as one element, unless it holds a control (`interactive`):
    /// then the control stays its own element, with its own identifier.
    private func row<Value: View>(_ symbol: String, _ title: String, id: String? = nil, interactive: Bool = false,
                                  @ViewBuilder value: () -> Value) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 18)
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            value()
        }
        .accessibilityElement(children: interactive ? AccessibilityChildBehavior.contain : .combine)
        .accessibilityIdentifier(id ?? "series-status-row")
    }

    @ViewBuilder private func linkValue(_ tracking: SeriesTracking) -> some View {
        switch tracking.state {
        case .local: Text("Not linked").foregroundStyle(.secondary)
        case .otherAccount: Text("Another account").foregroundStyle(.secondary)
        default:
            Text(tracking.link?.library.title ?? "Linked").foregroundStyle(LinkStyle.tint).lineLimit(2).multilineTextAlignment(.trailing)
        }
    }

    @ViewBuilder private func listRow(_ tracking: SeriesTracking) -> some View {
        if !account.connected {
            row("checklist", "Reading list", interactive: true) {
                Button("Connect MangaBaka") { connecting = true }.font(.subheadline.weight(.semibold))
            }
        } else {
            switch tracking.state {
            case .tracked(let entry):
                row("checklist", "Reading list", id: "series-status-list") {
                    HStack(spacing: 6) {
                        if let chapter = entry.chapter, chapter > 0 {
                            Text("Ch. " + SeriesTrackingText.chapter(chapter)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        TrackingStatusBadge(tone: TrackingStatusTone(reading: entry.state), label: entry.label, reading: true)
                    }
                }
            case .notInList:
                row("checklist", "Reading list", interactive: true) {
                    Menu {
                        Section("Add as") {
                            Button(automaticLabel(tracking)) { choosing = AddChoice(status: nil) }
                            ForEach([MangaBakaReadingStatus.reading, .planToRead, .completed, .paused, .dropped], id: \.self) { status in
                                Button(status.label) { choosing = AddChoice(status: status) }
                            }
                        }
                    } label: {
                        Label(working ? "Adding…" : "Add to list", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold))
                    }
                    .disabled(working).accessibilityIdentifier("series-status-add")
                }
                Text("Linked to MangaBaka but not in your reading list, so its progress isn't tracked there.")
                    .font(.caption).foregroundStyle(.secondary)
            case .unchecked:
                row("checklist", "Reading list", interactive: true) {
                    if account.checkingList { ProgressView().controlSize(.small) }
                    else {
                        Button("Check") { Task { await account.checkReadingList() } }.font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("series-status-check")
                    }
                }
                if let error = account.listCheckError {
                    Text(error).font(.caption).foregroundStyle(StatusPalette.orange)
                }
            case .otherAccount:
                row("checklist", "Reading list") { Text("Switch accounts to see it").foregroundStyle(.secondary) }
            case .local: EmptyView()
            }
        }
    }

    @ViewBuilder private func syncRows(_ link: MangaSourceLink, tracking: SeriesTracking) -> some View {
        let automatic = UserDefaults.standard.bool(forKey: MangaProgressPolicy.consentKey(for: link))
        row("arrow.triangle.2.circlepath", "Progress sync") {
            Text(automatic ? "Automatic" : "Manual").foregroundStyle(automatic ? Color.primary : .secondary)
        }
        if let sync = tracking.sync {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if tracking.syncFailed {
                    Label(syncText(sync, failed: true), systemImage: "exclamationmark.circle.fill").foregroundStyle(StatusPalette.orange)
                    Spacer(minLength: 8)
                    if sync.chapter != nil {
                        Button(working ? "Retrying…" : "Retry") { retry(link, chapter: sync.chapter) }
                            .font(.subheadline.weight(.semibold)).disabled(working || !account.connected)
                            .accessibilityIdentifier("series-status-retry")
                    }
                } else {
                    Label(syncText(sync, failed: false), systemImage: sync.outcome == .pending ? "clock" : "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            }.font(.caption).padding(.leading, 28)
                .accessibilityElement(children: .contain).accessibilityIdentifier("series-status-sync")
        } else if tracking.state.isTracked {
            Text("No progress sent from this device yet.").font(.caption).foregroundStyle(.secondary).padding(.leading, 28)
        }
    }

    private func syncText(_ sync: MangaBakaSyncRecord, failed: Bool) -> String {
        let chapter = sync.chapter.map { "ch. " + SeriesTrackingText.chapter($0) } ?? "progress"
        let when = sync.at.formatted(.relative(presentation: .named))
        if failed {
            let reason = sync.outcome == .pending ? "didn't finish" : (sync.message ?? "failed")
            return "Sending \(chapter) \(when): \(reason)"
        }
        return sync.outcome == .pending ? "Sending \(chapter)…" : "Synced \(chapter) \(when)"
    }

    // MARK: Actions

    private func automaticLabel(_ tracking: SeriesTracking) -> String {
        (localChapter ?? 0) > 0 ? "Reading · ch. " + SeriesTrackingText.chapter(localChapter ?? 0) : "Plan to read"
    }
    private func item(_ tracking: SeriesTracking) -> MangaBakaTrackingCheck.Item? {
        guard let link = tracking.link else { return nil }
        return MangaBakaTrackingCheck.Item(seriesKey: titleID, link: link, title: records.first?.title ?? link.title,
                                           state: tracking.state, localChapter: localChapter)
    }
    private func addMessage(_ status: MangaBakaReadingStatus?, tracking: SeriesTracking) -> String {
        guard let item = item(tracking) else { return "" }
        let chosen = MangaBakaTrackingCheck.status(for: item, choice: status)
        let chapter = (try? MangaBakaTrackingCheck.update(for: item, choice: status, isPrivate: true))?.chapter
        return "Adds \(item.name) as \(chosen.label)" + (chapter.map { " at chapter " + SeriesTrackingText.chapter($0) } ?? "")
            + ", as a private entry. If it's already in your list, it's left as it is. Reading progress on this device doesn't change."
    }
    private func add(_ status: MangaBakaReadingStatus?, tracking: SeriesTracking) {
        guard let item = item(tracking), !working else { return }
        let connection = account.connectionID
        working = true; message = nil
        Task {
            defer { working = false }
            do {
                let update = try MangaBakaTrackingCheck.update(for: item, choice: status, isPrivate: true)
                switch try await account.addToReadingList(item, update: update, expectedConnection: connection) {
                case .added(let entry): show("Added to your MangaBaka list as \(entry.label).")
                case .alreadyInList(let entry): show("Already in your list as \(entry.label). Left unchanged.")
                case .failed(let reason): show(reason, error: true)
                case .skipped: break
                }
            } catch is CancellationError {} catch {
                show(MangaBakaRunProblem(error)?.message ?? error.localizedDescription, error: true)
            }
        }
    }
    private func retry(_ link: MangaSourceLink, chapter: Double?) {
        guard let chapter, !working else { return }
        let connection = account.connectionID
        working = true; message = nil
        Task {
            defer { working = false }
            do {
                let value = try await account.advanceChapterProgress(for: link, chapter: chapter, expectedConnection: connection) {
                    links.link(for: link.library) == link
                }
                show("MangaBaka is at chapter \(SeriesTrackingText.chapter(value)).")
            } catch is CancellationError {} catch {
                show(MangaBakaRunProblem(error)?.message ?? error.localizedDescription, error: true)
            }
        }
    }
    private func show(_ text: String, error: Bool = false) { message = text; messageIsError = error }
}

extension SeriesStatusCard where Manage == EmptyView {
    init(titleID: String) { self.init(titleID: titleID, manage: { _ in EmptyView() }) }
}
