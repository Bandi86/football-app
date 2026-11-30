import XCTest
@testable import FootballAppCore

final class PrematchComparisonTests: XCTestCase {
    func testRowsShowBothExpectedAndActualValues() {
        let home = PrematchStats(matches: 5, withStats: 5,
                                 xgMatches: 5, cornersMatches: 3,
                                 goalsForAvg: 1.4, xgForAvg: 1.26, cornersForAvg: 3.4)
        let away = PrematchStats(matches: 5, withStats: 3,
                                 xgMatches: 3, cornersMatches: 5,
                                 goalsForAvg: 2.4, xgForAvg: 3.06, cornersForAvg: 8.67)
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

    /// Minden mutatónál látszik, hány meccsből számoltunk — nem csak xG-nél.
    /// A szögletnél a hazai 3/5, a vendég 5/5, mindkettő fel van tüntetve.
    func testEveryStatRowShowsItsOwnCoverage() {
        let home = PrematchStats(matches: 5,
                                 xgMatches: 5, shotsMatches: 4, cornersMatches: 3,
                                 cardsMatches: 2, foulsMatches: 5,
                                 xgForAvg: 1.2, shotsForAvg: 11.0,
                                 cornersForAvg: 3.4, yellowForAvg: 1.5, foulsForAvg: 12.0)
        let away = PrematchStats(matches: 5,
                                 xgMatches: 3, shotsMatches: 5, cornersMatches: 5,
                                 cardsMatches: 5, foulsMatches: 5,
                                 xgForAvg: 2.0, shotsForAvg: 16.0,
                                 cornersForAvg: 8.0, yellowForAvg: 2.0, foulsForAvg: 16.0)
        let rows = PrematchComparison.rows(home: home, away: away,
                                           homeGoals: nil, awayGoals: nil,
                                           homeXg: 1.4, awayXg: 2.2,
                                           homeCorners: 4, awayCorners: 6,
                                           homeShots: 12, awayShots: 15,
                                           homeShotsOnTarget: nil, awayShotsOnTarget: nil,
                                           homeYellow: 2, awayYellow: 1,
                                           homeFouls: 11, awayFouls: 17)
        let byLabel: [String: PrematchVsActualRow] = Dictionary(
            uniqueKeysWithValues: rows.map { ($0.label, $0) })
        XCTAssertTrue(byLabel["xG"]?.coverage?.contains("3/5") == true)
        XCTAssertTrue(byLabel["Szöglet"]?.coverage?.contains("3/5") == true)
        XCTAssertTrue(byLabel["Szöglet"]?.coverage?.contains("5/5") == true)
        XCTAssertTrue(byLabel["Sárga lap"]?.coverage?.contains("2/5") == true)
        XCTAssertTrue(byLabel["Lövés"]?.coverage?.contains("4/5") == true)
        XCTAssertTrue(rows.allSatisfy { $0.coverage != nil },
                      "minden megjelenített átlaghoz tartozzon coverage")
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
