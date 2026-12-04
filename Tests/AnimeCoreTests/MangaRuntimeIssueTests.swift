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
}
