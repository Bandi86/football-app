import Foundation

/// A `/v1/trends` streak board válaszának DTO-i. A dátumok szövegként érkeznek
/// (`as_of` = `YYYY-MM-DD`, `next_kickoff_at` = ISO-8601 UTC), a szerver
/// formátumát a kliens nem módosítja.
public struct TrendsResponseDTO: Codable, Equatable, Sendable {
    public let asOf: String
    public let window: Int
    public let days: Int
    public let boards: [TrendBoardDTO]

    enum CodingKeys: String, CodingKey {
        case asOf = "as_of"
        case window
        case days
        case boards
    }

    public init(asOf: String, window: Int, days: Int, boards: [TrendBoardDTO]) {
        self.asOf = asOf
        self.window = window
        self.days = days
        self.boards = boards
    }
}

public struct TrendBoardDTO: Codable, Equatable, Sendable, Identifiable {
    public let key: String
    public let title: String
    public let description: String
    public let rows: [TrendRowDTO]

    public var id: String { key }

    public init(key: String, title: String, description: String, rows: [TrendRowDTO]) {
        self.key = key
        self.title = title
        self.description = description
        self.rows = rows
    }
}

public struct TrendRowDTO: Codable, Equatable, Sendable, Identifiable {
    public let teamId: String
    public let teamName: String
    public let competitionId: String
    public let competitionName: String
    public let nextKickoffAt: String
    public let nextOpponent: String
    public let nextIsHome: Bool
    public let value: String
    public let label: String
    public let length: Int
    public let known: Int
    public let sample: Int
    public let hits: Int
    public let sequence: [String]

    /// Egy csapat egy táblán legfeljebb egyszer szerepel.
    public var id: String { teamId }

    enum CodingKeys: String, CodingKey {
        case teamId = "team_id"
        case teamName = "team_name"
        case competitionId = "competition_id"
        case competitionName = "competition_name"
        case nextKickoffAt = "next_kickoff_at"
        case nextOpponent = "next_opponent"
        case nextIsHome = "next_is_home"
        case value, label, length, known, sample, hits, sequence
    }

    public init(
        teamId: String,
        teamName: String,
        competitionId: String,
        competitionName: String,
        nextKickoffAt: String,
        nextOpponent: String,
        nextIsHome: Bool,
        value: String,
        label: String,
        length: Int,
        known: Int,
        sample: Int,
        hits: Int,
        sequence: [String]
    ) {
        self.teamId = teamId
        self.teamName = teamName
        self.competitionId = competitionId
        self.competitionName = competitionName
        self.nextKickoffAt = nextKickoffAt
        self.nextOpponent = nextOpponent
        self.nextIsHome = nextIsHome
        self.value = value
        self.label = label
        self.length = length
        self.known = known
        self.sample = sample
        self.hits = hits
        self.sequence = sequence
    }
}
