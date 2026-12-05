import SwiftUI
import UIKit
import AnimeCore

/// What a source check needs: the same calls the reader makes.
@MainActor
protocol MangaSourceChecking: MangaCatalogLoading {
    func book(_ title: MangaTitleReference) async throws -> MangaBook
    func pages(_ source: MangaSourceReference, chapter: SourceMangaChapter) async throws -> [SourceMangaImage]
    func imageData(_ source: MangaSourceReference, image: SourceMangaImage) async throws -> Data
}
extension MangaExtensionStore: MangaSourceChecking {}

/// Reads one series from a source the way the reader does, and reports the
/// first step that fails: popular list, series (details and chapters), one
/// chapter's pages, and that chapter's first image. It runs only when asked,
/// on the reader's own network and website session.
@MainActor
final class MangaSourceCheck: ObservableObject {
    enum Stage: String, CaseIterable, Identifiable {
        case catalog, series, pages, image
        var id: String { rawValue }
        var title: String {
            switch self {
            case .catalog: "Popular list"
            case .series: "Series details and chapters"
            case .pages: "Chapter pages"
            case .image: "First page image"
            }
        }
    }
    enum Outcome: Equatable {
        case waiting, running, passed(String), failed(String), verification, skipped
    }
    private struct Failure: LocalizedError { let errorDescription: String? }
    /// Titles tried in turn when one has no chapters.
    static let titleAttempts = 3

    @Published private(set) var outcomes: [Stage: Outcome] = [:]
    @Published private(set) var running = false
    @Published private(set) var finished = false
    /// Who can fix the step that failed, once a check has failed.
    @Published private(set) var origin: MangaFailureOrigin?
    func outcome(_ stage: Stage) -> Outcome { outcomes[stage] ?? .waiting }
    var needsVerification: Bool { outcomes.values.contains(.verification) }
    var allPassed: Bool {
        Stage.allCases.allSatisfy { stage in
            if case .passed = outcome(stage) { return true }
            return false
        }
    }

    func run(_ source: MangaSourceReference, using store: any MangaSourceChecking,
             imageSize: (Data) -> CGSize? = { UIImage(data: $0)?.size }) async {
        guard !running else { return }
        running = true; finished = false; outcomes = [:]; origin = nil
        defer { running = false }
        var stage = Stage.catalog
        do {
            outcomes[.catalog] = .running
            let page = try await store.browse(extensionID: source.extensionID, sourceID: source.sourceID,
                                              mode: "popular", query: "", page: 1, filters: [])
            guard !page.mangas.isEmpty else { throw Failure(errorDescription: "The source listed no titles.") }
            outcomes[.catalog] = .passed(page.mangas.count == 1 ? "1 title" : "\(page.mangas.count) titles")

            stage = .series; outcomes[.series] = .running
            var found: MangaBook?
            for manga in page.mangas.prefix(Self.titleAttempts) {
                let book = try await store.book(MangaTitleReference(source: source, manga: manga))
                try Task.checkCancellation()
                found = book
                if !book.chapters.isEmpty { break }
            }
            // The oldest chapter is the one most often free to read.
            guard let book = found, let chapter = book.chapters.last else {
                throw Failure(errorDescription: "None of the first \(min(page.mangas.count, Self.titleAttempts)) titles listed any chapters.")
            }
            outcomes[.series] = .passed("“\(book.manga.title)”, \(book.chapters.count == 1 ? "1 chapter" : "\(book.chapters.count) chapters")")

            stage = .pages; outcomes[.pages] = .running
            let images = try await store.pages(source, chapter: chapter)
            guard let first = images.min(by: { $0.index < $1.index }) else {
                throw Failure(errorDescription: "“\(chapter.name)” has no pages.")
            }
            outcomes[.pages] = .passed("“\(chapter.name)”, \(images.count == 1 ? "1 page" : "\(images.count) pages")")

            stage = .image; outcomes[.image] = .running
            let data = try await store.imageData(source, image: first)
            guard let size = imageSize(data) else {
                throw Failure(errorDescription: "The first page downloaded (\(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))) but is not an image the app can show.")
            }
            outcomes[.image] = .passed("\(Int(size.width)) × \(Int(size.height))")
            finished = true
        } catch is CancellationError {
            outcomes = [:]
        } catch {
            if Task.isCancelled { outcomes = [:]; return }
            outcomes[stage] = MangaExtensionError.needsWebsiteVerification(error) ? .verification : .failed(error.localizedDescription)
            // An empty list, chapter or image comes from what the website sent.
            origin = error is Failure ? .source : MangaFailureOrigin.of(error)
            for later in Stage.allCases.drop(while: { $0 != stage }).dropFirst() { outcomes[later] = .skipped }
            finished = true
        }
    }
}

struct MangaSourceCheckView: View {
    @EnvironmentObject private var extensions: MangaExtensionStore
    let source: MangaSourceReference
    @StateObject private var check = MangaSourceCheck()

    var body: some View {
        Form {
            Section {
                Text("Reads one series from \(source.name) the way the reader does: the popular list, one series' details and chapters, its oldest chapter's pages and the first page image. This sends about five requests to the website, only when you run it.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section {
                ForEach(MangaSourceCheck.Stage.allCases) { stage in row(stage) }
            }
            Section {
                Button(check.running ? "Checking…" : (check.finished ? "Check again" : "Run check")) {
                    Task {
                        await check.run(source, using: extensions)
                        // Counts toward "Check sources" results too.
                        if let record = check.record(extensionVersion: extensions.installed(source.extensionID)?.descriptor.versionName) {
                            MangaSourceCheckHistory().save(record, for: source.id)
                        }
                    }
                }.disabled(check.running).accessibilityIdentifier("source-check-run")
            } footer: {
                if check.needsVerification {
                    Text("The website asks for verification. Close settings, tap the globe button on the source's page and complete the check there, then run this again.")
                } else if check.finished, !check.allPassed, let origin = check.origin {
                    Text("\(origin.title): \(origin.explanation)").accessibilityIdentifier("source-check-origin")
                } else if check.finished && check.allPassed {
                    Text("Every step worked. This source reads in AniNext.").accessibilityIdentifier("source-check-passed")
                }
            }
        }.scrollContentBackground(.hidden).background(Theme.background)
            .navigationTitle("Check this source").navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ stage: MangaSourceCheck.Stage) -> some View {
        let outcome = check.outcome(stage)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Group {
                switch outcome {
                case .running: ProgressView()
                case .passed: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                case .verification: Image(systemName: "shield.lefthalf.filled").foregroundStyle(.orange)
                case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
                case .waiting: Image(systemName: "circle").foregroundStyle(.secondary)
                }
            }.frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(stage.title)
                if let detail = detail(outcome) {
                    Text(detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("source-check-\(stage.rawValue)")
        .accessibilityValue(label(outcome))
    }
    private func detail(_ outcome: MangaSourceCheck.Outcome) -> String? {
        switch outcome {
        case .passed(let text), .failed(let text): text
        case .verification: "The website asked for verification."
        case .skipped: "Not reached."
        case .waiting, .running: nil
        }
    }
    private func label(_ outcome: MangaSourceCheck.Outcome) -> String {
        switch outcome {
        case .waiting: "Not run"
        case .running: "Running"
        case .passed: "Passed"
        case .failed: "Failed"
        case .verification: "Needs verification"
        case .skipped: "Skipped"
        }
    }
}
