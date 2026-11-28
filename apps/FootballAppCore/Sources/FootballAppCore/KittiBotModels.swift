import Foundation

/// Kitti Bot API-modelljei. A dátumokat szövegként tartjuk: a szerver
/// `NaiveDate`-et küld (`YYYY-MM-DD`), amit a kliens nem módosít.
public struct KittiBotLegDTO: Codable, Equatable, Sendable {
    public let matchId: String
    public let home: String
    public let away: String
    public let market: String
    public let outcome: String
    public let line: Double
    public let odds: Double
    public let modelProbability: Double
    public let edge: Double
    public let sourceUrl: String
    public let observedAt: String
    public let reason: String

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case home, away, market, outcome, line, odds
        case modelProbability = "model_probability"
        case edge
        case sourceUrl = "source_url"
        case observedAt = "observed_at"
        case reason
    }
}

public struct KittiBotSettlementLegDTO: Codable, Equatable, Sendable {
    public let matchId: String
    public let market: String
    public let outcome: String
    public let correct: Bool
    public let resultKind: String
    public let explanation: String

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case market, outcome, correct
        case resultKind = "result_kind"
        case explanation
    }
}

public struct KittiBotSlipDTO: Codable, Equatable, Sendable {
    public let date: String
    public let legs: [KittiBotLegDTO]
    public let combinedOdds: Double
    public let combinedProbability: Double
    public let kellyRaw: Double
    public let kellyFraction: Double
    public let stake: Double
    public let ruleVersion: String
    public let kind: String
    public let experimentReason: String
    public let theme: String

    enum CodingKeys: String, CodingKey {
        case date, legs
        case combinedOdds = "combined_odds"
        case combinedProbability = "combined_probability"
        case kellyRaw = "kelly_raw"
        case kellyFraction = "kelly_fraction"
        case stake
        case ruleVersion = "rule_version"
        case kind
        case experimentReason = "experiment_reason"
        case theme
    }
}

public struct KittiBotSlipWithSettlementDTO: Codable, Equatable, Sendable {
    public let slipId: String
    public let slip: KittiBotSlipDTO
    public let status: String
    public let payout: Double
    public let effectiveOdds: Double?
    public let settledAt: String?
    public let legs: [KittiBotSettlementLegDTO]

    enum CodingKeys: String, CodingKey {
        case slipId = "slip_id"
        case slip, status, payout
        case effectiveOdds = "effective_odds"
        case settledAt = "settled_at"
        case legs
    }
}

public struct KittiBotLedgerDTO: Codable, Equatable, Sendable {
    public let date: String
    public let opening: Double
    public let stakeTotal: Double
    public let payoutTotal: Double
    public let closing: Double
    public let drawdown: Double

    enum CodingKeys: String, CodingKey {
        case date, opening
        case stakeTotal = "stake_total"
        case payoutTotal = "payout_total"
        case closing, drawdown
    }
}

public struct KittiBotLessonDTO: Codable, Equatable, Sendable {
    public let date: String
    public let scope: String
    public let finding: String
    public let evidenceUrl: String
    public let nextAction: String

    enum CodingKeys: String, CodingKey {
        case date, scope, finding
        case evidenceUrl = "evidence_url"
        case nextAction = "next_action"
    }
}

public struct KittiBotThemeOverlapDTO: Codable, Equatable, Sendable {
    public let first: String
    public let second: String
    public let days: Int

    enum CodingKeys: String, CodingKey {
        case first, second, days
    }
}

public struct KittiBotDayDTO: Codable, Equatable, Sendable {
    public let date: String
    public let status: String
    public let portfolio: Double
    public let dayProfit: Double
    public let drawdown: Double
    public let ruleVersion: String
    public let slips: [KittiBotSlipWithSettlementDTO]
    public let ledger: [KittiBotLedgerDTO]
    public let lessons: [KittiBotLessonDTO]

    enum CodingKeys: String, CodingKey {
        case date, status, portfolio
        case dayProfit = "day_profit"
        case drawdown
        case ruleVersion = "rule_version"
        case slips, ledger, lessons
    }
}
