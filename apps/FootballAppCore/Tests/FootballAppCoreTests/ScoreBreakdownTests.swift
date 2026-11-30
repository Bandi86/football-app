import XCTest
@testable import FootballAppCore

final class ScoreBreakdownTests: XCTestCase {
    func testRegularMatchShowsFinalAndHalfTime() {
        let b = ScoreBreakdown.make(status: "finished", homeFt: 3, awayFt: 2,
                                    homeHt: 1, awayHt: 0, homeEt: nil, awayEt: nil,
                                    homePens: nil, awayPens: nil, decidedBy: "ft")
        XCTAssertEqual(b?.finalText, "3 – 2")
        XCTAssertEqual(b?.finishLabel, "FT")
        XCTAssertEqual(b?.halfTimeText, "Félidő 1–0")
        XCTAssertNil(b?.extraText)
    }

    func testExtraTimeIncludesBothPeriodsAndTheLabel() {
        let b = ScoreBreakdown.make(status: "finished", homeFt: 1, awayFt: 1,
                                    homeHt: 0, awayHt: 0, homeEt: 2, awayEt: 1,
                                    homePens: nil, awayPens: nil, decidedBy: "et")
        XCTAssertEqual(b?.finalText, "2 – 1")
        XCTAssertEqual(b?.finishLabel, "ET")
        XCTAssertEqual(b?.extraText, "120' 2–1")
    }

    func testPenaltiesShowAllThreeNumbers() {
        let b = ScoreBreakdown.make(status: "finished", homeFt: 2, awayFt: 2,
                                    homeHt: 1, awayHt: 1, homeEt: 2, awayEt: 2,
                                    homePens: 4, awayPens: 3, decidedBy: "pens")
        XCTAssertEqual(b?.extraText, "120' 2–2 · 11-esek 4–3")
        XCTAssertEqual(b?.finishLabel, "11-ES")
        XCTAssertTrue(b?.accessibilityText.contains("Félidő 1–1") == true)
    }

    func testVoidStatusesAndMissingScoreAreNotFinal() {
        XCTAssertNil(ScoreBreakdown.make(status: "canceled", homeFt: 2, awayFt: 1,
                                         homeHt: nil, awayHt: nil, homeEt: nil, awayEt: nil,
                                         homePens: nil, awayPens: nil, decidedBy: nil))
        XCTAssertNil(ScoreBreakdown.make(status: "finished", homeFt: nil, awayFt: nil,
                                         homeHt: nil, awayHt: nil, homeEt: nil, awayEt: nil,
                                         homePens: nil, awayPens: nil, decidedBy: nil))
    }
}
