import SwiftUI
import AnimeCore

/// Checks every saved series against the MangaBaka reading list: which linked
/// series are in it, which are only linked, and adds the ones the person
/// picks. Nothing already in the list changes, and nothing on this device does.
struct MangaBakaTrackingCheckView: View {
    @EnvironmentObject private var account: MangaBakaStore
    @EnvironmentObject private var links: MangaSourceLinkStore
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var contentPreferences: AppStore
    @Environment(\.dismiss) private var dismiss

    /// The status new entries get: nil is automatic (Reading once started here, otherwise Plan to read).
    @State private var choice: MangaBakaReadingStatus?
    @State private var isPrivate = true
    @State private var selection = Set<String>()
    /// The linked series not in the list when the list was last checked. Kept
    /// while adding, so each row stays in place with its result.
    @State private var candidates: [MangaBakaTrackingCheck.Item] = []
    @State private var outcomes: [String: MangaBakaAddOutcome] = [:]
    @State private var confirming = false
    @State private var runTask: Task<Void, Never>?
    @State private var done = 0
    @State private var total = 0
    @State private var stopped: MangaBakaRunProblem?
    @State private var connecting = false

    private static let choices: [MangaBakaReadingStatus] = [.reading, .planToRead, .completed, .paused, .dropped]
    private var running: Bool { runTask != nil }
    private var showMature: Bool { contentPreferences.mangaBakaContent.allowsMatureSources }
    private var check: MangaBakaTrackingCheck? {
        guard let list = account.currentReadingList else { return nil }
        return MangaBakaTrackingCheck(entries: reading.libraryEntries(showMature: showMature),
                                      links: Array(links.state.links.values), list: list)
    }
    private var chosen: [MangaBakaTrackingCheck.Item] { candidates.filter { selection.contains($0.id) && !isSettled($0) } }

    var body: some View {
        AppNavigationStack {
            Group {
                if !account.connected { notConnected }
                else if let check { results(check) }
                else if account.checkingList || links.loading { checkingView }
                else if let error = account.listCheckError { failure(error) }
                else { checkingView }
            }
            .navigationTitle("MangaBaka list").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(running) }
                if account.connected && check != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Check again", systemImage: "arrow.clockwise") { Task { await account.checkReadingList() } }
                            .disabled(running || account.checkingList)
                            .accessibilityIdentifier("tracking-check-again")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { if account.connected, check != nil { actionBar } }
        }
        .tint(MangaStyle.accent)
        .interactiveDismissDisabled(running)
        .task(id: account.connectionID) {
            await links.load(); await reading.load()
            // Opening the check always reads the list as it is now.
            await account.checkReadingList()
        }
        .onChange(of: account.currentReadingList?.checkedAt, initial: true) { _, _ in refreshCandidates() }
        .onChange(of: links.state.links.count) { _, _ in if !running && outcomes.isEmpty { refreshCandidates() } }
        .onDisappear { runTask?.cancel() }
        .confirmationDialog(confirmTitle, isPresented: $confirming, titleVisibility: .visible) {
            Button("Add \(chosen.count) to MangaBaka") { add(chosen) }.accessibilityIdentifier("tracking-confirm-add")
            Button("Cancel", role: .cancel) {}
        } message: { Text(confirmMessage) }
        .sheet(isPresented: $connecting) {
            AppNavigationStack {
                MangaBakaAccountView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { connecting = false } } }
            }
        }
    }

    // MARK: States

    private var notConnected: some View {
        ContentUnavailableView {
            Label("Connect MangaBaka", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text("Connect your MangaBaka account to see which linked series are in your reading list.")
        } actions: {
            Button("Connect MangaBaka") { connecting = true }.buttonStyle(.borderedProminent)
        }
    }

    private var checkingView: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Checking your MangaBaka list…").font(.headline)
            if account.listCheckLoaded > 0 {
                Text(account.listCheckTotal.map { "Read \(account.listCheckLoaded) of \($0) entries" } ?? "Read \(account.listCheckLoaded) entries")
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityIdentifier("tracking-checking")
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label(account.listCheckProblem == .offline ? "Can't reach MangaBaka" : "List not checked",
                  systemImage: account.listCheckProblem == .offline ? "wifi.exclamationmark" : "exclamationmark.triangle")
        } description: { Text(message) } actions: {
            Button("Try again") { Task { await account.checkReadingList() } }.buttonStyle(.borderedProminent)
            if account.listCheckProblem == .signIn { Button("Reconnect MangaBaka") { connecting = true } }
        }.accessibilityIdentifier("tracking-check-error")
    }

    // MARK: Results

    private func results(_ check: MangaBakaTrackingCheck) -> some View {
        List {
            Section {
                summaryRow("In your MangaBaka list", count: check.tracked.count, symbol: "checklist", tint: StatusPalette.green)
                    .accessibilityIdentifier("tracking-summary-tracked")
                summaryRow("Linked, not in your list", count: candidates.filter { !isSettled($0) }.count, symbol: "link", tint: LinkStyle.tint)
                    .accessibilityIdentifier("tracking-summary-missing")
                summaryRow("Not linked to MangaBaka", count: check.unlinked, symbol: "bookmark", tint: .secondary)
                if check.otherAccount > 0 {
                    summaryRow("Linked with another account", count: check.otherAccount, symbol: "person.2", tint: .secondary)
                }
            } header: { Text("Saved series") } footer: {
                Text("Checked " + check.checkedAt.formatted(.relative(presentation: .named)) + ". A MangaBaka link only says which series it is; tracking means it's in your list.")
            }
            if account.checkingList { Section { Label("Checking again…", systemImage: "arrow.clockwise") } }
            if let error = account.listCheckError {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(StatusPalette.orange).font(.subheadline) }
            }
            if let stopped { stoppedSection(stopped) }
            if !outcomes.isEmpty && !running { resultSummary }
            if candidates.isEmpty {
                Section {
                    Label("Every linked series is in your list.", systemImage: "checkmark.circle.fill").foregroundStyle(StatusPalette.green)
                        .accessibilityIdentifier("tracking-all-tracked")
                }
            } else {
                Section {
                    ForEach(candidates) { item in candidateRow(item) }
                } header: {
                    HStack {
                        Text("Linked, not in your list")
                        Spacer()
                        let open = candidates.filter { !isSettled($0) }.map(\.id)
                        Button(!open.isEmpty && Set(open).isSubset(of: selection) ? "Select none" : "Select all") {
                            if !open.isEmpty && Set(open).isSubset(of: selection) { selection.subtract(open) } else { selection.formUnion(open) }
                        }
                        .font(.caption.weight(.semibold)).textCase(nil).disabled(running || open.isEmpty)
                        .accessibilityIdentifier("tracking-select-all")
                    }
                }
                Section {
                    Picker("Add as", selection: $choice) {
                        Text("Automatic").tag(MangaBakaReadingStatus?.none)
                        ForEach(Self.choices, id: \.self) { Text($0.label).tag(Optional($0)) }
                    }.disabled(running).accessibilityIdentifier("tracking-status-choice")
                    Toggle("Private entries", isOn: $isPrivate).disabled(running)
                } header: { Text("New entries") } footer: {
                    Text("Automatic adds series you've started here as Reading and the rest as Plan to read. Only the status and the last whole chapter finished on this device are sent: no ratings or notes. Series already in your list are left exactly as they are, and nothing on this device changes.")
                }
            }
            if !check.tracked.isEmpty {
                Section {
                    DisclosureGroup("In your list (\(check.tracked.count))") {
                        ForEach(check.tracked) { item in trackedRow(item) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("tracking-check-list")
    }

    private func summaryRow(_ title: String, count: Int, symbol: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).foregroundStyle(tint).frame(width: 24)
            Text(title)
            Spacer()
            Text("\(count)").font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }

    private func candidateRow(_ item: MangaBakaTrackingCheck.Item) -> some View {
        let settled = isSettled(item)
        let selected = selection.contains(item.id) && !settled
        return Button {
            if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: settled ? "checkmark.circle.fill" : selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(settled ? StatusPalette.green.opacity(0.5) : selected ? Theme.accent : .secondary)
                MangaCover(title: item.title, width: 38).frame(width: 38, height: 57)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(2).foregroundStyle(.primary)
                    Text(item.title.source.name + " · " + (item.localChapter.map { "read to ch. " + SeriesTrackingText.chapter($0) } ?? "not started here"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    outcomeLine(item, selected: selected)
                }
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(running || settled)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("tracking-candidate-\(item.seriesID)")
    }

    @ViewBuilder private func outcomeLine(_ item: MangaBakaTrackingCheck.Item, selected: Bool) -> some View {
        switch outcomes[item.id] {
        case .added(let entry):
            Label("Added as " + entry.label, systemImage: "checkmark").font(.caption.weight(.semibold))
                .foregroundStyle(TrackingStatusTone(reading: entry.state).color)
        case .alreadyInList(let entry):
            Text("Already in your list as \(entry.label). Left unchanged.").font(.caption).foregroundStyle(.secondary)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.circle.fill").font(.caption).foregroundStyle(StatusPalette.orange).lineLimit(3)
        case .skipped:
            Text("Not added").font(.caption).foregroundStyle(.secondary)
        case nil:
            if selected {
                let status = MangaBakaTrackingCheck.status(for: item, choice: choice)
                let chapter = (try? MangaBakaTrackingCheck.update(for: item, choice: choice, isPrivate: isPrivate))?.chapter
                Text("Will add as " + status.label + (chapter.map { " · ch. " + SeriesTrackingText.chapter($0) } ?? ""))
                    .font(.caption.weight(.medium)).foregroundStyle(TrackingStatusTone(reading: status.rawValue).color)
            }
        }
    }

    private func trackedRow(_ item: MangaBakaTrackingCheck.Item) -> some View {
        HStack(spacing: 10) {
            Text(item.name).font(.subheadline).lineLimit(1)
            Spacer(minLength: 8)
            if let entry = item.state.entry {
                TrackingStatusBadge(tone: TrackingStatusTone(reading: entry.state), label: entry.label, reading: true)
            }
        }
    }

    private func stoppedSection(_ problem: MangaBakaRunProblem) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label(problem.message, systemImage: problem == .offline ? "wifi.exclamationmark" : "exclamationmark.triangle.fill")
                    .font(.subheadline).foregroundStyle(StatusPalette.orange)
                HStack {
                    if problem == .signIn { Button("Reconnect MangaBaka") { connecting = true }.buttonStyle(.bordered) }
                    Button("Try the rest again") { add(retryable) }.buttonStyle(.borderedProminent).disabled(retryable.isEmpty)
                }
            }.padding(.vertical, 4)
        } header: { Text("Stopped") }
        .accessibilityIdentifier("tracking-stopped")
    }

    private var resultSummary: some View {
        let values = Array(outcomes.values)
        let added = values.filter { if case .added = $0 { return true }; return false }.count
        let already = values.filter { if case .alreadyInList = $0 { return true }; return false }.count
        let failed = values.filter { if case .failed = $0 { return true }; return false }.count
        let skipped = values.filter { $0 == .skipped }.count
        return Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Added \(added) to your MangaBaka list").font(.headline).accessibilityIdentifier("tracking-result-added")
                if already > 0 { Text("\(already) were already in your list and were left unchanged.").font(.subheadline).foregroundStyle(.secondary) }
                if failed > 0 { Text("\(failed) couldn't be added.").font(.subheadline).foregroundStyle(StatusPalette.orange) }
                if skipped > 0 { Text("\(skipped) weren't tried.").font(.subheadline).foregroundStyle(.secondary) }
                if (failed > 0 || skipped > 0) && stopped == nil {
                    Button("Try again for \(retryable.count)") { add(retryable) }.buttonStyle(.bordered).padding(.top, 4)
                }
            }.padding(.vertical, 4)
        }
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            if running {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                HStack {
                    Text("Adding \(min(done + 1, total)) of \(total)…").font(.subheadline.weight(.medium)).monospacedDigit()
                    Spacer()
                    Button("Stop", role: .destructive) { runTask?.cancel() }.accessibilityIdentifier("tracking-stop")
                }
            } else {
                Button { confirming = true } label: {
                    Text(chosen.isEmpty ? "Select series to add" : "Add \(chosen.count) to MangaBaka…")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(.black)
                .disabled(chosen.isEmpty || account.checkingList)
                .accessibilityIdentifier("tracking-add-selected")
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: Adding

    private var confirmTitle: String { chosen.count == 1 ? "Add 1 series to your MangaBaka list?" : "Add \(chosen.count) series to your MangaBaka list?" }
    private var confirmMessage: String {
        let counts = Dictionary(grouping: chosen) { MangaBakaTrackingCheck.status(for: $0, choice: choice) }
        let parts = Self.choices.compactMap { status in counts[status].map { "\($0.count) as \(status.label)" } }
        return parts.joined(separator: ", ") + (isPrivate ? ", as private entries. " : ". ")
            + "Each one is checked first: any already in your list is left as it is. Reading progress on this device doesn't change."
    }
    /// Added or already in the list: nothing more to do for it.
    private func isSettled(_ item: MangaBakaTrackingCheck.Item) -> Bool {
        switch outcomes[item.id] {
        case .added, .alreadyInList: return true
        default: return false
        }
    }
    private var retryable: [MangaBakaTrackingCheck.Item] {
        candidates.filter { item in
            switch outcomes[item.id] {
            case .failed, .skipped: return true
            default: return false
            }
        }
    }

    private func refreshCandidates() {
        guard !running, let check else { return }
        candidates = check.notInList
        outcomes = [:]; stopped = nil
        selection.formIntersection(candidates.map(\.id))
    }

    /// One at a time, so a sign-in or connection problem stops the run after
    /// one request rather than failing every series.
    private func add(_ items: [MangaBakaTrackingCheck.Item]) {
        guard !items.isEmpty, !running else { return }
        let connection = account.connectionID, choice = choice, isPrivate = isPrivate
        stopped = nil; done = 0; total = items.count
        for item in items { outcomes[item.id] = nil }
        runTask = Task {
            defer { runTask = nil }
            var index = 0, waited = false
            while index < items.count, !Task.isCancelled {
                let item = items[index]
                do {
                    let update = try MangaBakaTrackingCheck.update(for: item, choice: choice, isPrivate: isPrivate)
                    outcomes[item.id] = try await account.addToReadingList(item, update: update, expectedConnection: connection)
                } catch is CancellationError {
                    break
                } catch {
                    if let problem = MangaBakaRunProblem(error) {
                        // Asked to slow down: wait once, then carry on with the same series.
                        if case .busy(let seconds) = problem, !waited, seconds <= 60 {
                            waited = true
                            try? await Task.sleep(for: .seconds(max(1, seconds)))
                            continue
                        }
                        stopped = problem
                        break
                    }
                    outcomes[item.id] = .failed(error.localizedDescription)
                }
                waited = false; index += 1; done = index
            }
            for item in items where outcomes[item.id] == nil { outcomes[item.id] = .skipped }
            selection.subtract(items.filter(isSettled).map(\.id))
        }
    }
}
