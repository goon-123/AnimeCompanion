import SwiftUI
import AnimeCore

/// The person's Saved series categories, kept on this device.
@MainActor
final class SavedCategoryStore: ObservableObject {
    @Published private(set) var value = SavedCategories()
    private let file: URL
    private let persistence = AppDataSession()

    init(file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent("SavedSeries", isDirectory: true).appendingPathComponent("categories.json")) {
        self.file = file
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(SavedCategories.self, from: data) {
            value = saved
        }
    }

    var categories: [SavedCategory] { value.categories }

    @discardableResult func create(_ name: String) -> SavedCategory? { change { $0.create(name) } }
    @discardableResult func rename(_ id: UUID, to name: String) -> Bool { change { $0.rename(id, to: name) } }
    func move(fromOffsets source: IndexSet, toOffset destination: Int) { change { $0.move(fromOffsets: source, toOffset: destination) } }
    func delete(_ id: UUID) { change { $0.delete(id) } }
    func set(_ ids: [String], in category: UUID, included: Bool) { change { $0.set(ids, in: category, included: included) } }
    /// Puts the series in exactly these categories.
    func assign(_ ids: [String], to chosen: Set<UUID>) { change { $0.assign(ids, to: chosen) } }
    /// Adds imported series to their backup categories; returns how many were created and assigned.
    func importBackup(_ plan: LibraryImportPlan, options: LibraryImportOptions) -> (created: Int, assigned: Int) {
        change { plan.apply(options, to: &$0) }
    }
    /// Puts categories back as they were before an import.
    func restore(_ previous: SavedCategories) { change { $0 = previous } }
    /// Categories from another device or a backup. Ones changed here meanwhile stay.
    func applyDeviceSync(expected: [String: Data], desired: [String: Data]) throws {
        func mine(_ values: [String: Data]) -> [String: Data] { values.filter { $0.key.hasPrefix("category.") || $0.key.hasPrefix("shelf.") } }
        let current = try DeviceSyncPayload.categoryValues(value)
        let next = try DeviceSyncPayload(values: DeviceSyncPayload.patch(current: current, expected: mine(expected), desired: mine(desired))).categories
        change { $0 = next }
    }
    /// Gives every source of a linked series the categories any of them had, so
    /// linking never takes a series out of a category.
    func merge(_ ids: [String]) {
        change { value in
            let shared = ids.reduce(into: Set<UUID>()) { $0.formUnion(value.assignments[$1] ?? []) }
            for category in shared { value.set(ids, in: category, included: true) }
        }
    }

    private func change<Result>(_ body: (inout SavedCategories) -> Result) -> Result {
        var next = value
        let result = body(&next)
        guard next != value else { return result }
        value = next
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try persistence.write(try JSONEncoder().encode(next), to: file)
        } catch {}
        return result
    }
}

/// Create, rename, reorder and delete categories.
struct SavedCategoryEditor: View {
    @EnvironmentObject private var store: SavedCategoryStore
    @Environment(\.dismiss) private var dismiss
    /// Saved series IDs, so each row can show how many series it holds.
    let savedIDs: Set<String>
    @State private var newName = ""
    @State private var renaming: SavedCategory?
    @State private var renameText = ""
    @State private var deleting: SavedCategory?
    @FocusState private var creating: Bool

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Theme.accent)
                    TextField("New category", text: $newName)
                        .focused($creating).submitLabel(.done).onSubmit(add)
                        .accessibilityIdentifier("saved-category-new-name")
                    if !newName.isEmpty {
                        Button("Add", action: add).fontWeight(.semibold).disabled(!canAdd)
                    }
                }
                if store.value.nameTaken(newName) {
                    Text("You already have a category with this name.").font(.caption).foregroundStyle(.orange)
                }
            } footer: {
                Text("A series can be in more than one category. Removing a category keeps its series saved.")
            }
            Section {
                ForEach(store.categories) { category in
                    Button {
                        renameText = category.name; renaming = category
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            Text(category.name).foregroundStyle(.primary)
                            Spacer()
                            Text("\(store.value.count(in: category.id, among: savedIDs))")
                                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityHint("Renames this category")
                        .contextMenu {
                            Button("Rename", systemImage: "pencil") { renameText = category.name; renaming = category }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = category }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = category }
                            Button("Rename", systemImage: "pencil") { renameText = category.name; renaming = category }.tint(.gray)
                        }
                }
                .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { offsets in
                    if let index = offsets.first { deleting = store.categories[index] }
                }
            } header: {
                if !store.categories.isEmpty { Text("Your categories") }
            } footer: {
                if !store.categories.isEmpty { Text("Tap a category to rename it. Drag to reorder.") }
            }
            SavedCategoryPreferenceSection()
        }
        .environment(\.editMode, .constant(store.categories.isEmpty ? .inactive : .active))
        .navigationTitle("Categories").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .alert("Rename category", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { category in
            TextField("Name", text: $renameText)
            Button("Save") { store.rename(category.id, to: renameText) }
                .disabled(SavedCategories.clean(renameText) == nil || store.value.nameTaken(renameText, except: category.id))
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { category in
            Button("Delete category", role: .destructive) { withAnimation { store.delete(category.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Series in this category stay in My Library → Local.") }
        .onAppear { if store.categories.isEmpty { creating = true } }
    }

    private var canAdd: Bool { SavedCategories.clean(newName) != nil && !store.value.nameTaken(newName) }
    private func add() {
        guard canAdd else { return }
        _ = withAnimation { store.create(newName) }
        newName = ""
        creating = true
    }
}

/// Put one or more saved series into categories.
struct SavedCategoryPicker: View {
    @EnvironmentObject private var store: SavedCategoryStore
    @Environment(\.dismiss) private var dismiss
    let seriesIDs: [String]
    var title: String = "Categories"

    var body: some View {
        List {
            Section {
                ForEach(store.categories) { category in
                    let membership = store.value.membership(of: seriesIDs, in: category.id)
                    CategoryChoiceRow(name: category.name, membership: membership) {
                        withAnimation(.snappy(duration: 0.2)) {
                            store.set(seriesIDs, in: category.id, included: membership != .all)
                        }
                    }
                }
            } footer: {
                if seriesIDs.count > 1 { Text("Changes apply to all \(seriesIDs.count) selected series.") }
            }
            Section {
                // A category made here starts with the series it was made for.
                NewCategoryRow { category in withAnimation { store.set(seriesIDs, in: category.id, included: true) } }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }

}

/// A category to tick, in every sheet that files series.
struct CategoryChoiceRow: View {
    let name: String
    let membership: SavedCategories.Membership
    var symbol: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title3)
                    .foregroundStyle(membership == .none ? Color.secondary : Theme.accent)
                    .contentTransition(.symbolEffect(.replace))
                Text(name).foregroundStyle(.primary)
                Spacer()
                if let symbol { Image(systemName: symbol).font(.subheadline).foregroundStyle(.tertiary) }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityAddTraits(membership == .all ? .isSelected : [])
            .accessibilityValue(membership == .some ? "Some selected series" : "")
    }
    private var icon: String {
        switch membership {
        case .all: return "checkmark.circle.fill"
        case .some: return "minus.circle.fill"
        case .none: return "circle"
        }
    }
}

/// Makes a category without leaving the sheet, and hands it to the caller.
struct NewCategoryRow: View {
    @EnvironmentObject private var store: SavedCategoryStore
    let created: (SavedCategory) -> Void
    @State private var name = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Theme.accent)
                TextField("New category", text: $name).submitLabel(.done).onSubmit(add)
                    .accessibilityIdentifier("category-new-name")
                if !name.isEmpty {
                    Button("Add", action: add).fontWeight(.semibold).buttonStyle(.borderless)
                        .disabled(SavedCategories.clean(name) == nil || store.value.nameTaken(name))
                        .accessibilityIdentifier("category-new-add")
                }
            }
            if store.value.nameTaken(name) {
                Text("You already have a category with this name.").font(.caption).foregroundStyle(StatusPalette.orange)
            }
        }
    }
    private func add() {
        guard let category = store.create(name) else { return }
        name = ""
        created(category)
    }
}

/// Category choices for one series, for context menus and the series options menu.
struct SavedCategoryMenu: View {
    @EnvironmentObject private var store: SavedCategoryStore
    /// Every source of the series, so a linked series moves as one.
    let seriesIDs: [String]
    let choose: () -> Void
    init(seriesID: String, choose: @escaping () -> Void) { seriesIDs = [seriesID]; self.choose = choose }
    init(seriesIDs: [String], choose: @escaping () -> Void) { self.seriesIDs = seriesIDs; self.choose = choose }
    var body: some View {
        Menu {
            ForEach(store.categories) { category in
                let included = store.value.membership(of: seriesIDs, in: category.id) != .none
                Button {
                    store.set(seriesIDs, in: category.id, included: !included)
                } label: {
                    if included { Label(category.name, systemImage: "checkmark") } else { Text(category.name) }
                }
            }
            if !store.categories.isEmpty { Divider() }
            Button("New category…", systemImage: "folder.badge.plus", action: choose)
        } label: {
            Label("Categories", systemImage: "folder")
        }
    }
}
