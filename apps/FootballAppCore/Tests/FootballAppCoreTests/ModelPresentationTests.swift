import XCTest
@testable import FootballAppCore

/// A Modell oldal értelmező rétegének szerződése: állapot-mondat, piaci
/// rangsor, kalibráció és lefedettség összegzése.
final class ModelPresentationTests: XCTestCase {
    private func market(
        _ name: String,
        brier: Double,
        baseline: Double,
        market: Double?,
        verdict: String
    ) -> ModelMarketDTO {
        let json: [String: Any] = [
            "market": name,
            "sample_size": 100,
            "brier": brier,
            "brier_baseline": baseline,
            "brier_market": market as Any,
            "difference": brier - baseline,
            "ci_low": -0.02,
            "ci_high": 0.02,
            "top1_hits": 40,
            "wilson_low": 0.4,
            "wilson_high": 0.5,
            "log_loss": 0.6,
            "verdict": verdict
        ]
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! APIDecoding.makeDecoder().decode(ModelMarketDTO.self, from: data)
    }

    func testStatusIsMixedWhenModelBeatsBaselineButNotMarket() {
        let rows = [
            market("1x2", brier: 0.205, baseline: 0.222, market: 0.187,
                   verdict: "beats_baseline_loses_to_market"),
            market("btts", brier: 0.247, baseline: 0.25, market: nil, verdict: "no_skill")
        ]
        let status = ModelPresentation.status(markets: rows)
        XCTAssertEqual(
            status.title,
            "A modell jobb a bázisnál, de a piacnál nem"
        )
        XCTAssertEqual(status.tone, .mixed)
        XCTAssertEqual(status.beatingMarket, 0)
        XCTAssertEqual(status.measured, 2)
        XCTAssertTrue(status.detail.contains("1X2"))
        XCTAssertTrue(status.detail.contains("0.187"))
    }

    func testStatusWithoutMeasurementIsUnknown() {
        let status = ModelPresentation.status(markets: [])
        XCTAssertEqual(status.tone, .unknown)
        XCTAssertEqual(status.measured, 0)
    }

    func testWorstMarketIsTheLargestPositiveGap() {
        let rows = [
            market("1x2", brier: 0.205, baseline: 0.222, market: 0.187,
                   verdict: "beats_baseline_loses_to_market"),
            market("ou", brier: 0.271, baseline: 0.25, market: 0.239,
                   verdict: "worse_than_baseline")
        ]
        XCTAssertEqual(ModelPresentation.worstMarket(rows)?.market, "ou")
        // 1X2 rés 0.018, OU rés 0.032 → a kisebb rés van elöl.
        XCTAssertEqual(ModelPresentation.rankedMarkets(rows).map(\.market), ["1x2", "ou"])
    }

    func testCalibrationSummaryUsesWeightedBiasAndBigBuckets() throws {
        let json = #"""
        [{"bucket":3,"n":900,"predicted":0.26,"actual":0.234,"bias":-0.026},
         {"bucket":6,"n":120,"predicted":0.542,"actual":0.647,"bias":0.105},
         {"bucket":8,"n":5,"predicted":0.74,"actual":1.0,"bias":0.26}]
        """#
        let rows = try APIDecoding.makeDecoder().decode([ModelCalibrationDTO].self, from: json.data(using: .utf8)!)
        let summary = ModelPresentation.calibrationSummary(rows)
        XCTAssertEqual(summary.samples, 1025)
        XCTAssertEqual(summary.worstBucket?.bucket, 6, "az 5 mintás sáv nem számít")
        XCTAssertLessThan(summary.weightedBias, 0.01)
        XCTAssertTrue(ModelPresentation.calibrationSentence(summary).contains("6. sáv"))
        XCTAssertTrue(ModelPresentation.calibrationSentence(summary).contains("alábecsül"))
    }

    func testCoverageSummaryCountsEmptyDays() throws {
        let json = #"""
        [{"date":"2026-12-17","finished":65,"pred_1x2":0,"pred_ou":0,"pred_btts":0},
         {"date":"2026-12-19","finished":514,"pred_1x2":496,"pred_ou":496,"pred_btts":496}]
        """#
        let rows = try APIDecoding.makeDecoder().decode([ModelCoverageDTO].self, from: json.data(using: .utf8)!)
        let summary = ModelPresentation.coverageSummary(rows)
        XCTAssertEqual(summary.finished, 579)
        XCTAssertEqual(summary.predicted, 496)
        XCTAssertEqual(summary.emptyDays, 1)
        XCTAssertEqual(summary.rate, 496.0 / 579.0, accuracy: 1e-9)
        XCTAssertEqual(ModelPresentation.coverageRate(rows[1]), 496.0 / 514.0, accuracy: 1e-9)
    }
}
