import Foundation

/// A research insight `forebet` blokkja (`GET /v1/match/{id}`).
/// Forrás: Forebet; minden mező opcionális / toleráns a hiányra.
public struct ForebetInsight: Codable, Equatable, Sendable {
    public let capturedAt: Date?
    public let predictionCapturedAt: Date?
    public let predictionCapturedAfterKickoff: Bool?
    public let detailCapturedAt: Date?
    public let detailCapturedAfterKickoff: Bool?
    public let sourceUrl: String?
    public let matchId: String?
    public let intro: String?
    public let introGenerated: Bool?
    public let markets: [ForebetMarket]
    public let hits: [ForebetHit]
    public let bestOdds: ForebetBestOdds?
    public let oddsMovement: ForebetOddsMovement?
    public let form: ForebetForm?
    public let headToHead: ForebetH2H?
    public let standings: [ForebetStandingGroup]
    public let overallStats: [String: ForebetStatPair]?
    public let trends: [String: [ForebetTrend]]?
    public let injuries: [ForebetInjuryTeam]
    public let teamForm: [ForebetTeamForm]?
    public let weatherTemp: String?
    public let venue: String?

    enum CodingKeys: String, CodingKey {
        case capturedAt = "captured_at"
        case predictionCapturedAt = "prediction_captured_at"
        case predictionCapturedAfterKickoff = "prediction_captured_after_kickoff"
        case detailCapturedAt = "detail_captured_at"
        case detailCapturedAfterKickoff = "detail_captured_after_kickoff"
        case sourceUrl = "source_url"
        case matchId = "match_id"
        case intro
        case introGenerated = "intro_generated"
        case markets, hits
        case bestOdds = "best_odds"
        case oddsMovement = "odds_movement"
        case form
        case headToHead = "head_to_head"
        case standings
        case overallStats = "overall_stats"
        case trends, injuries
        case teamForm = "team_form"
        case weatherTemp = "weather_temp"
        case venue
    }

    public init(capturedAt: Date?, predictionCapturedAt: Date?,
                predictionCapturedAfterKickoff: Bool?, detailCapturedAt: Date?,
                detailCapturedAfterKickoff: Bool?, sourceUrl: String?, matchId: String?,
                intro: String?, introGenerated: Bool?, markets: [ForebetMarket],
                hits: [ForebetHit], bestOdds: ForebetBestOdds?,
                oddsMovement: ForebetOddsMovement?, form: ForebetForm?,
                headToHead: ForebetH2H?, standings: [ForebetStandingGroup],
                overallStats: [String: ForebetStatPair]?,
                trends: [String: [ForebetTrend]]?, injuries: [ForebetInjuryTeam],
                teamForm: [ForebetTeamForm]?, weatherTemp: String?, venue: String?) {
        self.capturedAt = capturedAt
        self.predictionCapturedAt = predictionCapturedAt
        self.predictionCapturedAfterKickoff = predictionCapturedAfterKickoff
        self.detailCapturedAt = detailCapturedAt
        self.detailCapturedAfterKickoff = detailCapturedAfterKickoff
        self.sourceUrl = sourceUrl
        self.matchId = matchId
        self.intro = intro
        self.introGenerated = introGenerated
        self.markets = markets
        self.hits = hits
        self.bestOdds = bestOdds
        self.oddsMovement = oddsMovement
        self.form = form
        self.headToHead = headToHead
        self.standings = standings
        self.overallStats = overallStats
        self.trends = trends
        self.injuries = injuries
        self.teamForm = teamForm
        self.weatherTemp = weatherTemp
        self.venue = venue
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        capturedAt = try c.decodeIfPresent(Date.self, forKey: .capturedAt)
        predictionCapturedAt = try c.decodeIfPresent(Date.self, forKey: .predictionCapturedAt)
        predictionCapturedAfterKickoff = try c.decodeIfPresent(Bool.self, forKey: .predictionCapturedAfterKickoff)
        detailCapturedAt = try c.decodeIfPresent(Date.self, forKey: .detailCapturedAt)
        detailCapturedAfterKickoff = try c.decodeIfPresent(Bool.self, forKey: .detailCapturedAfterKickoff)
        sourceUrl = try c.decodeIfPresent(String.self, forKey: .sourceUrl)
        matchId = try c.decodeIfPresent(String.self, forKey: .matchId)
        intro = try c.decodeIfPresent(String.self, forKey: .intro)
        introGenerated = try c.decodeIfPresent(Bool.self, forKey: .introGenerated)
        markets = try c.decodeIfPresent([ForebetMarket].self, forKey: .markets) ?? []
        hits = try c.decodeIfPresent([ForebetHit].self, forKey: .hits) ?? []
        bestOdds = try c.decodeIfPresent(ForebetBestOdds.self, forKey: .bestOdds)
        oddsMovement = try c.decodeIfPresent(ForebetOddsMovement.self, forKey: .oddsMovement)
        form = try c.decodeIfPresent(ForebetForm.self, forKey: .form)
        headToHead = try c.decodeIfPresent(ForebetH2H.self, forKey: .headToHead)
        standings = try c.decodeIfPresent([ForebetStandingGroup].self, forKey: .standings) ?? []
        overallStats = try c.decodeIfPresent([String: ForebetStatPair].self, forKey: .overallStats)
        trends = try c.decodeIfPresent([String: [ForebetTrend]].self, forKey: .trends)
        injuries = try c.decodeIfPresent([ForebetInjuryTeam].self, forKey: .injuries) ?? []
        teamForm = try c.decodeIfPresent([ForebetTeamForm].self, forKey: .teamForm)
        weatherTemp = try c.decodeIfPresent(String.self, forKey: .weatherTemp)
        venue = try c.decodeIfPresent(String.self, forKey: .venue)
    }
}

public struct ForebetMarket: Codable, Equatable, Sendable {
    public let market: String
    public let pick: String?
    public let probSplit: [Double]?
    public let probPct: Double?
    public let predictedScore: String?
    public let avgGoals: Double?
    public let coef: Double?
    public let oddsDetail: [String]?
    public let line: Double?
    public let odd: Double?
    public let actualScore: String?
    public let hit: Bool?
    public let actual: String?

    enum CodingKeys: String, CodingKey {
        case market, pick
        case probSplit = "prob_split"
        case probPct = "prob_pct"
        case predictedScore = "predicted_score"
        case avgGoals = "avg_goals"
        case coef
        case oddsDetail = "odds_detail"
        case line, odd
        case actualScore = "actual_score"
        case hit, actual
    }
}

public struct ForebetHit: Codable, Equatable, Sendable {
    public let market: String?
    public let hit: Bool?
    public let actual: String?
    public let computedAt: String?

    enum CodingKeys: String, CodingKey {
        case market, hit, actual
        case computedAt = "computed_at"
    }
}

public struct ForebetBestOdds: Codable, Equatable, Sendable {
    public let one: Double?
    public let x: Double?
    public let two: Double?

    enum CodingKeys: String, CodingKey {
        case one = "1", x = "X", two = "2"
    }
}

public struct ForebetOddsMovement: Codable, Equatable, Sendable {
    public let one: String?
    public let x: String?
    public let two: String?

    enum CodingKeys: String, CodingKey {
        case one = "1", x = "X", two = "2"
    }
}

public struct ForebetForm: Codable, Equatable, Sendable {
    public let blocks: [ForebetFormBlock]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blocks = try c.decodeIfPresent([ForebetFormBlock].self, forKey: .blocks) ?? []
    }
}

public struct ForebetFormBlock: Codable, Equatable, Sendable {
    public let title: String?
    public let tabs: [String]?
    public let rows: [ForebetFormRow]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        tabs = try c.decodeIfPresent([String].self, forKey: .tabs)
        rows = try c.decodeIfPresent([ForebetFormRow].self, forKey: .rows) ?? []
    }
}

public struct ForebetFormRow: Codable, Equatable, Sendable {
    public let date: String?
    public let home: String?
    public let away: String?
    public let score: String?
    public let ht: String?
    public let leagueTag: String?
    public let outcome: String?
    public let url: String?

    enum CodingKeys: String, CodingKey {
        case date, home, away, score, ht, outcome, url
        case leagueTag = "league_tag"
    }
}

public struct ForebetH2H: Codable, Equatable, Sendable {
    public let stats: [String]?
    public let rows: [ForebetH2HRow]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stats = try c.decodeIfPresent([String].self, forKey: .stats)
        rows = try c.decodeIfPresent([ForebetH2HRow].self, forKey: .rows) ?? []
    }
}

public struct ForebetH2HRow: Codable, Equatable, Sendable {
    public let date: String?
    public let home: String?
    public let away: String?
    public let score: String?
    public let ht: String?
    public let leagueTag: String?
    public let outcome: String?

    enum CodingKeys: String, CodingKey {
        case date, home, away, score, ht, outcome
        case leagueTag = "league_tag"
    }
}

public struct ForebetStandingGroup: Codable, Equatable, Sendable {
    public let group: String?
    public let rows: [ForebetStandingRow]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        group = try c.decodeIfPresent(String.self, forKey: .group)
        rows = try c.decodeIfPresent([ForebetStandingRow].self, forKey: .rows) ?? []
    }
}

public struct ForebetStandingRow: Codable, Equatable, Sendable {
    public let pos: String?
    public let team: String?
    public let pts: String?
    public let gp: String?
    public let w: String?
    public let d: String?
    public let l: String?
    public let gf: String?
    public let ga: String?
    public let diff: String?
}

public struct ForebetStatPair: Codable, Equatable, Sendable {
    public let h: String?
    public let a: String?
}

public struct ForebetTrend: Codable, Equatable, Sendable {
    public let type: String?
    public let recent: String?
    public let pct: String?
    public let league: String?
    public let text: String?
}

public struct ForebetInjuryTeam: Codable, Equatable, Sendable {
    public let team: String?
    public let players: [ForebetInjuryPlayer]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        team = try c.decodeIfPresent(String.self, forKey: .team)
        players = try c.decodeIfPresent([ForebetInjuryPlayer].self, forKey: .players) ?? []
    }
}

public struct ForebetInjuryPlayer: Codable, Equatable, Sendable {
    public let player: String?
    public let reason: String?
    public let until: String?
}

public struct ForebetTeamForm: Codable, Equatable, Sendable {
    public let side: String?
    public let form: String?
    public let position: String?
    public let trend: String?
    public let capturedAt: String?

    enum CodingKeys: String, CodingKey {
        case side, form, position, trend
        case capturedAt = "captured_at"
    }
}
