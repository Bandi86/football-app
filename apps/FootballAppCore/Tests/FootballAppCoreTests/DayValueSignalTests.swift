import Foundation
import Testing
@testable import FootballAppCore

@Suite struct DayValueSignalTests {
    private func model() throws -> DayMatchPredictionSummaryDTO {
        let json = """
        {"match_id":"00000000-0000-0000-0000-000000000001","model_version":"v2",
         "home":0.5,"draw":0.25,"away":0.25,"over25":0.55,"btts_yes":0.6,
         "top_outcome":"home","top_probability":0.5}
        """
        return try APIDecoding.makeDecoder().decode(
            DayMatchPredictionSummaryDTO.self, from: Data(json.utf8)
        )
    }

    @Test func bestSignalFindsModelMarketEdge() throws {
        let signal = try #require(DayValueSignalBuilder.bestSignal(
            model: model(),
            quotes: DayQuoteSet(home: 2.2, draw: 3.4, away: 3.5)
        ))
        #expect(signal.market == "1x2")
        #expect(signal.outcome == "home")
        #expect(signal.edge > 0.06)
        #expect(abs(signal.expectedValue - 0.10) < 1e-9)
        #expect(signal.modelProbability == 0.5)
    }

    @Test func noSignalWithoutOddsOrBelowThreshold() throws {
        #expect(DayValueSignalBuilder.bestSignal(model: try model(), quotes: DayQuoteSet()) == nil)
        // fair piac (1/0.5, 1/0.25, 1/0.25) = pontosan 0 edge, a 3%-os küszöb alatt
        #expect(DayValueSignalBuilder.bestSignal(
            model: try model(),
            quotes: DayQuoteSet(home: 2.0, draw: 4.0, away: 4.0)
        ) == nil)
    }
}
