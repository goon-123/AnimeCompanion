import SwiftUI
import AnimeCore

/// Home notice for newer versions of installed manga extensions, found by the
/// launch-time repository check. Dismissing it hides it until a different set
/// of updates arrives.
struct HomeExtensionUpdatesBanner: View {
    static let dismissedKey = "home.extensionUpdates.dismissed"
    @EnvironmentObject private var extensions: MangaExtensionStore
    @EnvironmentObject private var contentPreferences: AppStore
    @AppStorage(HomeExtensionUpdatesBanner.dismissedKey) private var dismissed = ""
    @State private var reviewing = false
    @State private var finished: String?
    private var pending: [MangaExtensionDescriptor] {
        extensions.availableUpdates(includeAdult: contentPreferences.mangaBakaContent.allowsMatureSources)
    }
    private var signature: String { pending.map { "\($0.id)@\($0.versionCode)" }.sorted().joined(separator: ",") }
    private var visible: Bool {
        guard !extensions.loading else { return false }
        return extensions.updatingAll || finished != nil || (!pending.isEmpty && signature != dismissed)
    }
    private var title: String {
        if extensions.updatingAll { return "Updating sources…" }
        if let finished { return finished }
        return pending.count == 1 ? "\(pending[0].name) has an update" : "\(pending.count) source updates available"
    }
    private var detail: String {
        if extensions.updatingAll { return extensions.updateProgress }
        if finished != nil {
            return pending.isEmpty ? "Your sources are on their latest versions." : "Some updates didn’t finish. Review them in Extensions."
        }
        let names = pending.prefix(3).map { "\($0.name) \($0.versionName)" }.joined(separator: " · ")
        let more = pending.count > 3 ? " +\(pending.count - 3) more" : ""
        return names + more + "\nUpdates can fix sources that stopped loading."
    }
    var body: some View {
        if visible {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: finished != nil && pending.isEmpty ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                        .font(.title2).foregroundStyle(MangaStyle.accent).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if !extensions.updatingAll {
                        Button {
                            if finished != nil { finished = nil } else { dismissed = signature }
                        } label: {
                            Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 32, height: 32)
                        }.buttonStyle(.plain).foregroundStyle(.secondary)
                            .accessibilityLabel(finished != nil ? "Close" : "Hide until new updates")
                            .accessibilityIdentifier("home-extension-updates-dismiss")
                    }
                }
                if extensions.updatingAll {
                    ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                } else if !pending.isEmpty {
                    HStack(spacing: 10) {
                        Button("Update all", systemImage: "arrow.down.circle") { updateAll() }
                            .buttonStyle(.borderedProminent).tint(MangaStyle.accent).disabled(extensions.busy)
                            .accessibilityIdentifier("home-extension-updates-all")
                        Button("Review") { reviewing = true }.buttonStyle(.bordered)
                            .accessibilityIdentifier("home-extension-updates-review")
                    }.font(.subheadline.weight(.semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .companionPanel(padding: 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home-extension-updates")
            .sheet(isPresented: $reviewing) { MangaExtensionSheet() }
        }
    }
    private func updateAll() {
        Task {
            let count = pending.count
            await extensions.updateAll(includeAdult: contentPreferences.mangaBakaContent.allowsMatureSources)
            finished = pending.isEmpty ? (count == 1 ? "Source updated" : "\(count) sources updated") : "Updates finished"
        }
    }
}
