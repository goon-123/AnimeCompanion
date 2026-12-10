import XCTest
@testable import AnimeCore

final class MangaRuntimeIssueTests: XCTestCase {
    func testRuntimeAPIErrorIncludesOnlySafeHostIdentifiers() throws {
        let issue = try JSONDecoder().decode(MangaRuntimeIssue.self, from: Data(#"{"kind":"unsupportedAPI","api":"android.webkit.WebView"}"#.utf8))
        XCTAssertTrue(issue.localizedDescription.contains("android.webkit.WebView"))
        XCTAssertTrue(issue.localizedDescription.contains("Update AniNext"))
        for api in ["https://private.example?token=secret", "java.secret?token=secret", "guest.private.Token", "java..Secret", String(repeating: "java.", count: 100)] {
            XCTAssertFalse(MangaRuntimeIssue(kind: "unsupportedAPI", api: api).localizedDescription.contains(api))
        }
    }
    func testFailuresNameWhereTheyHappenedWithCodeIdentifiersOnly() throws {
        let npe = try JSONDecoder().decode(MangaRuntimeIssue.self, from: Data(#"{"kind":"sourceError","api":"java.lang.NullPointerException","location":"VizManga.chapterListParse via Intrinsics.checkNotNull"}"#.utf8))
        XCTAssertTrue(npe.localizedDescription.contains("(NullPointerException in VizManga.chapterListParse via Intrinsics.checkNotNull)"))
        let crash = MangaRuntimeIssue(kind: "runtimeGap", location: "coroutine_compat.rs:613")
        XCTAssertTrue(crash.localizedDescription.contains("(at coroutine_compat.rs:613)"))
        XCTAssertEqual(MangaFailureOrigin.of(crash), .aniNext)
        for location in ["https://a.example/x?token=1", "a b c", "/Users/me/src/x.rs:1", String(repeating: "A.b", count: 100)] {
            XCTAssertFalse(MangaRuntimeIssue(kind: "runtimeGap", location: location).localizedDescription.contains(location))
        }
    }
    func testExecutionLimitAndUnknownKindsHaveBoundedMessages() {
        XCTAssertTrue(MangaRuntimeIssue(kind: "executionLimit").localizedDescription.contains("execution limit"))
        XCTAssertTrue(MangaRuntimeIssue(kind: "sourceResponse").localizedDescription.contains("Open the source website"))
        XCTAssertEqual(MangaRuntimeIssue(kind: "private unknown message").errorDescription, MangaExtensionError.runtimeFailure.errorDescription)
    }
    func testWebsiteChecksFromHostOrExtensionAskForVerification() throws {
        let issue = try JSONDecoder().decode(MangaRuntimeIssue.self, from: Data(#"{"kind":"websiteVerification","api":null}"#.utf8))
        XCTAssertEqual(issue.errorDescription, MangaExtensionError.websiteVerification.errorDescription)
        XCTAssertTrue(MangaExtensionError.needsWebsiteVerification(issue))
        XCTAssertTrue(MangaExtensionError.needsWebsiteVerification(MangaExtensionError.websiteVerification))
        XCTAssertFalse(MangaExtensionError.needsWebsiteVerification(MangaExtensionError.runtimeFailure))
        XCTAssertFalse(MangaExtensionError.needsWebsiteVerification(MangaRuntimeIssue(kind: "sourceResponse")))
        XCTAssertFalse(MangaExtensionError.needsWebsiteVerification(URLError(.timedOut)))
    }
    func testNewKindsExplainWhoCanFixAFailureWithoutPrivateText() throws {
        let status = try JSONDecoder().decode(MangaRuntimeIssue.self, from: Data(#"{"kind":"httpStatus","api":null,"status":503}"#.utf8))
        XCTAssertTrue(status.localizedDescription.contains("HTTP 503 (temporarily unavailable)"))
        XCTAssertEqual(MangaFailureOrigin.of(status), .website)
        let gap = MangaRuntimeIssue(kind: "runtimeGap", api: "java.lang.NoSuchMethodError")
        XCTAssertTrue(gap.localizedDescription.contains("NoSuchMethodError"))
        let method = MangaRuntimeIssue(kind: "runtimeGap", api: "kotlin.time.Instant$Companion.fromEpochMilliseconds")
        XCTAssertTrue(method.localizedDescription.contains("(kotlin.time.Instant$Companion.fromEpochMilliseconds)"))
        let guest = MangaRuntimeIssue(kind: "runtimeGap", api: "eu.kanade.tachiyomi.extension.Private")
        XCTAssertFalse(guest.localizedDescription.contains("eu.kanade"))
        XCTAssertEqual(MangaFailureOrigin.of(gap), .aniNext)
        let said = MangaRuntimeIssue(kind: "sourceError", api: "java.lang.Exception", message: "Log in to read this chapter")
        XCTAssertEqual(said.errorDescription, "The source says: “Log in to read this chapter”")
        XCTAssertEqual(MangaFailureOrigin.of(said), .source)
        let leaked = MangaRuntimeIssue(kind: "sourceError", api: "eu.kanade.tachiyomi.extension.en.x.Locked", message: "see https://private.example/?token=1")
        XCTAssertFalse(leaked.localizedDescription.contains("private"))
        XCTAssertTrue(leaked.localizedDescription.contains("(Locked)"))
        XCTAssertEqual(MangaFailureOrigin.of(MangaRuntimeIssue(kind: "network")), .website)
        XCTAssertEqual(MangaFailureOrigin.of(MangaRuntimeIssue(kind: "sourceResponse")), .source)
        let refused = MangaRuntimeIssue(kind: "notOffered", api: "java.lang.UnsupportedOperationException", location: "i0.getSearchManga")
        XCTAssertEqual(MangaFailureOrigin.of(refused), .source)
        XCTAssertTrue(refused.searchNotOffered)
        XCTAssertTrue(refused.localizedDescription.hasPrefix("This source doesn’t offer this."))
        XCTAssertFalse(said.searchNotOffered)
        XCTAssertFalse(MangaRuntimeIssue(kind: "runtimeGap", api: "java.lang.UnsupportedOperationException").searchNotOffered)
        XCTAssertEqual(MangaFailureOrigin.of(MangaExtensionError.websiteVerification), .website)
        XCTAssertEqual(MangaFailureOrigin.of(MangaExtensionError.runtimeFailure), .unknown)
        XCTAssertEqual(MangaFailureOrigin.of(MangaExtensionError.privateAddress), .source)
        XCTAssertTrue(MangaExtensionError.privateAddress.localizedDescription.contains("extension settings"))
        XCTAssertEqual(MangaFailureOrigin.of(MangaExtensionError.requestLimit), .aniNext)
        XCTAssertTrue(MangaExtensionError.requestLimit.localizedDescription.contains("(\(MangaExtensionError.maxRequestsPerStep))"))
        // AniNext's step limit is ours; a website that stops answering is not.
        XCTAssertEqual(MangaFailureOrigin.of(MangaExtensionError.timeLimit), .aniNext)
        XCTAssertTrue(MangaExtensionError.timeLimit.localizedDescription.contains("(120 seconds)"))
        // A fatal runtime error now carries where it stopped the run.
        let stopped = MangaRuntimeIssue(kind: "runtimeGap", location: "y.i via Element.selectFirst")
        XCTAssertTrue(stopped.localizedDescription.contains("(at y.i via Element.selectFirst)"))
        XCTAssertEqual(MangaFailureOrigin.of(URLError(.timedOut)), .website)
        XCTAssertEqual(MangaFailureOrigin.of(URLError(.notConnectedToInternet)), .connection)
        XCTAssertEqual(MangaFailureOrigin.of(ServiceError.http(500)), .website)
    }
}
