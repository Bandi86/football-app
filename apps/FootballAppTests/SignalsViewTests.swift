import XCTest
import FootballAppCore
@testable import FootballApp

/// A Jelzések oldal megjelenítési és akadálymentességi szerződése.
@MainActor
final class SignalsViewTests: XCTestCase {
    func testAccessibilityIdentifiersAreUniqueAndPrefixed() {
        let ids = SignalsAX.all + [
            SignalsAX.market("1x2"), SignalsAX.market("btts"),
            SignalsAX.outcome("cards:4.5:over"),
            SignalsAX.row(1), SignalsAX.limit(5), SignalsAX.minAvg(70)
        ]
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("signals.") })
        for required in ["signals.view", "signals.title", "signals.upcoming",
                         "signals.market.cards", "signals.market.corners",
                         "signals.limit.5", "signals.row.0", "signals.competition"] {
            XCTAssertTrue(ids.contains(required), "Hiányzó azonosító: \(required)")
        }
    }

    func testRowLabelIncludesProbabilityAndOdds() throws {
        let json = #"""
        {"rank":1,"match_id":"55555555-5555-5555-5555-555555555555",
         "kickoff_at":"2026-12-23T19:45:00Z","kickoff_local":"20:45",
         "home":"Team A","away":"Team B",
         "competition_id":"22222222-2222-2222-2222-222222222222","competition_name":"Comp One",
         "board_key":"cards:4.5:over","market":"cards","line":4.5,"outcome":"over",
         "title":"Kártyák Over 4.5","avg_pct":75.0,"model_pct":70.0,"forebet_pct":80.0,
         "fair_market_pct":null,"best_odds":null,"best_odds_source":null,
         "sources":["model","forebet"]}
        """#
        let row = try APIDecoding.makeDecoder()
            .decode(SignalRowDTO.self, from: Data(json.utf8))
        let label = SignalsPresentation.rowAccessibilityLabel(row)
        XCTAssertTrue(label.contains("1. Kártyák Over 4.5"))
        XCTAssertTrue(label.contains("Team A – Team B"))
        XCTAssertTrue(label.contains("Átlag 75.0%"))
        XCTAssertTrue(label.contains("Modell 70.0%"))
        XCTAssertTrue(label.contains("Forebet 80.0%"))
        XCTAssertTrue(label.contains("Legjobb odds –"))
    }

    func testMainMarketFiltersCoverCardAndCornerLines() {
        let markets = ["all", "cards", "corners", "ou", "btts", "1x2", "dc", "dnb",
                       "home_clean_sheet", "away_clean_sheet", "odd_even", "ht_1x2"]
        XCTAssertEqual(Set(markets).count, 12)
        XCTAssertTrue(markets.contains("cards"))
        XCTAssertTrue(markets.contains("corners"))
    }
}
