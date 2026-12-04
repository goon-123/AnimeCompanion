import SwiftUI
import AnimeCore

/// Offered where a source fails: when the repository has a newer version of
/// its extension, update it in place and try again.
struct MangaSourceUpdateButton: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    let retry: () async -> Void
    private var update: MangaExtensionDescriptor? {
        guard let installed = extensions.installed(source.extensionID),
              let update = extensions.update(for: installed), update.supportsRuntime else { return nil }
        return update
    }
    var body: some View {
        if let update {
            Button {
                Task {
                    await extensions.install(update)
                    if extensions.error == nil { await retry() }
                }
            } label: {
                if extensions.installing == update.id { ProgressView() }
                else { Label("Update to \(update.versionName)", systemImage: "arrow.down.circle") }
            }
            .buttonStyle(.borderedProminent).tint(MangaStyle.accent).disabled(extensions.busy)
            .accessibilityHint("A newer version of this source may fix the problem")
            .accessibilityIdentifier("manga-source-update")
        }
    }
}
