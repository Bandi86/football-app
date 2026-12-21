import XCTest
import FootballAppCore
@testable import FootballApp

@MainActor
final class ForebetInsightViewTests: XCTestCase {
    private func makeInsight(afterKickoff: Bool = true) throws -> ForebetInsight {
        let json = """
        {
          "captured_at": "2026-12-20T18:00:00Z",
          "prediction_captured_at": "2026-12-20T10:00:00Z",
          "prediction_captured_after_kickoff": \(afterKickoff ? "true" : "false"),
          "detail_captured_at": "2026-12-20T18:00:00Z",
          "detail_captured_after_kickoff": true,
          "source_url": "https://www.forebet.com/en/football/matches/alpha-beta-9001",
          "match_id": "9001",
          "intro": "Alpha host Beta.",
          "intro_generated": true,
          "markets": [
            {"market": "1x2", "pick": "1", "prob_split": [50, 30, 20], "prob_pct": null,
             "line": null, "odd": 2.1, "predicted_score": "2 - 1", "avg_goals": 2.7,
             "coef": 1.9, "odds_detail": ["2.10", "3.20", "3.40"],
             "actual_score": "2-1", "hit": true, "actual": "2-1"}
          ],
          "hits": [{"market": "1x2", "hit": true, "actual": "2-1"}],
          "best_odds": {"1": 2.1, "X": 3.2, "2": 3.4},
          "odds_movement": {"1": "no", "X": "up", "2": "down"},
          "form": {"blocks": [{"title": "ALP Last 6 matches", "tabs": ["All"], "rows": [
            {"date": "2026-12-01", "home": "Alpha FC", "away": "Gamma", "score": "3 - 0",
             "ht": "1 - 0", "league_tag": "SA", "outcome": "W", "url": null}
          ]}]},
          "head_to_head": {"stats": ["Alpha FC 2 50%"], "rows": [
            {"date": "2025-01-01", "home": "Alpha FC", "away": "Beta FC", "score": "1 - 0",
             "ht": "0 - 0", "league_tag": "SA"}
          ]},
          "standings": [{"group": "Regular", "rows": [
            {"pos": "1", "team": "Alpha FC", "pts": "30", "gp": "12", "w": "10", "d": "0",
             "l": "2", "gf": "25", "ga": "10", "diff": "15"}
          ]}],
          "overall_stats": {"pl": {"h": "12", "a": "12"}},
          "trends": {"Alpha FC Trends": [{"type": "Undefeated", "recent": "5/5",
                                          "pct": "100%", "league": "SA", "text": "Alpha FC unbeaten"}]},
          "injuries": [{"team": "Alpha FC", "players": [{"player": "J. Doe (F)", "reason": "Knee", "until": "-"}]}],
          "team_form": [],
          "weather_temp": "18°",
          "venue": "Stadio X"
        }
        """
        return try APIDecoding.makeDecoder().decode(ForebetInsight.self, from: Data(json.utf8))
    }

    func testViewExposesForebetMarketsAndSource() throws {
        let insight = try makeInsight()
        let view = ForebetInsightView(insight: insight, homeName: "Alpha FC", awayName: "Beta FC")
        XCTAssertTrue(view.sourceLine.hasPrefix("Forebet · rögzítve"))
        XCTAssertEqual(view.marketLines.count, 1)
        XCTAssertEqual(view.marketLines.first?.title, "1X2")
        XCTAssertTrue(view.marketLines.first?.summary.contains("Tipp: 1") ?? false)
        XCTAssertTrue(view.hasPredictionWarning)
    }

    func testNoWarningWhenCapturedBeforeKickoff() throws {
        let insight = try makeInsight(afterKickoff: false)
        let view = ForebetInsightView(insight: insight, homeName: "Alpha FC", awayName: "Beta FC")
        XCTAssertFalse(view.hasPredictionWarning)
    }
}
