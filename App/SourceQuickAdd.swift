import SwiftUI
import UIKit
import AnimeCore

// Holding a title in a source files it in Local without opening its page.

/// What the menu of a title still needs: a name, a yes, or the save's own question.
enum QuickAddRequest: Identifiable {
    case newCategory(MangaTitleReference), remove(MangaTitleReference), ask(SeriesSaveRequest)
    var id: String {
        switch self {
        case .newCategory(let title): return "new-" + title.id
        case .remove(let title): return "remove-" + title.id
        case .ask(let request): return request.id.uuidString
        }
    }
}

/// Local's categories, one tap away. A title that isn't saved yet is saved into
/// the chosen one; for a saved title they are switched on and off.
struct QuickAddMenu: View {
    let title: MangaTitleReference
    @Binding var request: QuickAddRequest?
    let said: (String) -> Void
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var store: SavedCategoryStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.stackNavigator) private var navigator
    var body: some View {
        // Every source of a linked series counts, as on its page.
        let ids = reading.memberIDs(of: title.id)
        let saved = reading.linkedSources(of: title.id).contains(where: \.saved)
        Section(saved ? "In Local" : "Add to Local") {
            ForEach(store.categories) { category in
                let included = saved && store.value.membership(of: ids, in: category.id) != .none
                Button {
                    guard saved else { add(to: [category.id], named: category.name); return }
                    store.set(ids, in: category.id, included: !included)
                    said(included ? "Taken out of \(category.name)" : "Added to \(category.name)")
                } label: { Label(category.name, systemImage: included ? "checkmark" : "folder") }
            }
            if !saved { Button("Uncategorized", systemImage: "tray") { add(to: [], named: "Local") } }
            Button("New category…", systemImage: "folder.badge.plus") { request = .newCategory(title) }
        }
        Section {
            Button("Open series", systemImage: "book") { navigator?.open(MangaTitleRoute(title: title)) }
            if saved { Button("Remove from Local…", systemImage: "bookmark.slash", role: .destructive) { request = .remove(title) } }
        }
    }
    private func add(to chosen: Set<UUID>, named name: String) {
        let mature = preferences.mangaBakaContent.allowsMatureSources
        Task {
            if let question = await reading.quickAdd(title, to: chosen, showMature: mature) { request = .ask(question) }
            else if reading.record(title.id)?.saved == true { said("Added to \(name)") }
        }
    }
}

extension MangaReadingStore {
    /// Saves `title` into `chosen`, or returns the duplicate question when it looks
    /// like a series that's already there. The categories are kept for its answer.
    func quickAdd(_ title: MangaTitleReference, to chosen: Set<UUID>, showMature: Bool) async -> SeriesSaveRequest? {
        await load()
        let found = Array(duplicates(of: title, showMature: showMature).prefix(6))
        guard found.isEmpty else {
            categories.assign(memberIDs(of: title.id), to: chosen)
            return .duplicate(DuplicateSaveRequest(title: title, chapters: [], matches: found.map(\.entry),
                details: Dictionary(found.map { ($0.entry.id, $0.match) }, uniquingKeysWith: { first, _ in first })))
        }
        await save(title, chapters: [], in: chosen)
        return nil
    }
}

/// Shows what `QuickAddMenu` asks, and says what it did.
private struct QuickAddQuestions: ViewModifier {
    @Binding var request: QuickAddRequest?
    @Binding var message: String?
    @EnvironmentObject private var reading: MangaReadingStore
    @EnvironmentObject private var store: SavedCategoryStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var name = ""
    private var naming: MangaTitleReference? { if case .newCategory(let title)? = request { return title }; return nil }
    private var removing: MangaTitleReference? { if case .remove(let title)? = request { return title }; return nil }
    private func shows(_ value: Bool) -> Binding<Bool> { Binding(get: { value }, set: { if !$0 { request = nil } }) }
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message { ActionMessage(text: message).padding(.bottom, 74).allowsHitTesting(false).accessibilityIdentifier("quick-add-message") }
            }
            .animation(AppMotion.content(reduceMotion), value: message)
            .sensoryFeedback(.success, trigger: message) { _, new in new != nil }
            .task(id: message) {
                guard let message else { return }
                UIAccessibility.post(notification: .announcement, argument: message)
                try? await Task.sleep(for: .seconds(2.2))
                if !Task.isCancelled { self.message = nil }
            }
            .alert("New category", isPresented: shows(naming != nil), presenting: naming) { title in
                TextField("Name", text: $name).accessibilityIdentifier("quick-add-name")
                Button("Add") { create(for: title) }
                Button("Cancel", role: .cancel) { name = "" }
            } message: { title in Text("“\(title.manga.title)” is saved in it.") }
            .confirmationDialog("Remove from Local?", isPresented: shows(removing != nil), titleVisibility: .visible, presenting: removing) { title in
                Button("Remove", role: .destructive) {
                    Task { await reading.unsaveSeries(title.id); message = "Removed from Local" }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("Reading progress is kept.") }
            .seriesSaveSheet(Binding(get: { if case .ask(let value)? = request { return value }; return nil }, set: { request = $0.map(QuickAddRequest.ask) }))
    }
    private func create(for title: MangaTitleReference) {
        let clean = SavedCategories.clean(name)
        name = ""
        guard let clean else { return }
        // A name that is taken already means that category.
        guard let category = store.categories.first(where: { $0.name.caseInsensitiveCompare(clean) == .orderedSame }) ?? store.create(clean) else { return }
        let ids = reading.memberIDs(of: title.id), mature = preferences.mangaBakaContent.allowsMatureSources
        guard !reading.linkedSources(of: title.id).contains(where: \.saved) else {
            store.set(ids, in: category.id, included: true); message = "Added to \(category.name)"
            return
        }
        Task {
            if let question = await reading.quickAdd(title, to: [category.id], showMature: mature) { request = .ask(question) }
            else if reading.record(title.id)?.saved == true { message = "Added to \(category.name)" }
        }
    }
}
extension View {
    func quickAddQuestions(_ request: Binding<QuickAddRequest?>, message: Binding<String?>) -> some View {
        modifier(QuickAddQuestions(request: request, message: message))
    }
}
