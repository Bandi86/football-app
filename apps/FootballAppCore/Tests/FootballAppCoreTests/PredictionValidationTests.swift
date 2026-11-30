import XCTest
@testable import FootballAppCore

final class PredictionValidationTests: XCTestCase {
    func testResearchAndShadowChecksAreSeparated() {
        let research = MatchPrediction(
            model: "poisson_v1",
            expectedGoals: PredictionGoals(home: 1.42, away: 1.5, total: 2.92),
            winProbabilityPct: PredictionProbabilities(home: 36, draw: 25, away: 39),
            mostLikelyScore: PredictionScore(home: 1, away: 1, probabilityPct: 12),
            note: nil)
        let shadow = ShadowPrediction(
            modelVersion: "dixon-coles-eb-v1",
            asOf: Date(timeIntervalSince1970: 0),
            quality: "ok", home: 0.42, draw: 0.27, away: 0.31,
            fairHome: 2.38, fairDraw: 3.7, fairAway: 3.22,
            over25: 0.55, under25: 0.45, bttsYes: 0.5, bttsNo: 0.5)
        let rows = PredictionValidation.checks(
            research: research, shadow: shadow,
            homeGoals: 3, awayGoals: 2
        )
        XCTAssertEqual(rows.count, 5)
        let researchPick = rows.first { $0.source == "Research modell" && $0.label == "1X2 favorit" }
        XCTAssertEqual(researchPick?.verdict, "nem talált")
        let shadowHits = rows.filter { $0.source == "Shadow modell" && $0.verdict == "talált" }
        XCTAssertFalse(shadowHits.isEmpty)
    }

    func testMissingActualResultProducesNoChecks() {
        XCTAssertTrue(PredictionValidation.checks(research: nil, shadow: nil,
                                                  homeGoals: nil, awayGoals: nil).isEmpty)
    }
}
