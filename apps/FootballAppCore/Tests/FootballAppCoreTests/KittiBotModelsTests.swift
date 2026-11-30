import XCTest
@testable import FootballAppCore

final class KittiBotModelsTests: XCTestCase {
    private let sample = """
    {
      "date": "2026-11-28",
      "status": "ready",
      "portfolio": 5000.0,
      "day_profit": 0.0,
      "drawdown": 0.0,
      "rule_version": "kittybot-2026-11-29.1",
      "slips": [{
        "slip_id": "24f990bb-d4a4-4b4a-8254-b97da001ab63",
        "slip": {
          "date": "2026-11-28",
          "legs": [{
            "match_id": "01a1fc05-881c-7399-b7bb-ad70beb34d6f",
            "home": "Charleroi", "away": "Beveren",
            "market": "ou", "outcome": "over", "line": 2.5,
            "odds": 1.62, "model_probability": 0.895, "edge": 0.10,
            "source_url": "https://www.fotmob.com/match/5811820",
            "observed_at": "2026-11-28T07:56:00Z", "reason": "test"
          }],
          "combined_odds": 1.62, "combined_probability": 0.895,
          "kelly_raw": 0.2, "kelly_fraction": 0.04, "stake": 200.0,
          "rule_version": "kittybot-2026-11-29.1",
          "kind": "core", "experiment_reason": "", "theme": "mixed"
        },
        "status": "open", "payout": 0.0, "effective_odds": null, "settled_at": null, "legs": []
      }],
      "ledger": [], "lessons": []
    }
    """

    func testDecodesThemeOverlap() throws {
        let json = #"[{"first":"draw","second":"btts_over","days":3}]"#
        let rows = try APIDecoding.makeDecoder().decode([KittiBotThemeOverlapDTO].self, from: Data(json.utf8))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].first, "draw")
        XCTAssertEqual(rows[0].days, 3)
    }

    func testDecodesSlipAndLeg() throws {
        let day = try APIDecoding.makeDecoder().decode(KittiBotDayDTO.self, from: Data(sample.utf8))
        XCTAssertEqual(day.portfolio, 5000)
        XCTAssertEqual(day.slips.count, 1)
        XCTAssertEqual(day.slips[0].slip.legs[0].market, "ou")
        XCTAssertEqual(day.slips[0].slip.legs[0].sourceUrl, "https://www.fotmob.com/match/5811820")
        XCTAssertEqual(day.ruleVersion, "kittybot-2026-11-29.1")
        XCTAssertEqual(day.slips[0].slip.kind, "core")
        XCTAssertEqual(day.slips[0].slip.theme, "mixed")
    }

    /// Valódi `/v1/kittibot/stats?from=…&to=…` válasz (2026-11-30 08:03 CET).
    func testDecodesRealStatsResponse() throws {
        let json = #"""
        [{"theme":"mixed","slips":2,"open_slips":1,"wins":1,"staked":1000.0,
          "payout":2257.2,"profit":1257.1999999999998}]
        """#
        let rows = try APIDecoding.makeDecoder().decode([KittiBotThemeStatDTO].self, from: Data(json.utf8))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].theme, "mixed")
        XCTAssertEqual(rows[0].slips, 2)
        XCTAssertEqual(rows[0].openSlips, 1)
        XCTAssertEqual(rows[0].wins, 1)
        XCTAssertEqual(rows[0].staked, 1000)
        XCTAssertEqual(rows[0].payout, 2257.2)
        XCTAssertEqual(rows[0].profit, 1257.2, accuracy: 0.001)
    }

    /// Valódi `/v1/kittibot/rules` válasz (2026-11-30 08:03 CET).
    func testDecodesRealRulesResponse() throws {
        let json = #"""
        {"kelly_fraction":0.2,"max_combined_odds":5.0,"max_stake_pct":0.1,
         "min_combined_odds":3.0,"min_stake":200.0,"rule_version":"kittybot-2026-11-29.1",
         "start_portfolio":5000.0}
        """#
        let rules = try APIDecoding.makeDecoder().decode(KittiBotRulesDTO.self, from: Data(json.utf8))
        XCTAssertEqual(rules.ruleVersion, "kittybot-2026-11-29.1")
        XCTAssertEqual(rules.kellyFraction, 0.2)
        XCTAssertEqual(rules.minStake, 200)
        XCTAssertEqual(rules.maxStakePct, 0.1)
        XCTAssertEqual(rules.minCombinedOdds, 3)
        XCTAssertEqual(rules.maxCombinedOdds, 5)
        XCTAssertEqual(rules.startPortfolio, 5000)
    }
}
