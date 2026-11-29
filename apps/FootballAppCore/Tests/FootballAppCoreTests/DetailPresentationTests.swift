import XCTest
@testable import FootballAppCore

final class DetailPresentationTests: XCTestCase {
    private func seasonStat(
        matches: Int? = nil, wins: Int? = nil, draws: Int? = nil, losses: Int? = nil,
        gf: Int? = nil, ga: Int? = nil, position: Int? = nil, rank: String? = nil,
        points: Int? = nil, cleanSheets: Int? = nil, assists: Int? = nil,
        possession: Double? = nil, rating: Double? = nil, goalsPerGame: Double? = nil
    ) -> InsightSeasonStat {
        InsightSeasonStat(
            matches: matches, wins: wins, draws: draws, losses: losses,
            goalsFor: gf, goalsAgainst: ga, goalsPerGame: goalsPerGame,
            goalsConcededPerGame: nil, position: position, rankLabel: rank, group: nil, source: nil,
            goalDifference: nil, points: points, cleanSheets: cleanSheets, assists: assists,
            possessionPct: possession, averageRating: rating)
    }

    func testSeasonRowsOnlyShowFieldsWithDataAndUseDashForMissingSide() {
        let home = seasonStat(matches: 12, gf: 24, ga: 11, rank: "3/20", cleanSheets: 4)
        let away = seasonStat(matches: 12, gf: 17, ga: 19, rank: "8/20")
        let rows = DetailPresentation.seasonRows(home: home, away: away)
        XCTAssertEqual(rows.first?.label, "Helyezés")
        XCTAssertEqual(rows.first?.home, "3/20")
        let clean = rows.first { $0.label == "Clean sheet" }
        XCTAssertEqual(clean?.home, "4")
        XCTAssertEqual(clean?.away, "–")
        XCTAssertFalse(rows.contains { $0.label == "Assziszt" })
    }

    func testSeasonRowsAreEmptyWithoutData() {
        XCTAssertTrue(DetailPresentation.seasonRows(home: nil, away: nil).isEmpty)
    }

    func testH2HMetricsCarryCoverageAndHideUnknownStats() {
        let summary = H2HSummary(
            matches: 5, withStats: 2, totalGoals: 13, bttsPct: 60,
            over25Pct: nil as Double?, cornersAvg: 9.8, cardsAvg: 4.8)
        let rows = DetailPresentation.h2hMetrics(summary)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].value, "13")
        XCTAssertEqual(rows[0].coverage, "5 meccs")
        XCTAssertEqual(rows[1].value, "60%")
        XCTAssertTrue(rows[2].coverage.contains("2/5"))
        XCTAssertFalse(rows.contains { $0.label == "2,5 felett" })
    }

    func testPrematchRowsGroupMetricsAndUseCoverage() {
        func stats(matches: Int, with: Int, xg: Double?) -> PrematchStats {
            PrematchStats(
                matches: matches, withStats: with, goalsFor: 7, goalsAgainst: 6,
                goalsForAvg: 1.4, goalsAgainstAvg: 1.2, xgFor: xg, xgAgainst: nil as Double?,
                xgForAvg: xg, xgAgainstAvg: nil as Double?, shotsForAvg: 12, shotsAgainstAvg: nil as Double?,
                shotsOnTargetForAvg: nil as Double?, cornersForAvg: 5, cornersAgainstAvg: nil as Double?,
                yellowForAvg: 2, yellowAgainstAvg: nil as Double?, redForAvg: nil as Double?, foulsForAvg: nil as Double?,
                bttsPct: 60, over25Pct: nil as Double?, cleanSheetPct: nil as Double?)
        }
        let rows = DetailPresentation.prematchRows(
            home: stats(matches: 5, with: 5, xg: 8.4),
            away: stats(matches: 5, with: 3, xg: nil))
        XCTAssertEqual(rows.first?.group, "Gólok")
        XCTAssertTrue(rows.contains { $0.label == "Szöglet / meccs" && $0.home == "5,00" })
        let xg = rows.first { $0.label == "Összes xG" }
        XCTAssertEqual(xg?.home, "8,40")
        XCTAssertEqual(xg?.away, "–")
        XCTAssertTrue(xg?.coverage.contains("5/5") == true)
        XCTAssertTrue(Set(rows.map { $0.group }).contains("Támadás"))
        XCTAssertTrue(DetailPresentation.prematchRows(home: nil, away: nil).isEmpty)
    }

    func testH2HMetricsWithoutSummaryAreEmpty() {
        XCTAssertTrue(DetailPresentation.h2hMetrics(nil).isEmpty)
    }
}
