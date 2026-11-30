import XCTest
@testable import FootballAppCore

final class TeamPresentationTests: XCTestCase {
    private func info(played: Int = 10, w: Int = 6, d: Int = 2, l: Int = 2,
                      gf: Int = 21, ga: Int = 9) -> TeamInfo {
        TeamInfo(teamId: UUID(), name: "Arsenal", countryCode: "GB",
                 countryName: "Anglia", gender: "male", branch: "senior",
                 logo: nil, elo: 1900, played: played, wins: w, draws: d,
                 losses: l, goalsFor: gf, goalsAgainst: ga)
    }

    func testMetricsDerivePointsRatesAndGoalDifference() {
        let rows = TeamPresentation.metrics(info())
        XCTAssertEqual(rows[1].value, "20")
        XCTAssertEqual(rows[2].value, "60%")
        XCTAssertEqual(rows[5].value, "2,10")
        XCTAssertEqual(rows[7].value, "+12")
    }

    func testEmptyRecordDoesNotProduceFakeRates() {
        let rows = TeamPresentation.metrics(info(played: 0, w: 0, d: 0, l: 0, gf: 0, ga: 0))
        XCTAssertEqual(rows[0].value, "0")
        XCTAssertTrue(rows.dropFirst().allSatisfy { $0.value == "–" || $0.value == "0" })
    }
}
