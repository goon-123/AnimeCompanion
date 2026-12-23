import SwiftUI
import AnimeCore

/// What a save still needs from the person. Every Save button goes through
/// `MangaReadingStore.beginSave` and shows this with `seriesSaveSheet`.
enum SeriesSaveRequest: Identifiable {
    /// It looks like a series that's already saved.
    case duplicate(DuplicateSaveRequest)
    /// Its categories.
    case categories(SeriesCategoryRequest)
    var id: UUID {
        switch self {
        case .duplicate(let value): return value.id
        case .categories(let value): return value.id
        }
    }
}

struct SeriesCategoryRequest: Identifiable {
    let id = UUID()
    let title: MangaTitleReference
    var chapters: [SourceMangaChapter] = []
    /// The person already said it isn't a duplicate.
    var confirmed = false
    /// Already saved: the sheet edits its categories and can remove it.
    var saved = false
}

extension MangaReadingStore {
    var categoryPreference: SavedCategoryPreference {
        SavedCategoryPreference(saved: UserDefaults.standard.string(forKey: SavedCategoryPreference.storageKey))
    }
    /// Every source of the series, so a linked series is filed as one.
    func memberIDs(of id: String) -> [String] {
        let ids = linkedSources(of: id).map(\.id)
        return ids.contains(id) ? ids : [id] + ids
    }

    /// Saves `title`, or returns what to ask first: whether it's a duplicate, or
    /// its categories. With `keepsSave`, the title is saved before its categories
    /// are asked for, so closing the sheet doesn't undo what was just linked.
    func beginSave(_ title: MangaTitleReference, chapters: [SourceMangaChapter], cover: UInt64?, showMature: Bool,
                   keepsSave: Bool = false) async -> SeriesSaveRequest? {
        let alreadySaved = linkedSources(of: title.id).contains(where: \.saved)
        let found = Array(duplicates(of: title, cover: cover, showMature: showMature).prefix(6))
        guard found.isEmpty else {
            return .duplicate(DuplicateSaveRequest(title: title, chapters: chapters, matches: found.map(\.entry),
                details: Dictionary(found.map { ($0.entry.id, $0.match) }, uniquingKeysWith: { first, _ in first })))
        }
        if alreadySaved {
            await save(title, saved: true, chapters: chapters)
            return nil
        }
        if categoryPreference.asks && !keepsSave { return .categories(SeriesCategoryRequest(title: title, chapters: chapters)) }
        await save(title, chapters: chapters, in: startingCategories(for: title.id))
        return categoryPreference.asks && record(title.id)?.saved == true
            ? .categories(SeriesCategoryRequest(title: title, chapters: chapters, saved: true)) : nil
    }

    func startingCategories(for id: String) -> Set<UUID> {
        categories.value.starting(for: memberIDs(of: id), preference: categoryPreference)
    }

    /// Saves a series into its categories. They're set first, so it shows up in
    /// the right ones the moment it's in the library.
    func save(_ title: MangaTitleReference, chapters: [SourceMangaChapter], in chosen: Set<UUID>, confirmed: Bool = false) async {
        categories.assign(memberIDs(of: title.id), to: chosen)
        await save(title, saved: true, chapters: chapters, confirmed: confirmed)
    }
}

extension View {
    /// Shows whatever a save still needs: the duplicate question or the category sheet.
    func seriesSaveSheet(_ request: Binding<SeriesSaveRequest?>) -> some View {
        sheet(item: request) { value in
            switch value {
            case .duplicate(let duplicate): DuplicateSaveSheet(request: duplicate)
            case .categories(let choice): SaveSeriesSheet(request: choice).presentationDetents([.medium, .large])
            }
        }
    }
}

/// Files a series while saving it, or changes the categories of a saved one.
/// Nothing is saved until Save.
struct SaveSeriesSheet: View {
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var store: SavedCategoryStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SavedCategoryPreference.storageKey) private var preferenceJSON = ""
    let request: SeriesCategoryRequest
    @State private var chosen: Set<UUID>?
    @State private var quick = false
    @State private var working = false
    @State private var failed = false
    @State private var confirmingRemoval = false

    /// Read once the sheet is up; until the first tap it follows the library.
    private var selection: Set<UUID> {
        if let chosen { return chosen.intersection(store.categories.map(\.id)) }
        let ids = reading.memberIDs(of: request.title.id)
        guard request.saved else { return reading.startingCategories(for: request.title.id) }
        return ids.reduce(into: Set<UUID>()) { $0.formUnion(store.value.assignments[$1] ?? []) }
    }

    var body: some View {
        let selection = selection
        AppNavigationStack {
            List {
                Section { summary(selection) }
                Section {
                    CategoryChoiceRow(name: "Uncategorized", membership: selection.isEmpty ? .all : .none, symbol: "tray") {
                        withAnimation(.snappy(duration: 0.2)) { chosen = [] }
                    }.accessibilityIdentifier("save-series-uncategorized")
                    ForEach(store.categories) { category in
                        CategoryChoiceRow(name: category.name, membership: selection.contains(category.id) ? .all : .none, symbol: "folder") {
                            withAnimation(.snappy(duration: 0.2)) { chosen = selection.symmetricDifference([category.id]) }
                        }.accessibilityIdentifier("save-series-category-" + category.name)
                    }
                    NewCategoryRow { category in
                        withAnimation(.snappy(duration: 0.2)) { chosen = selection.union([category.id]) }
                    }
                } header: { Text("Categories") } footer: {
                    Text(store.categories.isEmpty ? "Make a category such as Weekly or Finished, or save without one."
                                                  : "Choose one or more. You can change them at any time.")
                }
                if request.saved {
                    Section {
                        Button("Remove from saved", systemImage: "bookmark.slash", role: .destructive) { confirmingRemoval = true }
                            .accessibilityIdentifier("save-series-remove")
                            .confirmationDialog("Remove from saved?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
                                Button("Remove", role: .destructive, action: remove)
                                Button("Cancel", role: .cancel) {}
                            } message: { Text("Reading progress is kept.") }
                    }
                } else {
                    Section {
                        Toggle("Always save here without asking", isOn: $quick).tint(Theme.accent)
                            .accessibilityIdentifier("save-series-quick")
                    } footer: { Text("Change this in My Library, under Categories.") }
                }
                if failed {
                    Section { Text(reading.error ?? "This series couldn't be saved. Try again.").font(.subheadline).foregroundStyle(StatusPalette.orange) }
                }
            }
            .navigationTitle(request.saved ? "Saved series" : "Save series").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(working) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(request.saved ? "Done" : "Save") { commit(selection) }.fontWeight(.semibold).disabled(working)
                        .accessibilityIdentifier("save-series-confirm")
                }
            }
        }
        .interactiveDismissDisabled(working)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func summary(_ selection: Set<UUID>) -> some View {
        HStack(spacing: 14) {
            MangaCover(title: request.title, width: 48).frame(width: 48, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(request.title.manga.title).font(.headline).lineLimit(2)
                Text(request.title.source.name).font(.caption).foregroundStyle(.secondary)
                Text(store.categories.filter { selection.contains($0.id) }.map(\.name).joined(separator: ", ").ifEmpty("Uncategorized"))
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(2)
            }
        }.accessibilityElement(children: .combine)
    }

    private func commit(_ selection: Set<UUID>) {
        if request.saved {
            store.assign(reading.memberIDs(of: request.title.id), to: selection)
            dismiss()
            return
        }
        working = true; failed = false
        Task {
            await reading.save(request.title, chapters: request.chapters, in: selection, confirmed: request.confirmed)
            working = false
            guard reading.record(request.title.id)?.saved == true else { failed = true; return }
            if quick { preferenceJSON = SavedCategoryPreference(asks: false, defaults: selection).saved }
            dismiss()
        }
    }
    private func remove() {
        let id = request.title.id
        Task { await reading.unsaveSeries(id) }
        dismiss()
    }
}

/// How new series are saved, where categories are managed.
struct SavedCategoryPreferenceSection: View {
    @EnvironmentObject private var store: SavedCategoryStore
    @AppStorage(SavedCategoryPreference.storageKey) private var preferenceJSON = ""
    private var preference: SavedCategoryPreference { SavedCategoryPreference(saved: preferenceJSON) }
    var body: some View {
        let known = store.categories.filter { preference.defaults.contains($0.id) }
        Section {
            Toggle("Ask for categories when saving", isOn: Binding(get: { preference.asks }, set: { on in change { $0.asks = on } }))
                .tint(Theme.accent).settingsAnchor(.saveCategories).accessibilityIdentifier("saved-category-ask")
            if !store.categories.isEmpty {
                Menu {
                    ForEach(store.categories) { category in
                        Button {
                            change { $0.defaults.formSymmetricDifference([category.id]) }
                        } label: {
                            if preference.defaults.contains(category.id) { Label(category.name, systemImage: "checkmark") } else { Text(category.name) }
                        }
                    }
                } label: {
                    LabeledContent("Default categories") {
                        Text(known.isEmpty ? "Uncategorized" : known.map(\.name).joined(separator: ", ")).lineLimit(1)
                    }.contentShape(Rectangle())
                }.foregroundStyle(.primary).accessibilityIdentifier("saved-category-defaults")
            }
        } header: { Text("New series") } footer: {
            Text(preference.asks ? "The default categories start selected each time you save."
                                 : "New series are saved to the default categories right away.")
        }
    }
    private func change(_ body: (inout SavedCategoryPreference) -> Void) {
        var next = preference; body(&next); preferenceJSON = next.saved
    }
}
