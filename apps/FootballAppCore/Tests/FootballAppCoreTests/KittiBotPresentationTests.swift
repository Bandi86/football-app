import XCTest
@testable import FootballAppCore

final class KittiBotPresentationTests: XCTestCase {
    private let todayNotes = "candidates=32 portfolio=6257.20 last_profit=1757.20 drawdown=0.000 stake_mult=0.50 max_slips=1 exposure=0.25 experiment=true rule=kittybot-2026-11-30.2"

    func testSafetyGateBranchIsDetectedFromNotes() {
        let decision = KittiBotDecision(notes: todayNotes)
        XCTAssertEqual(decision.activeBranch, "Mérési biztonsági kapu")
        XCTAssertEqual(decision.portfolio, 6257.20)
        XCTAssertEqual(decision.lastProfit, 1757.20)
        XCTAssertEqual(decision.stakeMultiplier, 0.5)
        XCTAssertEqual(decision.maxSlips, 1)
        XCTAssertTrue(decision.experiment)
        XCTAssertNil(decision.modelBrier)
        XCTAssertTrue(decision.branchExplanation.contains("felülírja"))
    }

    func testBrierValuesAreOptionalAndExplainedWhenPresent() {
        let notes = todayNotes + " model_brier=0.1834 market_brier=0.1712"
        let decision = KittiBotDecision(notes: notes)
        XCTAssertEqual(decision.modelBrier, 0.1834)
        XCTAssertEqual(decision.marketBrier, 0.1712)
        XCTAssertTrue(decision.branchExplanation.contains("0,183"))
        XCTAssertTrue(decision.branchExplanation.contains("0,171"))
    }

    func testWinBranchWinsWhenNoSafetyGate() {
        let notes = "candidates=997 portfolio=6257.20 last_profit=1757.20 drawdown=0.000 stake_mult=1.00 max_slips=3 exposure=0.25 experiment=true rule=x"
        XCTAssertEqual(KittiBotDecision(notes: notes).activeBranch, "Nyerés utáni emelés")
    }

    func testStakeStepsShowSafetyGateBeforeFivePercentFloor() {
        // 2026-12-01.1: a biztonsági szorzó a minimum ELŐTT, a minimum
        // a portfólió 5%-a (6257.20 × 0.05 ≈ 312.86) — nem 200/100.
        let slip = slip(stake: 313, kellyRaw: 0.1427, kellyFraction: 0.0285)
        let steps = KittiBotPresentation.stakeSteps(slip: slip, decision: KittiBotDecision(notes: todayNotes))
        XCTAssertEqual(steps.count, 6)
        XCTAssertEqual(steps[0].value, "14,3%")
        XCTAssertEqual(steps[1].value, "2,8%")
        XCTAssertEqual(steps[2].value, "178")
        XCTAssertEqual(steps[3].label, "Biztonsági kapu")
        XCTAssertEqual(steps[3].value, "×0,50")
        XCTAssertEqual(steps[4].label, "Szabályi minimum")
        XCTAssertEqual(steps[4].value, "313")
        XCTAssertEqual(steps.last?.value, "313")
    }

    func testMarketLabelsAreHumanReadable() {
        XCTAssertEqual(KittiBotPresentation.marketLabel(leg(market: "ou", outcome: "under", line: 2.5)),
                       "2,5 gól alatt (under)")
        XCTAssertEqual(KittiBotPresentation.marketLabel(leg(market: "1x2", outcome: "home", line: 0)),
                       "Hazai győzelem (1)")
        XCTAssertEqual(KittiBotPresentation.marketLabel(leg(market: "btts", outcome: "yes", line: 0)),
                       "Gól mindkét csapatnál: igen")
    }

    func testSelectionFactsParsesServerReason() {
        let facts = KittiBotPresentation.selectionFacts(
            "model poisson_v1 p=0.755, p_cal=0.722, odds=1.87, edge=0.112, sources=3")
        XCTAssertEqual(facts.count, 5)
        XCTAssertEqual(facts.first?.label, "Modell")
        XCTAssertEqual(facts.first?.value, "poisson_v1")
        XCTAssertTrue(facts.contains { $0.label == "Kalibrált p" && $0.value == "0.722" })
        XCTAssertTrue(facts.contains { $0.label == "Forrás" && $0.value == "3" })
    }

    // MARK: - Segédek

    private func leg(market: String, outcome: String, line: Double) -> KittiBotLegDTO {
        KittiBotLegDTO(
            matchId: "00000000-0000-0000-0000-000000000001",
            home: "Cagliari", away: "Milan", market: market, outcome: outcome, line: line,
            odds: 1.87, modelProbability: 0.755, edge: 0.112,
            sourceUrl: "https://example.test", observedAt: "2026-11-30T10:00:00Z",
            reason: "model poisson_v1 p=0.755, p_cal=0.722, odds=1.87, edge=0.112, sources=3"
        )
    }

    private func slip(stake: Double, kellyRaw: Double, kellyFraction: Double) -> KittiBotSlipDTO {
        KittiBotSlipDTO(
            date: "2026-11-30", legs: [leg(market: "ou", outcome: "under", line: 2.5)],
            combinedOdds: 3.42, combinedProbability: 0.545, kellyRaw: kellyRaw,
            kellyFraction: kellyFraction, stake: stake, ruleVersion: "kittybot-2026-11-30.2",
            kind: "core", experimentReason: "", theme: "mixed"
        )
    }
}
