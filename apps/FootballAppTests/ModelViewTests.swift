import XCTest
import FootballAppCore
@testable import FootballApp

/// A Modell oldal megjelenítési és akadálymentességi szerződése.
@MainActor
final class ModelViewTests: XCTestCase {
    func testVerdictLabelsCoverAllContractValues() {
        XCTAssertEqual(ModelView.verdictLabel("beats_baseline_and_market"), "Jobb bázisnál és piacnál")
        XCTAssertEqual(ModelView.verdictLabel("beats_baseline_loses_to_market"), "Jobb bázisnál, gyengébb piacnál")
        XCTAssertEqual(ModelView.verdictLabel("no_skill"), "Nincs kimutatható előny")
        XCTAssertEqual(ModelView.verdictLabel("worse_than_baseline"), "Rosszabb a bázisnál")
        XCTAssertEqual(ModelView.verdictLabel("no_market_baseline"), "Nincs piaci minta")
        XCTAssertEqual(ModelView.verdictLabel("custom"), "custom")
    }

    func testCoverageGapsFlagMissingPredictions() throws {
        let json = #"""
        {"date":"2026-11-29","finished":38,"pred_1x2":35,"pred_ou":30,"pred_btts":38}
        """#
        let row = try APIDecoding.makeDecoder().decode(ModelCoverageDTO.self, from: Data(json.utf8))
        XCTAssertEqual(ModelView.coverageGaps(row), ["1X2: 3 hiányzik", "OU: 8 hiányzik"])
    }

    /// Ugyanahhoz a meccshez több piac is lehet value bet — a soroknak akkor
    /// is külön azonosítójuk kell, különben a SwiftUI összeolvasztja őket.
    func testValueBetRowsAreUniqueForDuplicateMatchIds() throws {
        let json = #"""
        [{"match_id":"01a1e9cf-f205-7617-9559-582f3124bbfe","home":"Korona Kielce",
          "away":"Cracovia","market":"btts","outcome":"no","model_probability":0.552,
          "market_probability":0.493,"edge":0.059,"odds":2.03,"source_url":"https://example.test/a"},
         {"match_id":"01a1e9cf-f205-7617-9559-582f3124bbfe","home":"Korona Kielce",
          "away":"Cracovia","market":"ou","outcome":"under","model_probability":0.697,
          "market_probability":0.600,"edge":0.097,"odds":1.91,"source_url":"https://example.test/b"}]
        """#
        let bets = try APIDecoding.makeDecoder().decode([ModelValueBetDTO].self, from: Data(json.utf8))
        let rows = ModelView.valueBetRows(bets)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.map(\.index), [0, 1])
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
        XCTAssertNotEqual(rows[0].id, rows[1].id)
    }

    func testAccessibilityIdentifiersAreUniqueAndPrefixed() {
        XCTAssertFalse(ModelAX.all.isEmpty)
        XCTAssertEqual(Set(ModelAX.all).count, ModelAX.all.count)
        XCTAssertTrue(ModelAX.all.allSatisfy { $0.hasPrefix("model.") })
        for required in ["model.view", "model.reload", "model.error", "model.retry",
                         "model.market.row", "model.calibration.row",
                         "model.coverage.row", "model.valueBet.row", "model.valueBet.source"] {
            XCTAssertTrue(ModelAX.all.contains(required), "Hiányzó azonosító: \(required)")
        }
    }
}
