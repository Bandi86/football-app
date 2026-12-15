import XCTest
@testable import FootballAppCore

/// A `/v1/model/*` szerződés mintaválaszainak dekódolása. A végpontok a backend
/// párhuzamos építése alatt még nem élnek, ezért a minta a kiosztott kontraktból jön.
final class ModelModelsTests: XCTestCase {
    /// GET /v1/model/overview — mintaválasz a kiosztott szerződés alapján.
    func testDecodesOverview() throws {
        let json = #"""
        {"model_version":"model-2026-11-30.1","predictions_total":1842,
         "measurement_from":"2026-11-01","measurement_to":"2026-11-30","markets":4}
        """#
        let dto = try APIDecoding.makeDecoder().decode(ModelOverviewDTO.self, from: Data(json.utf8))
        XCTAssertEqual(dto.modelVersion, "model-2026-11-30.1")
        XCTAssertEqual(dto.predictionsTotal, 1842)
        XCTAssertEqual(dto.measurementFrom, "2026-11-01")
        XCTAssertEqual(dto.measurementTo, "2026-11-30")
        XCTAssertEqual(dto.markets, 4)
    }

    /// GET /v1/model/markets — mind a négy verdict-érték dekódolása.
    func testDecodesMarkets() throws {
        let json = #"""
        [
         {"market":"1x2","sample_size":420,"brier":0.181,"brier_baseline":0.201,
          "brier_market":0.192,"difference":-0.011,"ci_low":-0.024,"ci_high":0.002,
          "top1_hits":188,"wilson_low":0.401,"wilson_high":0.494,"log_loss":0.521,
          "verdict":"beats_baseline_loses_to_market"},
         {"market":"ou","sample_size":310,"brier":0.165,"brier_baseline":0.190,
          "brier_market":0.180,"difference":-0.015,"ci_low":-0.030,"ci_high":-0.001,
          "top1_hits":162,"wilson_low":0.470,"wilson_high":0.573,"log_loss":0.488,
          "verdict":"beats_baseline_and_market"},
         {"market":"btts","sample_size":280,"brier":0.199,"brier_baseline":0.198,
          "brier_market":null,"difference":0.001,"ci_low":-0.012,"ci_high":0.014,
          "top1_hits":140,"wilson_low":0.445,"wilson_high":0.554,"log_loss":0.560,
          "verdict":"no_skill"},
         {"market":"htft","sample_size":90,"brier":0.244,"brier_baseline":0.210,
          "brier_market":0.205,"difference":0.034,"ci_low":0.010,"ci_high":0.058,
          "top1_hits":33,"wilson_low":0.298,"wilson_high":0.449,"log_loss":0.681,
          "verdict":"worse_than_baseline"}
        ]
        """#
        let rows = try APIDecoding.makeDecoder().decode([ModelMarketDTO].self, from: Data(json.utf8))
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0].market, "1x2")
        XCTAssertEqual(rows[0].sampleSize, 420)
        XCTAssertEqual(rows[0].ciLow, -0.024)
        XCTAssertEqual(rows[0].top1Hits, 188)
        XCTAssertEqual(rows[0].wilsonHigh, 0.494)
        XCTAssertEqual(rows[0].logLoss, 0.521)
        XCTAssertEqual(rows[0].verdict, "beats_baseline_loses_to_market")
        XCTAssertEqual(rows[1].verdict, "beats_baseline_and_market")
        XCTAssertEqual(rows[2].verdict, "no_skill")
        XCTAssertNil(rows[2].brierMarket)
        XCTAssertEqual(rows[0].brierMarket ?? 0, 0.192, accuracy: 1e-9)
        XCTAssertEqual(rows[3].verdict, "worse_than_baseline")
    }

    /// GET /v1/model/calibration?market=1x2 — predicted vs actual, n és bias.
    func testDecodesCalibration() throws {
        let json = #"""
        [{"bucket":0,"n":48,"predicted":0.12,"actual":0.10,"bias":-0.02},
         {"bucket":1,"n":112,"predicted":0.32,"actual":0.35,"bias":0.03}]
        """#
        let rows = try APIDecoding.makeDecoder().decode([ModelCalibrationDTO].self, from: Data(json.utf8))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].bucket, 0)
        XCTAssertEqual(rows[0].n, 48)
        XCTAssertEqual(rows[1].predicted, 0.32)
        XCTAssertEqual(rows[1].actual, 0.35)
        XCTAssertEqual(rows[1].bias, 0.03)
    }

    /// GET /v1/model/value-bets?date=…&min_edge=0.05 — odds és forrás link.
    func testDecodesValueBets() throws {
        let json = #"""
        [{"match_id":"01a1fc05-881c-7399-b7bb-ad70beb34d6f","home":"Charleroi",
          "away":"Beveren","market":"ou","outcome":"over","model_probability":0.72,
          "market_probability":0.62,"edge":0.10,"odds":1.61,
          "source_url":"https://www.fotmob.com/match/5811820"}]
        """#
        let rows = try APIDecoding.makeDecoder().decode([ModelValueBetDTO].self, from: Data(json.utf8))
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].matchId, "01a1fc05-881c-7399-b7bb-ad70beb34d6f")
        XCTAssertEqual(rows[0].modelProbability, 0.72)
        XCTAssertEqual(rows[0].marketProbability, 0.62)
        XCTAssertEqual(rows[0].edge, 0.10)
        XCTAssertEqual(rows[0].odds, 1.61)
        XCTAssertEqual(rows[0].sourceUrl, "https://www.fotmob.com/match/5811820")
    }

    /// GET /v1/model/coverage?from&to — napi lefedettségi hiány.
    func testDecodesCoverage() throws {
        let json = #"""
        [{"date":"2026-11-29","finished":38,"pred_1x2":35,"pred_ou":30,"pred_btts":12},
         {"date":"2026-11-30","finished":11,"pred_1x2":11,"pred_ou":9,"pred_btts":0}]
        """#
        let rows = try APIDecoding.makeDecoder().decode([ModelCoverageDTO].self, from: Data(json.utf8))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].date, "2026-11-29")
        XCTAssertEqual(rows[0].finished, 38)
        XCTAssertEqual(rows[0].pred1x2, 35)
        XCTAssertEqual(rows[0].predOU, 30)
        XCTAssertEqual(rows[0].predBTTS, 12)
        XCTAssertEqual(rows[1].predBTTS, 0)
    }
}
