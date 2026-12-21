import XCTest
@testable import FootballAppCore

final class ForebetInsightTests: XCTestCase {
    private let json = """
    {
      "captured_at": "2026-12-20T20:00:00Z",
      "source": "research",
      "forebet": {
        "captured_at": "2026-12-20T18:00:00Z",
        "prediction_captured_at": "2026-12-20T10:00:00Z",
        "prediction_captured_after_kickoff": false,
        "detail_captured_at": "2026-12-20T18:00:00Z",
        "detail_captured_after_kickoff": true,
        "source_url": "https://www.forebet.com/en/football/matches/alpha-beta-9001",
        "match_id": "9001",
        "intro": "Alpha host Beta in Serie A.",
        "intro_generated": true,
        "markets": [
          {"market": "1x2", "pick": "1", "prob_split": [50, 30, 20], "prob_pct": null,
           "line": null, "odd": 2.1, "predicted_score": "2 - 1", "avg_goals": 2.7,
           "coef": 1.9, "odds_detail": ["2.10", "3.20", "3.40"],
           "actual_score": "2-1", "hit": true, "actual": "2-1"}
        ],
        "hits": [{"market": "1x2", "hit": true, "actual": "2-1", "computed_at": "2026-12-20T20:00:00Z"}],
        "best_odds": {"1": 2.1, "X": 3.2, "2": 3.4},
        "odds_movement": {"1": "no", "X": "up", "2": "down"},
        "form": {"blocks": [
          {"title": "ALP Last 6 matches", "tabs": ["All"], "rows": [
            {"date": "2026-12-01", "home": "Alpha FC", "away": "Gamma", "score": "3 - 0",
             "ht": "1 - 0", "league_tag": "SA", "outcome": "W", "url": null}
          ]}
        ]},
        "head_to_head": {
          "stats": ["Alpha FC 2 50%", "Draw 1 25%", "Beta FC 1 25%"],
          "rows": [{"date": "2025-01-01", "home": "Alpha FC", "away": "Beta FC",
                    "score": "1 - 0", "ht": "0 - 0", "league_tag": "SA"}]
        },
        "standings": [{"group": "Regular", "rows": [
          {"pos": "1", "team": "Alpha FC", "pts": "30", "gp": "12", "w": "10", "d": "0",
           "l": "2", "gf": "25", "ga": "10", "diff": "15"}
        ]}],
        "overall_stats": {"pl": {"h": "12", "a": "12"}},
        "trends": {"Alpha FC Trends": [{"type": "Undefeated", "recent": "5/5",
                                        "pct": "100%", "league": "SA", "text": "Alpha FC unbeaten"}]},
        "injuries": [{"team": "Alpha FC", "players": [{"player": "J. Doe (F)", "reason": "Knee", "until": "-"}]}],
        "team_form": [{"side": "home", "form": "W", "position": "1", "trend": "up",
                       "captured_at": "2026-12-20T18:00:00Z"}],
        "weather_temp": "18°",
        "venue": "Stadio X"
      }
    }
    """

    func testDecodesForebetBlockFromInsightJSON() throws {
        let insight = try APIDecoding.makeDecoder().decode(MatchInsight.self, from: Data(json.utf8))
        let forebet = try XCTUnwrap(insight.forebet)
        XCTAssertEqual(forebet.matchId, "9001")
        XCTAssertEqual(forebet.predictionCapturedAfterKickoff, false)
        XCTAssertEqual(forebet.detailCapturedAfterKickoff, true)
        XCTAssertEqual(forebet.introGenerated, true)
        XCTAssertEqual(forebet.markets.count, 1)
        XCTAssertEqual(forebet.markets[0].pick, "1")
        XCTAssertEqual(forebet.markets[0].probSplit, [50, 30, 20])
        XCTAssertEqual(forebet.markets[0].hit, true)
        XCTAssertEqual(forebet.markets[0].coef, 1.9)
        XCTAssertEqual(forebet.hits.first?.actual, "2-1")
        XCTAssertEqual(forebet.bestOdds?.one, 2.1)
        XCTAssertEqual(forebet.oddsMovement?.x, "up")
        XCTAssertEqual(forebet.form?.blocks.first?.rows.first?.outcome, "W")
        XCTAssertEqual(forebet.headToHead?.rows.first?.score, "1 - 0")
        XCTAssertEqual(forebet.standings.first?.rows.first?.team, "Alpha FC")
        XCTAssertEqual(forebet.overallStats?["pl"]?.h, "12")
        XCTAssertEqual(forebet.trends?["Alpha FC Trends"]?.first?.type, "Undefeated")
        XCTAssertEqual(forebet.injuries.first?.players.first?.reason, "Knee")
        XCTAssertEqual(forebet.teamForm?.first?.form, "W")
        XCTAssertEqual(forebet.weatherTemp, "18°")
        XCTAssertEqual(forebet.venue, "Stadio X")
    }

    func testOldInsightWithoutForebetDecodesAsNil() throws {
        let old = """
        {"captured_at": "2026-12-20T20:00:00Z", "source": "research", "prediction": {"model": "poisson_v1"}}
        """
        let insight = try APIDecoding.makeDecoder().decode(MatchInsight.self, from: Data(old.utf8))
        XCTAssertNil(insight.forebet)
        XCTAssertEqual(insight.prediction?.model, "poisson_v1")
    }

    func testMarketTitlesAndSummary() {
        let keys = ["1x2", "score", "ou25", "ht_1x2", "htft", "btts",
                    "double_chance", "asian_handicap", "cards", "corners"]
        XCTAssertEqual(ForebetPresentation.marketTitle("1x2"), "1X2")
        XCTAssertEqual(ForebetPresentation.marketTitle("score"), "Pontos eredmény")
        XCTAssertEqual(ForebetPresentation.marketTitle("ou25"), "Over/Under 2.5")
        XCTAssertEqual(ForebetPresentation.marketTitle("ht_1x2"), "Félidő 1X2")
        XCTAssertEqual(ForebetPresentation.marketTitle("htft"), "Félidő/végeredmény")
        XCTAssertEqual(ForebetPresentation.marketTitle("btts"), "Mindkét csapat szerez")
        XCTAssertEqual(ForebetPresentation.marketTitle("double_chance"), "Kétesély")
        XCTAssertEqual(ForebetPresentation.marketTitle("asian_handicap"), "Ázsiai hendikep")
        XCTAssertEqual(ForebetPresentation.marketTitle("cards"), "Kártyák")
        XCTAssertEqual(ForebetPresentation.marketTitle("corners"), "Szögletek")
        XCTAssertEqual(ForebetPresentation.marketTitle("goalscorers"), "Gólszerzők")
        for key in keys {
            XCTAssertNotEqual(ForebetPresentation.marketTitle(key), key)
        }
        let market = ForebetMarket(
            market: "1x2", pick: "1", probSplit: [50, 30, 20], probPct: nil,
            predictedScore: "2 - 1", avgGoals: 2.7, coef: 1.9,
            oddsDetail: ["2.10", "3.20", "3.40"], line: nil, odd: 2.1,
            actualScore: "2-1", hit: true, actual: "2-1")
        let summary = ForebetPresentation.marketSummary(market)
        XCTAssertTrue(summary.contains("Tipp: 1"), summary)
        XCTAssertTrue(summary.contains("50/30/20"), summary)
        XCTAssertTrue(summary.contains("Forebet szorzó"), summary)
        XCTAssertTrue(summary.contains("talált · 2-1"), summary)
        let missed = ForebetMarket(
            market: "1x2", pick: "1", probSplit: [50, 30, 20], probPct: nil,
            predictedScore: nil, avgGoals: nil, coef: 1.85, oddsDetail: nil,
            line: nil, odd: nil, actualScore: "0-1", hit: false, actual: nil)
        let missedSummary = ForebetPresentation.marketSummary(missed)
        XCTAssertTrue(missedSummary.contains("nem talált · 0-1"), missedSummary)
        XCTAssertTrue(missedSummary.contains("Forebet szorzó: 1.85"), missedSummary)
        let empty = ForebetMarket(
            market: "cards", pick: nil, probSplit: nil, probPct: nil,
            predictedScore: nil, avgGoals: nil, coef: nil, oddsDetail: nil,
            line: nil, odd: nil, actualScore: nil, hit: nil, actual: nil)
        XCTAssertEqual(ForebetPresentation.marketSummary(empty), "–")
    }

    func testSourceLabelStampAndWarning() {
        XCTAssertEqual(DetailPresentation.sourceLabel("forebet"), "Forebet")
        let date = Date(timeIntervalSince1970: 1_797_780_000)
        XCTAssertTrue(ForebetPresentation.sourceStamp(capturedAt: date).hasPrefix("Forebet · rögzítve"))
        XCTAssertEqual(ForebetPresentation.sourceStamp(capturedAt: nil), "Forebet · rögzítés nélkül")
        let after = ForebetInsight(
            capturedAt: date, predictionCapturedAt: date, predictionCapturedAfterKickoff: true,
            detailCapturedAt: date, detailCapturedAfterKickoff: false, sourceUrl: nil,
            matchId: "1", intro: nil, introGenerated: nil, markets: [], hits: [],
            bestOdds: nil, oddsMovement: nil, form: nil, headToHead: nil, standings: [],
            overallStats: nil, trends: nil, injuries: [], teamForm: nil,
            weatherTemp: nil, venue: nil)
        XCTAssertNotNil(ForebetPresentation.captureWarning(after))
        let before = ForebetInsight(
            capturedAt: date, predictionCapturedAt: date, predictionCapturedAfterKickoff: false,
            detailCapturedAt: date, detailCapturedAfterKickoff: false, sourceUrl: nil,
            matchId: "1", intro: nil, introGenerated: nil, markets: [], hits: [],
            bestOdds: nil, oddsMovement: nil, form: nil, headToHead: nil, standings: [],
            overallStats: nil, trends: nil, injuries: [], teamForm: nil,
            weatherTemp: nil, venue: nil)
        XCTAssertNil(ForebetPresentation.captureWarning(before))
    }

    func testMarketDisplayKnowsForebetKeys() {
        XCTAssertEqual(MarketDisplay.title(for: "ou25"), "Over/Under 2.5")
        XCTAssertEqual(MarketDisplay.title(for: "htft"), "Félidő/végeredmény")
        XCTAssertEqual(MarketDisplay.title(for: "asian_handicap"), "Ázsiai hendikep")
        XCTAssertEqual(MarketDisplay.title(for: "cards"), "Kártyák")
        XCTAssertEqual(MarketDisplay.title(for: "corners"), "Szögletek")
        XCTAssertEqual(MarketDisplay.title(for: "goalscorers"), "Gólszerzők")
        XCTAssertEqual(MarketDisplay.title(for: "score"), "Pontos eredmény")
    }
}
