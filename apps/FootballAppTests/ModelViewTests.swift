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
        XCTAssertEqual(ModelView.verdictLabel("custom"), "custom")
    }

    func testCoverageGapsFlagMissingPredictions() throws {
        let json = #"""
        {"date":"2026-11-29","finished":38,"pred_1x2":35,"pred_ou":30,"pred_btts":38}
        """#
        let row = try APIDecoding.makeDecoder().decode(ModelCoverageDTO.self, from: Data(json.utf8))
        XCTAssertEqual(ModelView.coverageGaps(row), ["1X2: 3 hiányzik", "OU: 8 hiányzik"])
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
