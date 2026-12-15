import XCTest
@testable import FootballAppCore

final class DetailTabItemTests: XCTestCase {
    func testDefaultsHaveNoBadgeAndAreEnabled() {
        let item = DetailTabItem(id: "overview", title: "Áttekintés")
        XCTAssertEqual(item.accessibilityLabel, "Áttekintés")
        XCTAssertNil(item.countText)
        XCTAssertTrue(item.isEnabled)
        XCTAssertNil(item.symbol)
    }

    func testKnownCountAppearsInBadgeAndLabel() {
        let item = DetailTabItem(id: "matches", title: "Meccsek", count: 12)
        XCTAssertEqual(item.countText, "12")
        XCTAssertEqual(item.accessibilityLabel, "Meccsek, 12 elem")
    }

    func testZeroIsARealKnownCount() {
        let item = DetailTabItem(id: "standings", title: "Tabella", count: 0)
        XCTAssertEqual(item.countText, "0")
        XCTAssertEqual(item.accessibilityLabel, "Tabella, 0 elem")
    }

    func testDisabledItemKeepsItsTitle() {
        let item = DetailTabItem(id: "lineups", title: "Felállás", isEnabled: false)
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.accessibilityLabel, "Felállás")
    }
}
