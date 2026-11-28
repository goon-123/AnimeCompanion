import XCTest
@testable import AnimeCore

final class AppThemeTests: XCTestCase {
    func testPeachClassicDefaultsAndLegacyDefaultMigration() {
        let defaults = AppThemePreferences()
        XCTAssertEqual(defaults.accent, .peach)
        XCTAssertEqual(defaults.canvas, .classic)
        XCTAssertEqual(AppThemePreferences(saved: #"{"accent":"violet","canvas":"classic"}"#), defaults)
        XCTAssertEqual(AppThemePreferences(saved: #"{"accent":"peach","canvas":"plum","paletteRevision":1}"#), defaults)
        XCTAssertEqual(AppAccent.peach.hex(dark: true), AniNextPalette.peach)
        XCTAssertEqual(AppCanvas.plum.surface(dark: true), AniNextPalette.plum)
    }
    func testUpgradePreservesCustomThemesAndExplicitClassicSelection() {
        let saved = #"{"accent":"violet","canvas":"classic","customAccent":"AA44FF"}"#
        let custom = AppThemePreferences(saved: saved)
        XCTAssertEqual(custom.accent, .violet)
        XCTAssertEqual(custom.canvas, .classic)
        XCTAssertEqual(custom.customAccent, "AA44FF")
        let ocean = AppThemePreferences(saved: #"{"accent":"ocean","canvas":"midnight"}"#)
        XCTAssertEqual(ocean.accent, .ocean)
        XCTAssertEqual(ocean.canvas, .midnight)
        var classic = AppThemePreferences(); classic.accent = .violet; classic.canvas = .classic
        XCTAssertEqual(AppThemePreferences(saved: classic.saved), classic)
        var plum = AppThemePreferences(); plum.canvas = .plum
        XCTAssertEqual(AppThemePreferences(saved: plum.saved), plum)
        let previousCustom = AppThemePreferences(saved: #"{"accent":"peach","canvas":"plum","customAccent":"AA44FF","paletteRevision":1}"#)
        XCTAssertEqual(previousCustom.canvas, .plum)
        XCTAssertEqual(previousCustom.customAccent, "AA44FF")
    }
    func testDefaultAndCorruptPreferences() {
        XCTAssertEqual(AppThemePreferences(saved: nil), AppThemePreferences())
        XCTAssertEqual(AppThemePreferences(saved: "bad"), AppThemePreferences())
        XCTAssertNil(ThemeRGB(hex: "red"))
        XCTAssertNil(ThemeRGB(hex: "FFFFFFF"))
        XCTAssertEqual(ThemeRGB(hex: " #ab23cd ")?.hex, "AB23CD")
    }
    func testThemeRoundTripAndInvalidCustomColor() {
        var value = AppThemePreferences(); value.accent = .ocean; value.canvas = .midnight; value.customAccent = "FF4400"
        XCTAssertEqual(AppThemePreferences(saved: value.saved), value)
        value.customAccent = "invalid"
        XCTAssertNil(AppThemePreferences(saved: value.saved).customAccent)
        XCTAssertTrue(DeviceSyncPreferences.keys.contains(AppThemePreferences.storageKey))
    }
    func testSavedThemeIdentityIsStableAcrossReadsAndRoundTrips() {
        var value = AppThemePreferences(); value.accent = .ocean; value.canvas = .midnight; value.customAccent = "AA44FF"
        let expected = value.saved
        for _ in 0..<100 {
            XCTAssertEqual(value.saved, expected)
            XCTAssertEqual(AppThemePreferences(saved: expected).saved, expected)
        }
    }
    func testAllPresetsAndCustomAccentsStayReadableOnEveryCanvas() {
        for dark in [false, true] {
            for canvas in AppCanvas.allCases {
                for accent in AppAccent.allCases {
                    for custom in [nil, "000000", "FFFFFF", "777777", "00FF00", "FF0000"] as [String?] {
                        var value = AppThemePreferences(); value.canvas = canvas; value.accent = accent; value.customAccent = custom
                        let color = value.accentColor(dark: dark)
                        XCTAssertGreaterThanOrEqual(color.contrast(with: ThemeRGB(hex: canvas.background(dark: dark))!), 4.5)
                        XCTAssertGreaterThanOrEqual(color.contrast(with: ThemeRGB(hex: canvas.surface(dark: dark))!), 4.5)
                    }
                }
            }
        }
    }
}
