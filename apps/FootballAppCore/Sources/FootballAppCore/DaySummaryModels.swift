import Foundation

/// A `/v1/day/{date}/summary` válasz DTO-i (app-reform 3a/2).
public struct DayMatchPredictionSummaryDTO: Decodable, Equatable, Sendable, Identifiable {
    public let matchId: UUID
    public let modelVersion: String
    public let home: Double?
    public let draw: Double?
    public let away: Double?
    public let over25: Double?
    public let bttsYes: Double?
    public let topOutcome: String?
    public let topProbability: Double?

    public var id: UUID { matchId }

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case modelVersion = "model_version"
        case home, draw, away, over25
        case bttsYes = "btts_yes"
        case topOutcome = "top_outcome"
        case topProbability = "top_probability"
    }
}

public struct DaySummaryResponseDTO: Decodable, Equatable, Sendable {
    public let date: String
    public let timezone: String
    public let modelVersion: String?
    public let matches: [DayMatchPredictionSummaryDTO]

    enum CodingKeys: String, CodingKey {
        case date, timezone, matches
        case modelVersion = "model_version"
    }
}
