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
        return pending.count == 1 ? "\(pending[0].name) has an update" : "\(pending.count) source updates"
    }
    private var detail: String {
        if extensions.updatingAll { return extensions.updateProgress }
        if finished != nil {
            return pending.isEmpty ? "Your sources are on their latest versions." : "Some updates didn’t finish. Review them in Extensions."
        }
        guard pending.count > 1 else { return "Version \(pending.first?.versionName ?? "") is ready" }
        return pending.prefix(2).map(\.name).joined(separator: ", ") + (pending.count > 2 ? ", \(pending.count - 2) more" : "")
    }
    var body: some View {
        if visible {
            HStack(spacing: 6) {
                Button { reviewing = true } label: {
                    HStack(spacing: 14) {
                        Group {
                            if extensions.updatingAll { ProgressView() }
                            else { Image(systemName: finished != nil && pending.isEmpty ? "checkmark.circle" : "puzzlepiece.extension").font(.title3).foregroundStyle(Theme.accent) }
                        }.frame(width: 28).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text(detail).font(.footnote).foregroundStyle(.secondary)
                        }.lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(extensions.updatingAll || pending.isEmpty)
                    .accessibilityHint("Shows what is new").accessibilityIdentifier("home-extension-updates-review")
                if !extensions.updatingAll {
                    if !pending.isEmpty {
                        Button { updateAll() } label: {
                            Text("Update all").font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize().padding(.horizontal, 15).frame(minHeight: 44)
                                .background(Color.primary.opacity(0.16), in: Capsule()).contentShape(Capsule())
                        }.buttonStyle(.plain).disabled(extensions.busy).accessibilityIdentifier("home-extension-updates-all")
                    }
                    Button {
                        if finished != nil { finished = nil } else { dismissed = signature }
                    } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).frame(width: 40, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(finished != nil ? "Close" : "Hide until new updates")
                        .accessibilityIdentifier("home-extension-updates-dismiss")
                }
            }
            .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 9).panelBackground(20).padding(.horizontal, -4)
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
