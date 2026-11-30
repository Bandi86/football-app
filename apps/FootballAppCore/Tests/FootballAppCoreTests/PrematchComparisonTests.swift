import XCTest
@testable import FootballAppCore

final class PrematchComparisonTests: XCTestCase {
    func testRowsShowBothExpectedAndActualValues() {
        let home = PrematchStats(matches: 5, withStats: 5, goalsForAvg: 1.4,
                                 xgForAvg: 1.26, cornersForAvg: 3.4)
        let away = PrematchStats(matches: 5, withStats: 3, goalsForAvg: 2.4,
                                 xgForAvg: 3.06, cornersForAvg: 8.67)
        let rows = PrematchComparison.rows(home: home, away: away,
                                           homeGoals: 3, awayGoals: 2,
                                           homeXg: 1.42, awayXg: 1.5,
                                           homeCorners: 4, awayCorners: 6,
                                           homeShots: nil, awayShots: nil,
                                           homeShotsOnTarget: nil, awayShotsOnTarget: nil,
                                           homeYellow: nil, awayYellow: nil,
                                           homeFouls: nil, awayFouls: nil)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].homeExpected, "1,40")
        XCTAssertEqual(rows[0].homeActual, "3")
        XCTAssertEqual(rows[1].awayActual, "1,50")
        XCTAssertTrue(rows[1].coverage?.contains("5/5") == true)
    }

    func testMissingActualIsDashNotZero() {
        let home = PrematchStats(matches: 5, goalsForAvg: 1.4)
        let away = PrematchStats(matches: 5, goalsForAvg: 2.4)
        let rows = PrematchComparison.rows(home: home, away: away,
                                           homeGoals: nil, awayGoals: nil,
                                           homeXg: nil, awayXg: nil,
                                           homeCorners: nil, awayCorners: nil,
                                           homeShots: nil, awayShots: nil,
                                           homeShotsOnTarget: nil, awayShotsOnTarget: nil,
                                           homeYellow: nil, awayYellow: nil,
                                           homeFouls: nil, awayFouls: nil)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].homeActual, "–")
    }

    func testNoStatsMeansNoRows() {
        XCTAssertTrue(PrematchComparison.rows(home: nil, away: nil, homeGoals: 3,
                                              awayGoals: 2, homeXg: nil, awayXg: nil,
                                              homeCorners: nil, awayCorners: nil,
                                           homeShots: nil, awayShots: nil,
                                           homeShotsOnTarget: nil, awayShotsOnTarget: nil,
                                           homeYellow: nil, awayYellow: nil,
                                           homeFouls: nil, awayFouls: nil).isEmpty)
    }
}
