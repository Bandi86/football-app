import Foundation

/// S234: egy csapat utolsó öt meccséből számolt pre-match mutatók.
/// A gólalapú értékek minden form-meccsből, a statisztikai átlagok csak
/// azokból jönnek, amelyekhez volt rögzített `match_stats` sor.
public struct PrematchStats: Decodable, Equatable, Sendable {
    public let matches: Int
    public let withStats: Int
    /// Mutatónkénti coverage: hány meccshez volt meg az adott mezőpár.
    /// A hiányzó statisztika nem 0; ebből tudjuk, mennyi meccsből számoltunk.
    public let xgMatches: Int
    public let shotsMatches: Int
    public let cornersMatches: Int
    public let cardsMatches: Int
    public let foulsMatches: Int
    public let goalsFor: Int?
    public let goalsAgainst: Int?
    public let goalsForAvg: Double?
    public let goalsAgainstAvg: Double?
    public let xgFor: Double?
    public let xgAgainst: Double?
    public let xgForAvg: Double?
    public let xgAgainstAvg: Double?
    public let shotsForAvg: Double?
    public let shotsAgainstAvg: Double?
    public let shotsOnTargetForAvg: Double?
    public let cornersForAvg: Double?
    public let cornersAgainstAvg: Double?
    public let yellowForAvg: Double?
    public let yellowAgainstAvg: Double?
    public let redForAvg: Double?
    public let foulsForAvg: Double?
    public let bttsPct: Double?
    public let over25Pct: Double?
    public let cleanSheetPct: Double?

    public init(
        matches: Int = 0, withStats: Int = 0,
        xgMatches: Int = 0, shotsMatches: Int = 0,
        cornersMatches: Int = 0, cardsMatches: Int = 0, foulsMatches: Int = 0,
        goalsFor: Int? = nil, goalsAgainst: Int? = nil,
        goalsForAvg: Double? = nil, goalsAgainstAvg: Double? = nil,
        xgFor: Double? = nil, xgAgainst: Double? = nil,
        xgForAvg: Double? = nil, xgAgainstAvg: Double? = nil,
        shotsForAvg: Double? = nil, shotsAgainstAvg: Double? = nil,
        shotsOnTargetForAvg: Double? = nil,
        cornersForAvg: Double? = nil, cornersAgainstAvg: Double? = nil,
        yellowForAvg: Double? = nil, yellowAgainstAvg: Double? = nil,
        redForAvg: Double? = nil, foulsForAvg: Double? = nil,
        bttsPct: Double? = nil, over25Pct: Double? = nil, cleanSheetPct: Double? = nil
    ) {
        self.matches = matches; self.withStats = withStats
        self.xgMatches = xgMatches; self.shotsMatches = shotsMatches
        self.cornersMatches = cornersMatches; self.cardsMatches = cardsMatches
        self.foulsMatches = foulsMatches
        self.goalsFor = goalsFor; self.goalsAgainst = goalsAgainst
        self.goalsForAvg = goalsForAvg; self.goalsAgainstAvg = goalsAgainstAvg
        self.xgFor = xgFor; self.xgAgainst = xgAgainst
        self.xgForAvg = xgForAvg; self.xgAgainstAvg = xgAgainstAvg
        self.shotsForAvg = shotsForAvg; self.shotsAgainstAvg = shotsAgainstAvg
        self.shotsOnTargetForAvg = shotsOnTargetForAvg
        self.cornersForAvg = cornersForAvg; self.cornersAgainstAvg = cornersAgainstAvg
        self.yellowForAvg = yellowForAvg; self.yellowAgainstAvg = yellowAgainstAvg
        self.redForAvg = redForAvg; self.foulsForAvg = foulsForAvg
        self.bttsPct = bttsPct; self.over25Pct = over25Pct; self.cleanSheetPct = cleanSheetPct
    }

    enum CodingKeys: String, CodingKey {
        case matches, withStats = "with_stats"
        case xgMatches = "xg_matches", shotsMatches = "shots_matches"
        case cornersMatches = "corners_matches", cardsMatches = "cards_matches"
        case foulsMatches = "fouls_matches"
        case goalsFor = "goals_for", goalsAgainst = "goals_against"
        case goalsForAvg = "goals_for_avg", goalsAgainstAvg = "goals_against_avg"
        case xgFor = "xg_for", xgAgainst = "xg_against"
        case xgForAvg = "xg_for_avg", xgAgainstAvg = "xg_against_avg"
        case shotsForAvg = "shots_for_avg", shotsAgainstAvg = "shots_against_avg"
        case shotsOnTargetForAvg = "shots_on_target_for_avg"
        case cornersForAvg = "corners_for_avg", cornersAgainstAvg = "corners_against_avg"
        case yellowForAvg = "yellow_for_avg", yellowAgainstAvg = "yellow_against_avg"
        case redForAvg = "red_for_avg", foulsForAvg = "fouls_for_avg"
        case bttsPct = "btts_pct", over25Pct = "over25_pct"
        case cleanSheetPct = "clean_sheet_pct"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matches = try c.decodeIfPresent(Int.self, forKey: .matches) ?? 0
        withStats = try c.decodeIfPresent(Int.self, forKey: .withStats) ?? 0
        xgMatches = try c.decodeIfPresent(Int.self, forKey: .xgMatches) ?? 0
        shotsMatches = try c.decodeIfPresent(Int.self, forKey: .shotsMatches) ?? 0
        cornersMatches = try c.decodeIfPresent(Int.self, forKey: .cornersMatches) ?? 0
        cardsMatches = try c.decodeIfPresent(Int.self, forKey: .cardsMatches) ?? 0
        foulsMatches = try c.decodeIfPresent(Int.self, forKey: .foulsMatches) ?? 0
        func d(_ key: CodingKeys) throws -> Double? {
            try c.decodeIfPresent(Double.self, forKey: key)
        }
        func i(_ key: CodingKeys) throws -> Int? {
            try c.decodeIfPresent(Int.self, forKey: key)
        }
        goalsFor = try i(.goalsFor); goalsAgainst = try i(.goalsAgainst)
        goalsForAvg = try d(.goalsForAvg); goalsAgainstAvg = try d(.goalsAgainstAvg)
        xgFor = try d(.xgFor); xgAgainst = try d(.xgAgainst)
        xgForAvg = try d(.xgForAvg); xgAgainstAvg = try d(.xgAgainstAvg)
        shotsForAvg = try d(.shotsForAvg); shotsAgainstAvg = try d(.shotsAgainstAvg)
        shotsOnTargetForAvg = try d(.shotsOnTargetForAvg)
        cornersForAvg = try d(.cornersForAvg); cornersAgainstAvg = try d(.cornersAgainstAvg)
        yellowForAvg = try d(.yellowForAvg); yellowAgainstAvg = try d(.yellowAgainstAvg)
        redForAvg = try d(.redForAvg); foulsForAvg = try d(.foulsForAvg)
        bttsPct = try d(.bttsPct); over25Pct = try d(.over25Pct)
        cleanSheetPct = try d(.cleanSheetPct)
    }
}

/// Egy kanonikus meccs teljes, ellenőrzött képe (S10).
public struct MatchDetail: Decodable, Equatable, Sendable {
    public let id: UUID
    public let kickoffAt: Date
    public let kickoffPrecision: String
    /// A verseny időzónája (IANA név), amiben a kezdés helyi ideje értendő.
    /// Régi válaszokból hiányozhat, ezért opcionális.
    public let competitionTimezone: String?
    public let status: String
    public let roundLabel: String?
    /// A verseny kanonikus azonosítója (a részletező verseny-hivatkozásához).
    /// A backend mindig küldi; a régi fixture-ökből és a korábbi válaszokból
    /// hiányozhat, ezért opcionális (a szerződés-drift elleni kulcshalmaz-teszt
    /// ettől még a mezőt elvárja a válaszban).
    public let competitionId: UUID?
    /// A két csapat kanonikus azonosítója (entitáslinkekhez). Régi válaszokból
    /// hiányozhat, ezért opcionális; a kontrakt-kulcshalmaz teszt mégis elvárja.
    public let homeTeamId: UUID?
    public let awayTeamId: UUID?
    public let competitionName: String
    public let countryCode: String?
    public let countryName: String?
    public let tier: Int
    public let priority: Int
    public let seasonLabel: String
    public let homeName: String
    public let awayName: String
    public let homeLogo: String?
    public let awayLogo: String?
    public let homeElo: Double?
    public let awayElo: Double?
    public let homeFt: Int?
    public let awayFt: Int?
    public let homeHt: Int?
    public let awayHt: Int?
    public let homeEt: Int?
    public let awayEt: Int?
    public let homePens: Int?
    public let awayPens: Int?
    public let decidedBy: String?
    public let referee: String?
    /// A meccs helyszíne (stadion) — új backend-mező, régi válaszokból
    /// hiányozhat, ezért opcionális.
    public let venue: VenueInfo?
    /// Az időjárás a kezdés helyszínén — új backend-mező, régi válaszokból
    /// hiányozhat, ezért opcionális.
    public let weather: WeatherInfo?
    public let statsSource: String?
    public let statsCapturedAt: Date?
    public let homeShots: Int?
    public let awayShots: Int?
    public let homeShotsOnTarget: Int?
    public let awayShotsOnTarget: Int?
    public let homeCorners: Int?
    public let awayCorners: Int?
    public let homeYellow: Int?
    public let awayYellow: Int?
    public let homeRed: Int?
    public let awayRed: Int?
    public let homeFouls: Int?
    public let awayFouls: Int?
    public let homeXg: Double?
    public let awayXg: Double?
    public let odds: OddsSnapshot?
    public let marketCount: Int?
    public let oddsSource: String?
    public let oddsCapturedAt: Date?
    public let oddsTrustState: String?
    public let gateState: PublishState?
    public let gateBlockers: [Blocker]
    public let gateEvaluatedAt: Date?
    public let gateRuleSetVersion: String?
    public let publishDate: String?
    /// Az utolsó öt lejátszott meccs (a meccs kezdete előtt) — opcionális, hogy
    /// a régi fixture-ök és a minta is dekódolható maradjon.
    public let homeForm: [FormEntry]?
    public let awayForm: [FormEntry]?
    public let headToHead: [HeadToHeadEntry]?
    /// S221: a H2H-listából számolt összesítő (coverage mezővel).
    public let h2hSummary: H2HSummary?
    /// S234: csapatonkénti pre-match mutatók az utolsó öt meccsből.
    public let homePrematch: PrematchStats?
    public let awayPrematch: PrematchStats?
    /// A két csapat következő meccsei (legfeljebb 3-3).
    public let homeNext: [NextMatchEntry]?
    public let awayNext: [NextMatchEntry]?
    /// A csapatok helyezése a verseny aktuális tabelláján (ha van).
    public let homePosition: Int?
    public let awayPosition: Int?
    /// A tabella kivágása a két csapat helyezése körül.
    public let tableSlice: [CompetitionStanding]?
    /// A meccs eseményeinek idővonala (perc szerint rendezve). Régi válaszokból
    /// hiányozhat, ezért opcionális; a nézet a hiányt üres listaként kezeli.
    public let incidents: [MatchIncident]?
    /// S113: research gazdag szekciói. Régi válaszokban a kulcs hiányozhat.
    public let insight: MatchInsight?
    /// S181: a forrásból eltárolt kattintható linkek; régi válaszokból hiányozhat.
    public let links: [MatchLink]?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case id
        case kickoffAt = "kickoff_at"
        case kickoffPrecision = "kickoff_precision"
        case competitionTimezone = "competition_timezone"
        case status
        case roundLabel = "round_label"
        case competitionId = "competition_id"
        case homeTeamId = "home_team_id"
        case awayTeamId = "away_team_id"
        case competitionName = "competition_name"
        case countryCode = "country_code"
        case countryName = "country_name"
        case tier, priority
        case seasonLabel = "season_label"
        case homeName = "home_name"
        case awayName = "away_name"
        case homeLogo = "home_logo"
        case awayLogo = "away_logo"
        case homeElo = "home_elo"
        case awayElo = "away_elo"
        case homeFt = "home_ft"
        case awayFt = "away_ft"
        case homeHt = "home_ht"
        case awayHt = "away_ht"
        case homeEt = "home_et"
        case awayEt = "away_et"
        case homePens = "home_pens"
        case awayPens = "away_pens"
        case decidedBy = "decided_by"
        case referee
        case venue
        case weather
        case statsSource = "stats_source"
        case statsCapturedAt = "stats_captured_at"
        case homeShots = "home_shots"
        case awayShots = "away_shots"
        case homeShotsOnTarget = "home_shots_on_target"
        case awayShotsOnTarget = "away_shots_on_target"
        case homeCorners = "home_corners"
        case awayCorners = "away_corners"
        case homeYellow = "home_yellow"
        case awayYellow = "away_yellow"
        case homeRed = "home_red"
        case awayRed = "away_red"
        case homeFouls = "home_fouls"
        case awayFouls = "away_fouls"
        case homeXg = "home_xg"
        case awayXg = "away_xg"
        case odds
        case marketCount = "market_count"
        case oddsSource = "odds_source"
        case oddsCapturedAt = "odds_captured_at"
        case oddsTrustState = "odds_trust_state"
        case gateState = "gate_state"
        case gateBlockers = "gate_blockers"
        case gateEvaluatedAt = "gate_evaluated_at"
        case gateRuleSetVersion = "gate_rule_set_version"
        case publishDate = "publish_date"
        case homeForm = "home_form"
        case awayForm = "away_form"
        case headToHead = "head_to_head"
        case h2hSummary = "h2h_summary"
        case homePrematch = "home_prematch"
        case awayPrematch = "away_prematch"
        case homeNext = "home_next"
        case awayNext = "away_next"
        case homePosition = "home_position"
        case awayPosition = "away_position"
        case tableSlice = "table_slice"
        case incidents
        case insight
        case links
    }
}

/// Egy meccsesemény az idővonalon. A szerződés szerint minden mező a
/// `minute`/`incident_type` kivételével hiányozhat; az ismeretlen
/// `incident_type` értéket nem elutasítjuk, hanem `.other` kategóriaként
/// jelenítjük meg, hogy egy új forrás-esemény se törje el a dekódolást.
public struct MatchIncident: Decodable, Equatable, Sendable {
    public let minute: Int?
    public let incidentType: String
    public let side: String?
    public let playerName: String?
    public let relatedPlayerName: String?
    public let detail: String?
    public let scoreAfterHome: Int?
    public let scoreAfterAway: Int?

    enum CodingKeys: String, CodingKey {
        case minute
        case incidentType = "incident_type"
        case side
        case playerName = "player_name"
        case relatedPlayerName = "related_player_name"
        case detail
        case scoreAfterHome = "score_after_home"
        case scoreAfterAway = "score_after_away"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        minute = try container.decodeIfPresent(Int.self, forKey: .minute)
        incidentType = try container.decodeIfPresent(String.self, forKey: .incidentType) ?? ""
        side = try container.decodeIfPresent(String.self, forKey: .side)
        playerName = try container.decodeIfPresent(String.self, forKey: .playerName)
        relatedPlayerName = try container.decodeIfPresent(String.self, forKey: .relatedPlayerName)
        detail = try container.decodeIfPresent(String.self, forKey: .detail)
        scoreAfterHome = try container.decodeIfPresent(Int.self, forKey: .scoreAfterHome)
        scoreAfterAway = try container.decodeIfPresent(Int.self, forKey: .scoreAfterAway)
    }

    /// A nyers `side` érték: a szerződés a `home`/`away` értékeket használja,
    /// de ismeretlen érték esetén sem dobunk, csak semlegesnek kezeljük.
    public var isHome: Bool { side == "home" }
    public var isAway: Bool { side == "away" }

    /// Az esemény ismert kategóriája; az ismeretlen forrás-stringet megőrzi.
    public var kind: MatchIncidentKind { MatchIncidentKind(rawType: incidentType) }
}

/// Az idővonalon ismert eseménytípusok. Az ismeretlen értéket az `.other`
/// hordozza, így a megjelenítés és a felolvasás is tudja kezelni.
public enum MatchIncidentKind: Equatable, Sendable {
    case goal
    case card
    case substitution
    case half
    case addedTime
    case varReview
    case missedPenalty
    case penaltyShootout
    case other(String)

    public init(rawType: String) {
        switch rawType.lowercased() {
        case "goal": self = .goal
        case "card": self = .card
        case "substitution": self = .substitution
        case "half": self = .half
        case "addedtime": self = .addedTime
        case "var": self = .varReview
        case "missedpenalty": self = .missedPenalty
        case "penaltyshootout": self = .penaltyShootout
        default: self = .other(rawType)
        }
    }
}

/// Egy soron következő meccs a csapat szemszögéből.
public struct NextMatchEntry: Decodable, Equatable, Sendable, Identifiable {
    public let matchId: UUID
    public let kickoffAt: Date
    public let competitionName: String
    public let opponentName: String
    public let isHome: Bool
    /// S221: a következő meccs két csapatának címere (hiány `nil`).
    public let homeLogo: String?
    public let awayLogo: String?

    public var id: UUID { matchId }

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case kickoffAt = "kickoff_at"
        case competitionName = "competition_name"
        case opponentName = "opponent_name"
        case isHome = "is_home"
        case homeLogo = "home_logo"
        case awayLogo = "away_logo"
    }
}

/// Egy korábbi meccs a forma-mutatóhoz (a csapat szemszögéből).
public struct FormEntry: Decodable, Equatable, Sendable, Identifiable {
    public let matchId: UUID
    public let kickoffAt: Date
    public let competitionName: String
    public let opponentName: String
    public let isHome: Bool
    public let teamGoals: Int
    public let opponentGoals: Int
    /// "W" | "D" | "L"
    public let outcome: String

    public var id: UUID { matchId }

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case kickoffAt = "kickoff_at"
        case competitionName = "competition_name"
        case opponentName = "opponent_name"
        case isHome = "is_home"
        case teamGoals = "team_goals"
        case opponentGoals = "opponent_goals"
        case outcome
    }
}

/// Egy korábbi egymás elleni meccs.
public struct HeadToHeadEntry: Decodable, Equatable, Sendable, Identifiable {
    public let matchId: UUID
    public let kickoffAt: Date
    public let competitionName: String
    public let homeName: String
    public let awayName: String
    public let homeGoals: Int?
    public let awayGoals: Int?
    /// S221: opcionális meccs-szintű mutatók; hiány `nil`, nem 0.
    public let homeCorners: Int?
    public let awayCorners: Int?
    public let homeYellow: Int?
    public let awayYellow: Int?
    public let homeRed: Int?
    public let awayRed: Int?
    public let homeXg: Double?
    public let awayXg: Double?

    public var id: UUID { matchId }

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case kickoffAt = "kickoff_at"
        case competitionName = "competition_name"
        case homeName = "home_name"
        case awayName = "away_name"
        case homeGoals = "home_goals"
        case awayGoals = "away_goals"
        case homeCorners = "home_corners"
        case awayCorners = "away_corners"
        case homeYellow = "home_yellow"
        case awayYellow = "away_yellow"
        case homeRed = "home_red"
        case awayRed = "away_red"
        case homeXg = "home_xg"
        case awayXg = "away_xg"
    }
}

/// S221: az egymás elleni meccsekből számolt összesítő. A számok csak akkor
/// jelennek meg, ha a backendnek volt miből számolnia (`with_stats`).
public struct H2HSummary: Decodable, Equatable, Sendable {
    public let matches: Int
    public let withStats: Int
    /// Mutatónkénti coverage: hány meccshez volt meg a mezőpár mindkét oldalon.
    /// Régi válaszokból hiányozhat, ezért 0 az alapérték.
    public let cornersMatches: Int
    public let cardsMatches: Int
    public let totalGoals: Int?
    public let bttsPct: Double?
    public let over25Pct: Double?
    public let cornersAvg: Double?
    public let cardsAvg: Double?

    public init(
        matches: Int, withStats: Int,
        totalGoals: Int?, bttsPct: Double?, over25Pct: Double?,
        cornersAvg: Double?, cardsAvg: Double?,
        cornersMatches: Int = 0, cardsMatches: Int = 0
    ) {
        self.matches = matches
        self.withStats = withStats
        self.cornersMatches = cornersMatches
        self.cardsMatches = cardsMatches
        self.totalGoals = totalGoals
        self.bttsPct = bttsPct
        self.over25Pct = over25Pct
        self.cornersAvg = cornersAvg
        self.cardsAvg = cardsAvg
    }

    enum CodingKeys: String, CodingKey {
        case matches
        case withStats = "with_stats"
        case cornersMatches = "corners_matches"
        case cardsMatches = "cards_matches"
        case totalGoals = "total_goals"
        case bttsPct = "btts_pct"
        case over25Pct = "over25_pct"
        case cornersAvg = "corners_avg"
        case cardsAvg = "cards_avg"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matches = try c.decodeIfPresent(Int.self, forKey: .matches) ?? 0
        withStats = try c.decodeIfPresent(Int.self, forKey: .withStats) ?? 0
        cornersMatches = try c.decodeIfPresent(Int.self, forKey: .cornersMatches) ?? 0
        cardsMatches = try c.decodeIfPresent(Int.self, forKey: .cardsMatches) ?? 0
        totalGoals = try c.decodeIfPresent(Int.self, forKey: .totalGoals)
        bttsPct = try c.decodeIfPresent(Double.self, forKey: .bttsPct)
        over25Pct = try c.decodeIfPresent(Double.self, forKey: .over25Pct)
        cornersAvg = try c.decodeIfPresent(Double.self, forKey: .cornersAvg)
        cardsAvg = try c.decodeIfPresent(Double.self, forKey: .cardsAvg)
    }
}

/// Egy kattintható, forrásból származó URL a meccshez. A felhasználó nem
/// adhat meg URL-t; a `Link` csak http(s) sémát engedélyez a nézetben.
public struct MatchLink: Codable, Equatable, Sendable, Identifiable {
    public let kind: String
    public let label: String
    public let url: String
    public let capturedAt: Date

    public var id: String { "\(kind)|\(url)" }

    enum CodingKeys: String, CodingKey {
        case kind, label, url
        case capturedAt = "captured_at"
    }
}


extension MatchDetail {
    /// Bajnoki tabella csak liga-formatumu versenyhez jelenhet meg; kupakhoz
    /// es sorozatokhoz nem (a backend is uresen adja ilyenkor a table_slice-t).
    public var showsLeagueTable: Bool {
        guard tier > 0 else { return false }
        guard let slice = tableSlice, !slice.isEmpty else { return false }
        let folded = competitionName.lowercased()
        let knockout = ["cup", "kupa", "copa", "coupe", "pokal", "trophy",
                        "play-off", "playoff", "beker", "super cup", "szuperkupa"]
        return !knockout.contains { folded.contains($0) }
    }

    /// Kupa/sorozat jeloles a KPI-savhoz.
    public var isKnockoutOrSeries: Bool {
        if showsLeagueTable { return false }
        if tier == 0 { return true }
        let folded = competitionName.lowercased()
        return ["cup", "kupa", "copa", "coupe", "pokal", "trophy"].contains { folded.contains($0) }
    }
}
