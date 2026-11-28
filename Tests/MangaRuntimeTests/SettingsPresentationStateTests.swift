import XCTest
import AnimeCore
@testable import AnimeCompanion

final class SettingsPresentationStateTests: XCTestCase {
    @MainActor func testRepeatedPresentationRequestKeepsTheActivePath() {
        let session = AppNavigationStore()
        session.settings.open()
        session.settings.path.append("appearance")
        session.settings.open()
        XCTAssertTrue(session.settingsPresented)
        XCTAssertEqual(session.settings.path.count, 1)
    }

    @MainActor func testAccountSelectionIsAppliedOnceAfterDismissal() {
        let state = SettingsPresentationState()
        state.open(); state.path.append("account")
        state.select(.mangaBaka)
        XCTAssertFalse(state.isPresented)
        XCTAssertEqual(state.didDismiss(), .mangaBaka)
        XCTAssertTrue(state.path.isEmpty)
        XCTAssertNil(state.didDismiss())
    }

    @MainActor func testAccountSheetFinishesDismissingBeforeSettingsOpens() {
        let state = SettingsPresentationState()
        state.requestFromAccounts()
        XCTAssertFalse(state.isPresented)
        state.accountsDidDismiss()
        XCTAssertTrue(state.isPresented)
        state.path.append("appearance")
        state.accountsDidDismiss()
        XCTAssertEqual(state.path.count, 1)
    }
}
