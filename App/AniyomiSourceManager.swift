import SwiftUI
import AnimeCore

/// One scoped manager; repository input never changes or dismisses the stream picker.
struct AniyomiSourceManager: View {
    @ObservedObject var store: UnifiedExtensionStore
    @EnvironmentObject private var preferences: AppStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var runtime = AnymeXRuntime.shared
    @State private var browse = false
    @State private var query = ""
    @State private var repository = ""
    @State private var validation: String?
    @State private var removing: String?
    private var manager: UnifiedExtensionManager? { store.snapshot.managers.first { $0.id == AniyomiSourceSelection.managerID } }
    private var sources: [UnifiedExtensionSource] {
        AniyomiSourceSelection.sources(in: browse ? store.snapshot.available : store.snapshot.installed, includeAdult: preferences.includeAdult)
            .filter { query.isEmpty || $0.label.localizedCaseInsensitiveContains(query) || ($0.lang ?? "").localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        AppNavigationStack {
            List {
                if store.busy { Section { ProgressView(store.status) } }
                if let error = store.error ?? validation ?? manager?.error {
                    Section { Text(error).font(.subheadline).foregroundStyle(.orange) }
                }
                Section {
                    Picker("Sources", selection: $browse) {
                        Text("Installed").tag(false)
                        Text("Browse").tag(true)
                    }.pickerStyle(.segmented)
                    if sources.isEmpty && !store.busy {
                        Text(browse ? "Add an Aniyomi repository below, then refresh to find sources." : "No installed Aniyomi anime sources. Use Browse to install one.").foregroundStyle(.secondary)
                    }
                    ForEach(sources) { source in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(source.label).font(.headline)
                                Text([source.lang?.uppercased(), source.version].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if browse {
                                Button("Install") { Task { await store.mutate("install", source: source) } }.buttonStyle(.bordered)
                            } else {
                                NavigationLink { ExtensionSourcePreferencesView(source: source).environmentObject(store) } label: {
                                    Image(systemName: source.hasUpdate == true ? "arrow.down.circle" : "slider.horizontal.3").frame(width: 44, height: 44)
                                }.accessibilityLabel("Settings for " + source.label)
                            }
                        }.disabled(store.busy)
                    }
                }
                Section("Repositories") {
                    ForEach(Array((manager?.repositories.filter { $0.type == .anime } ?? []).enumerated()), id: \.offset) { _, repo in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(repo.name ?? "Aniyomi repository")
                                Text(repo.url).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Button(role: .destructive) { removing = repo.url } label: { Image(systemName: "trash").frame(width: 44, height: 44) }.buttonStyle(.borderless).disabled(store.busy)
                                .accessibilityLabel("Remove repository")
                        }
                    }
                    DisclosureGroup("Add repository") {
                        TextField("Paste Aniyomi repository URL", text: $repository).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("aniyomi-repository-url")
                        Button("Add repository") { Task { await addRepository() } }.disabled(store.busy || repository.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("aniyomi-add-repository")
                    }
                }
                Section {
                    NavigationLink("Runtime notices") {
                        ScrollView {
                            Text(Bundle.main.url(forResource: "ExtensionRuntimeNotices", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "Runtime notices are included in the device release.")
                                .font(.caption).textSelection(.enabled).padding()
                        }.navigationTitle("Runtime notices").navigationBarTitleDisplayMode(.inline)
                    }
                    Text("Only Aniyomi anime sources appear here. Installed sources from the earlier extension build are reused when their saved data is still on this device.").font(.caption).foregroundStyle(.secondary)
                }
            }.navigationTitle("Aniyomi sources").navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, prompt: "Source or language")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { Task { await store.update("refresh", ["manager": AniyomiSourceSelection.managerID]) } } label: { Image(systemName: "arrow.clockwise") }
                            .disabled(store.busy).accessibilityLabel("Refresh Aniyomi sources")
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.disabled(store.busy) }
                }
                .task { await store.update("snapshot") }
                .confirmationDialog("Remove repository?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                    Button("Remove repository", role: .destructive) {
                        guard let url = removing else { return }; removing = nil
                        Task { await store.update("removeRepo", ["manager": AniyomiSourceSelection.managerID, "type": "anime", "url": url]) }
                    }
                } message: { Text("Installed sources are kept.") }
                .sheet(item: $runtime.website, onDismiss: { runtime.finishWebsite() }) { ExtensionWebsiteSessionView(request: $0) }
                .interactiveDismissDisabled(store.busy)
        }.tint(Theme.accent)
    }
    private func addRepository() async {
        let text = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host != nil, url.user == nil, url.password == nil else {
            validation = "Paste the HTTPS repository link supplied by its maintainer."; return
        }
        validation = nil
        if await store.update("addRepo", ["manager": AniyomiSourceSelection.managerID, "type": "anime", "url": text]) { repository = ""; browse = true }
    }
}
