import Foundation

/// A `/v1/signals` (meccs előtti Top jelzések) válasz DTO-i.
public struct SignalsResponseDTO: Codable, Equatable, Sendable {
    public let date: String
    public let asOf: String
    public let timezone: String
    public let upcomingOnly: Bool
    public let limit: Int
    public let facets: SignalsFacetsDTO
    public let signals: [SignalRowDTO]

    enum CodingKeys: String, CodingKey {
        case date
        case asOf = "as_of"
        case timezone
        case upcomingOnly = "upcoming_only"
        case limit
        case facets
        case signals
    }

    public init(date: String, asOf: String, timezone: String, upcomingOnly: Bool,
                limit: Int, facets: SignalsFacetsDTO, signals: [SignalRowDTO]) {
        self.date = date
        self.asOf = asOf
        self.timezone = timezone
        self.upcomingOnly = upcomingOnly
        self.limit = limit
        self.facets = facets
        self.signals = signals
    }
}

public struct SignalsFacetsDTO: Codable, Equatable, Sendable {
    public let markets: [SignalFacetDTO]
    public let outcomes: [SignalFacetDTO]
    public let competitions: [SignalFacetDTO]
    public let upcomingMatches: Int
    public let totalMatches: Int

    enum CodingKeys: String, CodingKey {
        case markets, outcomes, competitions
        case upcomingMatches = "upcoming_matches"
        case totalMatches = "total_matches"
    }

    public init(markets: [SignalFacetDTO], outcomes: [SignalFacetDTO],
                competitions: [SignalFacetDTO], upcomingMatches: Int, totalMatches: Int) {
        self.markets = markets
        self.outcomes = outcomes
        self.competitions = competitions
        self.upcomingMatches = upcomingMatches
        self.totalMatches = totalMatches
    }
}

public struct SignalFacetDTO: Codable, Equatable, Sendable, Identifiable {
    public let key: String
    public let label: String
    public let count: Int

    public var id: String { key }

    public init(key: String, label: String, count: Int) {
        self.key = key
        self.label = label
        self.count = count
    }
}

public struct SignalRowDTO: Codable, Equatable, Sendable, Identifiable {
    public let rank: Int
    public let matchId: String
    public let kickoffAt: String
    public let kickoffLocal: String
    public let home: String
    public let away: String
    public let competitionId: String
    public let competitionName: String
    public let boardKey: String
    public let market: String
    public let line: Double?
    public let outcome: String
    public let title: String
    public let avgPct: Double
    public let modelPct: Double?
    public let forebetPct: Double?
    public let fairMarketPct: Double?
    public let bestOdds: Double?
    public let bestOddsSource: String?
    public let sources: [String]

    public var id: String { "\(boardKey)-\(matchId)" }

    enum CodingKeys: String, CodingKey {
        case rank
        case matchId = "match_id"
        case kickoffAt = "kickoff_at"
        case kickoffLocal = "kickoff_local"
        case home, away
        case competitionId = "competition_id"
        case competitionName = "competition_name"
        case boardKey = "board_key"
        case market, line, outcome, title
        case avgPct = "avg_pct"
        case modelPct = "model_pct"
        case forebetPct = "forebet_pct"
        case fairMarketPct = "fair_market_pct"
        case bestOdds = "best_odds"
        case bestOddsSource = "best_odds_source"
        case sources
    }

    public init(
        rank: Int, matchId: String, kickoffAt: String, kickoffLocal: String,
        home: String, away: String, competitionId: String, competitionName: String,
        boardKey: String, market: String, line: Double?, outcome: String, title: String,
        avgPct: Double, modelPct: Double?, forebetPct: Double?, fairMarketPct: Double?,
        bestOdds: Double?, bestOddsSource: String?, sources: [String]
    ) {
        self.rank = rank
        self.matchId = matchId
        self.kickoffAt = kickoffAt
        self.kickoffLocal = kickoffLocal
        self.home = home
        self.away = away
        self.competitionId = competitionId
        self.competitionName = competitionName
        self.boardKey = boardKey
        self.market = market
        self.line = line
        self.outcome = outcome
        self.title = title
        self.avgPct = avgPct
        self.modelPct = modelPct
        self.forebetPct = forebetPct
        self.fairMarketPct = fairMarketPct
        self.bestOdds = bestOdds
        self.bestOddsSource = bestOddsSource
        self.sources = sources
    }
}
