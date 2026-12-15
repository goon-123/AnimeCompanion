import XCTest
@testable import AnimeCore

final class LibraryGridLayoutTests: XCTestCase {
    func testAutomaticMatchesTheAdaptiveGrid() {
        // iPhone content width with the default 140 pt cover size: two per row, as before.
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 0, regular: false), 2)
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 0, regular: false, minimum: 100), 3)
        XCTAssertEqual(LibraryGridLayout.columns(width: 1140, preferred: 0, regular: true), 7)
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 0, regular: false, accessible: true), 1)
    }

    func testChosenCountsStayInRangeAndFitTheWidth() {
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 4, regular: false), 4)
        XCTAssertEqual(LibraryGridLayout.columns(width: 390, preferred: 9, regular: false), 5, "iPhone tops out at five")
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 5, regular: false), 4, "Covers never shrink below 64 pt")
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 1, regular: false), 2)
        XCTAssertEqual(LibraryGridLayout.columns(width: 1140, preferred: 8, regular: true), 8)
        XCTAssertEqual(LibraryGridLayout.columns(width: 300, preferred: 8, regular: true), 4, "A narrow iPad window fits fewer")
        XCTAssertEqual(LibraryGridLayout.columns(width: 350, preferred: 5, regular: false, accessible: true), 2)
        XCTAssertEqual(LibraryGridLayout.columns(width: 0, preferred: 5, regular: false), 2)
    }

    func testCardWidthAndPinchSteps() {
        XCTAssertEqual(LibraryGridLayout.cardWidth(width: 350, columns: 2), 168)
        XCTAssertEqual(LibraryGridLayout.pinched(from: 3, magnification: 1.3, regular: false), 2)
        XCTAssertEqual(LibraryGridLayout.pinched(from: 3, magnification: 0.7, regular: false), 4)
        XCTAssertNil(LibraryGridLayout.pinched(from: 3, magnification: 1.0, regular: false))
        XCTAssertNil(LibraryGridLayout.pinched(from: 2, magnification: 1.4, regular: false), "Can't go below the smallest count")
        XCTAssertNil(LibraryGridLayout.pinched(from: 10, magnification: 0.6, regular: true))
    }
}
