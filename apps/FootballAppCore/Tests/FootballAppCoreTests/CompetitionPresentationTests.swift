import XCTest
@testable import FootballAppCore

final class CompetitionPresentationTests: XCTestCase {
    private func info(matches: Int = 10) -> CompetitionInfo {
        CompetitionInfo(
            competitionId: UUID(), name: "Premier League",
            countryCode: "GB-ENG", countryName: "Anglia",
            tier: 1, priority: 6, logo: nil, seasonLabel: "2026/27",
            matches: matches, goals: 27, bttsMatches: 4,
            homeWins: 5, draws: 2, awayWins: 3
        )
    }

    func testMetricsUseTheReportedMatchCount() {
        let rows = CompetitionPresentation.metrics(info())
        XCTAssertEqual(rows.first?.value, "10")
        let perGame = rows.first { $0.label == "Gól / meccs" }
        XCTAssertEqual(perGame?.value, "2,70")
        let btts = rows.first { $0.label == "BTTS" }
        XCTAssertEqual(btts?.value, "40%")
        let decided = rows.first { $0.label == "Eredményes" }
        XCTAssertEqual(decided?.value, "10/10")
    }

    func testEmptySeasonDoesNotProduceFakePercentages() {
        let rows = CompetitionPresentation.metrics(info(matches: 0))
        XCTAssertTrue(rows.allSatisfy { $0.value == "–" || $0.value == "0" })
    }

    func testTeamRecordDerivesPointsAndGoalDifference() {
        let team = CompetitionTeam(teamId: UUID(), name: "Arsenal", logo: nil,
                                   played: 5, wins: 3, draws: 1, losses: 1,
                                   goalsFor: 9, goalsAgainst: 4)
        XCTAssertEqual(CompetitionPresentation.teamPoints(team), 10)
        XCTAssertEqual(CompetitionPresentation.teamGoalDiff(team), 5)
        XCTAssertEqual(CompetitionPresentation.goalDiffText(5), "+5")
        XCTAssertEqual(CompetitionPresentation.goalDiffText(-2), "-2")
    }
}
