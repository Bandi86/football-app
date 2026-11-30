import XCTest
@testable import FootballAppCore

final class ResearchPresentationTests: XCTestCase {
    private func date(_ s: String) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return f.date(from: s)!
    }

    func testStampNamesSourceAndHungarianTime() {
        let text = ResearchPresentation.stamp(source: "fotmob", capturedAt: date("2026-11-27T18:42:00Z"))
        XCTAssertTrue(text.contains("FotMob"))
        XCTAssertTrue(text.contains("27."))
        XCTAssertTrue(text.contains("19:42"))
    }

    func testResearchSourceIsNotPrintedTwice() {
        let text = ResearchPresentation.stamp(source: "research",
                                              capturedAt: date("2026-11-27T18:42:00Z"))
        XCTAssertEqual(text, "Research · rögzítve 2026. 11. 27. 19:42")
    }

    func testUnknownSourceIsNotDropped() {
        let text = ResearchPresentation.stamp(source: "uj_forras", capturedAt: date("2026-11-27T18:42:00Z"))
        XCTAssertTrue(text.contains("uj_forras"))
    }

    func testStandingUsesOnlyPresentFields() {
        let s = InsightStanding(position: 4, points: 21, played: 12, goalDifference: 7,
                                 record: "W3 D1 L0", team: "Chelsea")
        XCTAssertEqual(ResearchPresentation.standingRow(s),
                       "4. · Chelsea · 21 pont · 12 m · +7 · W3 D1 L0")
        XCTAssertEqual(ResearchPresentation.standingRow(nil), "–")
    }

    func testStreakOmitsMissingCounters() {
        XCTAssertEqual(ResearchPresentation.streak(H2HStreak(noWin: 3, noCleanSheet: nil)),
                       "győzelem nélkül: 3")
        XCTAssertEqual(ResearchPresentation.streak(nil), "nincs rögzített streak")
    }

    func testPollLineHandlesBothShapes() {
        let q = FanPollQuestion(market: nil, question: "Győz?", fact: "58%")
        XCTAssertEqual(ResearchPresentation.pollLine(q), "Győz?: 58%")
    }

    func testMarketSummaryUsesOnlyTheCountAndSource() {
        let i = InsightOdds(marketsSource: "fotmob", observedAt: nil,
                            byBookmaker: nil, marketsRaw: ["1x2": [:], "btts": [:]])
        XCTAssertEqual(ResearchPresentation.marketSummary(i), "2 piac · FotMob")
        XCTAssertEqual(ResearchPresentation.marketSummary(nil), "nincs rögzített piac")
    }

    func testVenueUsesOnlyPresentFields() {
        let v = InsightVenue(name: "Stadium", city: "London", country: nil,
                             capacity: 40_000, surface: "grass", coordinates: nil)
        XCTAssertEqual(ResearchPresentation.venueText(v),
                       "Stadium · London · 40000 férőhely · grass")
        XCTAssertEqual(ResearchPresentation.venueText(nil), "–")
    }
}
