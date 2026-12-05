import SwiftUI
import AnimeCore

/// A source's own search filters (genre, status, sort and so on), shown as
/// Mihon's filter sheet shows them. The source decides what is offered;
/// choices apply to this browse screen until it closes.
struct MangaSourceFilterView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    @Environment(\.dismiss) private var dismiss
    let source: MangaSourceReference
    /// The source's default sheet, kept by the browse screen between openings.
    @Binding var defaults: [MangaSourceFilter]?
    let applied: [MangaSourceFilter]
    let apply: ([MangaSourceFilter]) -> Void
    @State private var draft: [MangaSourceFilter] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        AppNavigationStack {
            Group {
                if loading && defaults == nil {
                    ProgressView("Loading filters…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if defaults != nil {
                    form
                } else {
                    ContentUnavailableView {
                        Label("Filters unavailable", systemImage: "line.3.horizontal.decrease.circle")
                    } description: { Text(error ?? "Try opening filters again.") }
                    actions: { Button("Try again") { Task { await load(keepChoices: true) } }.accessibilityIdentifier("source-filters-retry") }
                }
            }
            .background(Theme.background).navigationTitle("Filters").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("source-filters-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Filter") {
                        // Choices equal to the defaults are no filter at all.
                        apply(MangaSourceFilter.changes(draft, from: defaults ?? []) == 0 ? [] : draft)
                        dismiss()
                    }.disabled(defaults == nil || loading).accessibilityIdentifier("source-filters-apply")
                }
            }
            .task {
                if let defaults { draft = applied.isEmpty ? defaults : applied } else { await load(keepChoices: true) }
            }
        }.tint(MangaStyle.accent)
    }

    private var form: some View {
        Form {
            if draft.isEmpty {
                Section { Text("This source has no search filters.").foregroundStyle(.secondary) }
            }
            ForEach(Array(sections.enumerated()), id: \.offset) { _, indices in
                Section {
                    ForEach(indices, id: \.self) { index in
                        MangaSourceFilterRow(filter: $draft[index])
                    }
                }
            }
            Section {
                Button("Reset", role: .destructive) { Task { await load(keepChoices: false) } }
                    .disabled(loading).accessibilityIdentifier("source-filters-reset")
            } footer: {
                Text("Reset reloads this source's filters and clears your choices. Some sources load their genre list from the website, so Reset can also show genres that did not load before.")
            }
            if loading { Section { ProgressView("Loading filters…") } }
            if let error, defaults != nil { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("source-filters-error") } }
        }.scrollContentBackground(.hidden).disabled(loading)
    }

    /// Separators start a new section, as dividers do in Mihon's sheet.
    private var sections: [[Int]] {
        var result: [[Int]] = [[]]
        for (index, filter) in draft.enumerated() {
            switch filter.kind {
            case .separator: if !(result.last?.isEmpty ?? true) { result.append([]) }
            case .unsupported: continue
            default: result[result.count - 1].append(index)
            }
        }
        return result.filter { !$0.isEmpty }
    }

    private func load(keepChoices: Bool) async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let sheet = try await extensions.filters(source)
            defaults = sheet
            draft = keepChoices && !applied.isEmpty ? applied : sheet
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// One filter row; groups and sorts open into their own choices.
struct MangaSourceFilterRow: View {
    @Binding var filter: MangaSourceFilter
    @State private var expanded = false

    var body: some View {
        switch filter.kind {
        case .header:
            Text(filter.name).font(.footnote).foregroundStyle(.secondary)
        case .separator, .unsupported:
            EmptyView()
        case .select:
            Picker(filter.name, selection: $filter.index) {
                ForEach(Array(filter.options.enumerated()), id: \.offset) { index, option in
                    Text(option).tag(index)
                }
            }.accessibilityIdentifier("source-filter-\(filter.name)")
        case .text:
            TextField(filter.name, text: $filter.text)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("source-filter-\(filter.name)")
        case .checkbox:
            Toggle(filter.name, isOn: $filter.checked).accessibilityIdentifier("source-filter-\(filter.name)")
        case .tristate:
            Button { filter.cycleTriState() } label: {
                HStack {
                    Image(systemName: triStateIcon).foregroundStyle(triStateColor).frame(width: 24)
                    Text(filter.name).foregroundStyle(Color.primary)
                    Spacer(minLength: 0)
                    Text(triStateLabel).font(.footnote).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityIdentifier("source-filter-\(filter.name)")
                .accessibilityValue(triStateLabel)
                .accessibilityHint("Switches between ignored, included and excluded")
        case .group:
            expander { if chosen > 0 { badge("\(chosen)") } }
            if expanded {
                ForEach(Array(filter.filters.indices), id: \.self) { index in
                    MangaSourceFilterRow(filter: $filter.filters[index]).padding(.leading, 16)
                }
            }
        case .sort:
            expander {
                if let sort = filter.sort, filter.options.indices.contains(sort.index) {
                    Text(filter.options[sort.index]).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if expanded {
                ForEach(Array(filter.options.enumerated()), id: \.offset) { index, option in
                    let direction = filter.sort?.index == index ? (filter.sort?.ascending == true ? "Ascending" : "Descending") : ""
                    Button { filter.chooseSort(index) } label: {
                        HStack {
                            Text(option).foregroundStyle(Color.primary)
                            Spacer(minLength: 0)
                            if !direction.isEmpty {
                                Image(systemName: direction == "Ascending" ? "arrow.up" : "arrow.down").foregroundStyle(MangaStyle.accent)
                            }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).padding(.leading, 16)
                        .accessibilityIdentifier("source-filter-\(filter.name)-\(option)").accessibilityValue(direction)
                }
            }
        }
    }

    /// A row that opens a group's or sort's choices below it.
    private func expander<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        Button { withAnimation(.snappy) { expanded.toggle() } } label: {
            HStack {
                Text(filter.name).foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                trailing()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(expanded ? 90 : 0))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityIdentifier("source-filter-\(filter.name)")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }
    private func badge(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 2)
            .background(MangaStyle.accent.opacity(0.22), in: Capsule()).foregroundStyle(MangaStyle.accent)
    }

    /// Children that are not at their resting state (checked, included,
    /// excluded, typed into or moved off the first option).
    private var chosen: Int {
        filter.filters.reduce(0) { count, child in
            switch child.kind {
            case .checkbox: count + (child.checked ? 1 : 0)
            case .tristate, .select: count + (child.index != 0 ? 1 : 0)
            case .text: count + (child.text.isEmpty ? 0 : 1)
            default: count
            }
        }
    }
    private var triStateIcon: String {
        switch filter.index {
        case MangaSourceFilter.included: "checkmark.square.fill"
        case MangaSourceFilter.excluded: "xmark.square.fill"
        default: "square"
        }
    }
    private var triStateColor: Color {
        switch filter.index {
        case MangaSourceFilter.included: .green
        case MangaSourceFilter.excluded: .red
        default: .secondary
        }
    }
    private var triStateLabel: String {
        switch filter.index {
        case MangaSourceFilter.included: "Included"
        case MangaSourceFilter.excluded: "Excluded"
        default: "Ignored"
        }
    }
}
