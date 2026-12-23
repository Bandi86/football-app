import Foundation

/// A `/v1/goal-windows` válasz DTO-i: a következő órák meccseinek legvalószínűbb
/// 15 perces gólsávja a két csapat korábbi gólidőzítéséből becsülve.
public struct GoalWindowsResponseDTO: Codable, Equatable, Sendable {
    public let asOf: String
    public let hours: Int
    public let sampleMatches: Int
    public let minMatches: Int
    public let eligibleMatches: Int
    public let skippedMatches: Int
    public let windows: [GoalWindowRowDTO]

    enum CodingKeys: String, CodingKey {
        case asOf = "as_of"
        case hours
        case sampleMatches = "sample_matches"
        case minMatches = "min_matches"
        case eligibleMatches = "eligible_matches"
        case skippedMatches = "skipped_matches"
        case windows
    }

    public init(
        asOf: String,
        hours: Int,
        sampleMatches: Int,
        minMatches: Int,
        eligibleMatches: Int,
        skippedMatches: Int,
        windows: [GoalWindowRowDTO]
    ) {
        self.asOf = asOf
        self.hours = hours
        self.sampleMatches = sampleMatches
        self.minMatches = minMatches
        self.eligibleMatches = eligibleMatches
        self.skippedMatches = skippedMatches
        self.windows = windows
    }
}

public struct GoalWindowRowDTO: Codable, Equatable, Sendable, Identifiable {
    public let matchId: String
    public let kickoffAt: String
    public let competitionId: String
    public let competitionName: String
    public let homeTeamId: String
    public let home: String
    public let awayTeamId: String
    public let away: String
    public let homeSample: Int
    public let awaySample: Int
    public let windowIndex: Int
    public let windowLabel: String
    public let liftPct: Double
    public let expectedGoals: Double
    public let baselineExpectedGoals: Double
    public let peakExpectedGoals: Double
    public let windowExpectedGoals: [Double]

    public var id: String { matchId }

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case kickoffAt = "kickoff_at"
        case competitionId = "competition_id"
        case competitionName = "competition_name"
        case homeTeamId = "home_team_id"
        case home
        case awayTeamId = "away_team_id"
        case away
        case homeSample = "home_sample"
        case awaySample = "away_sample"
        case windowIndex = "window_index"
        case windowLabel = "window_label"
        case liftPct = "lift_pct"
        case expectedGoals = "expected_goals"
        case baselineExpectedGoals = "baseline_expected_goals"
        case peakExpectedGoals = "peak_expected_goals"
        case windowExpectedGoals = "window_expected_goals"
    }

    public init(
        matchId: String,
        kickoffAt: String,
        competitionId: String,
        competitionName: String,
        homeTeamId: String,
        home: String,
        awayTeamId: String,
        away: String,
        homeSample: Int,
        awaySample: Int,
        windowIndex: Int,
        windowLabel: String,
        liftPct: Double,
        expectedGoals: Double,
        baselineExpectedGoals: Double,
        peakExpectedGoals: Double,
        windowExpectedGoals: [Double]
    ) {
        self.matchId = matchId
        self.kickoffAt = kickoffAt
        self.competitionId = competitionId
        self.competitionName = competitionName
        self.homeTeamId = homeTeamId
        self.home = home
        self.awayTeamId = awayTeamId
        self.away = away
        self.homeSample = homeSample
        self.awaySample = awaySample
        self.windowIndex = windowIndex
        self.windowLabel = windowLabel
        self.liftPct = liftPct
        self.expectedGoals = expectedGoals
        self.baselineExpectedGoals = baselineExpectedGoals
        self.peakExpectedGoals = peakExpectedGoals
        self.windowExpectedGoals = windowExpectedGoals
    }
}
