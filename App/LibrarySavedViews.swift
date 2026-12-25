import SwiftUI
import AnimeCore

/// All's saved views: a search, status, order and layout under one name. Kept
/// in the library controls.
struct LibrarySavedViewsPage: View {
    @ObservedObject var page: LibraryPageState
    @AppStorage(LibraryViewPresets.storageKey) private var saved = ""
    @AppStorage("combined.library.sort") private var sort = ReadingLibrarySort.title.rawValue
    @AppStorage("combined.library.ascending") private var ascending = true
    private var layout = SeriesLayoutChoice(.libraryAll)
    @State private var naming = false
    @State private var name = ""
    init(page: LibraryPageState) { self.page = page }
    private var presets: LibraryViewPresets { LibraryViewPresets(saved: saved) }

    var body: some View {
        List {
            Section {
                ForEach(presets.items) { preset in
                    Button { apply(preset) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(preset.name).foregroundStyle(.primary)
                                Text(summary(preset)).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            if isShown(preset) { Image(systemName: "checkmark").foregroundStyle(Theme.accent).accessibilityLabel("Shown now") }
                        }.contentShape(Rectangle())
                    }
                }.onDelete { offsets in
                    var value = presets
                    for id in offsets.map({ presets.items[$0].id }) { value.remove(id) }
                    saved = value.saved
                }
                Button("Save current view", systemImage: "bookmark.badge.plus") { name = ""; naming = true }
                    .disabled(presets.items.count >= LibraryViewPresets.limit).accessibilityIdentifier("library-save-view")
            } footer: {
                Text(presets.items.count >= LibraryViewPresets.limit ? "You have \(LibraryViewPresets.limit) saved views, the most there can be. Remove one to save another."
                     : "A saved view remembers your search, status, order and layout in All. It doesn’t change any library entries.")
            }
        }
        .navigationTitle("Saved views").navigationBarTitleDisplayMode(.inline).toolbar(.visible, for: .navigationBar)
        .toolbar { if !presets.items.isEmpty { ToolbarItem(placement: .topBarTrailing) { EditButton() } } }
        .alert("Save library view", isPresented: $naming) {
            TextField("View name", text: $name)
            Button("Save") {
                var value = presets
                if value.add(.init(name: name, query: page.query, status: page.combined.rawValue, sort: sort, ascending: ascending, layout: layout.mode.rawValue)) { saved = value.saved }
            }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: { Text("Remembers your search, status, sorting and layout. It doesn’t change any library entries.") }
        .accessibilityIdentifier("library-saved-views-page")
    }
    private func summary(_ preset: LibraryViewPreset) -> String {
        let status = CombinedLibraryStatus(rawValue: preset.status) ?? .all
        return [status == .all ? "Everything" : status.label, preset.sort, preset.query.isEmpty ? nil : "“\(preset.query)”"].compactMap { $0 }.joined(separator: " · ")
    }
    private func isShown(_ preset: LibraryViewPreset) -> Bool {
        preset.query == page.query && preset.status == page.combined.rawValue && preset.sort == sort && preset.ascending == ascending && preset.layout == layout.mode.rawValue
    }
    private func apply(_ value: LibraryViewPreset) {
        sort = value.sort; ascending = value.ascending; layout.mode = SeriesLayoutMode(rawValue: value.layout) ?? layout.mode
        // The iPhone's shelves show every list, so a view opens on a page of its own.
        if PhoneDesign.isOn && !page.isList { page.opens = (value.status, value.query); page.controls = false; return }
        page.combined = CombinedLibraryStatus(rawValue: value.status) ?? .active
        page.query = value.query; page.searching = !value.query.isEmpty
        page.controls = false
    }
}
