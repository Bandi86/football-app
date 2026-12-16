import Foundation

public struct TeamMetricRowDTO: Decodable, Equatable, Sendable, Identifiable {
    public let key: String
    public let label: String
    public let category: String
    public let teamAvg: Double
    public let leagueAvg: Double
    public let teamTotal: Double?
    public let leagueTotal: Double?
    public let diffPct: Double
    public let sample: Int
    public let leagueSample: Int
    public let unit: String
    public let higherIsBetter: Bool
    public let direction: String

    public var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, label, category, unit, direction, sample
        case teamAvg = "team_avg"
        case leagueAvg = "league_avg"
        case teamTotal = "team_total"
        case leagueTotal = "league_total"
        case diffPct = "diff_pct"
        case leagueSample = "league_sample"
        case higherIsBetter = "higher_is_better"
    }
}

public struct MetricHighlightDTO: Decodable, Equatable, Sendable, Identifiable {
    public let kind: String
    public let metricKey: String
    public let label: String
    public let detail: String
    public let diffPct: Double
    public var id: String { metricKey + kind }

    enum CodingKeys: String, CodingKey {
        case kind, label, detail
        case metricKey = "metric_key"
        case diffPct = "diff_pct"
    }
}

public struct MetricCorrelationDTO: Decodable, Equatable, Sendable, Identifiable {
    public let key: String
    public let label: String
    public let detail: String
    public let sample: Int
    public let winPct: Double?
    public let drawPct: Double?
    public let lossPct: Double?
    public let noWinPct: Double?
    public let pointsPerMatch: Double?
    public let overallWinPct: Double?
    public let note: String
    public var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, label, detail, sample, note
        case winPct = "win_pct"
        case drawPct = "draw_pct"
        case lossPct = "loss_pct"
        case noWinPct = "no_win_pct"
        case pointsPerMatch = "points_per_match"
        case overallWinPct = "overall_win_pct"
    }
}

public struct TeamMetricsResponseDTO: Decodable, Equatable, Sendable {
    public let teamId: UUID
    public let teamName: String
    public let competitionId: UUID
    public let competitionName: String
    public let seasonId: UUID
    public let seasonLabel: String
    public let matchesPlayed: Int
    public let statsMatches: Int
    public let xgMatches: Int
    public let teamStatsMatches: Int?
    public let metrics: [TeamMetricRowDTO]
    public let strengths: [MetricHighlightDTO]
    public let weaknesses: [MetricHighlightDTO]
    public let correlations: [MetricCorrelationDTO]
    public let note: String

    enum CodingKeys: String, CodingKey {
        case metrics, strengths, weaknesses, correlations, note
        case teamId = "team_id"
        case teamName = "team_name"
        case competitionId = "competition_id"
        case competitionName = "competition_name"
        case seasonId = "season_id"
        case seasonLabel = "season_label"
        case matchesPlayed = "matches_played"
        case statsMatches = "stats_matches"
        case xgMatches = "xg_matches"
        case teamStatsMatches = "team_stats_matches"
    }
}

public protocol TeamMetricsService: Sendable {
    func load(teamId: UUID, competitionId: UUID?) async throws -> TeamMetricsResponseDTO
}

public struct HTTPTeamMetricsService: TeamMetricsService {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession
    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL; self.readToken = readToken; self.session = session
    }
    public func load(teamId: UUID, competitionId: UUID? = nil) async throws -> TeamMetricsResponseDTO {
        var comps = URLComponents(url: baseURL.appendingPathComponent("v1/team/\(teamId.uuidString.lowercased())/metrics"), resolvingAgainstBaseURL: false)
        if let competitionId {
            comps?.queryItems = [URLQueryItem(name: "competition_id", value: competitionId.uuidString.lowercased())]
        }
        guard let url = comps?.url else { throw APIError.network }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(readToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do { return try APIDecoding.makeDecoder().decode(TeamMetricsResponseDTO.self, from: data) }
            catch { throw APIError.decoding }
        case 401: throw APIError.unauthorized
        case 404: throw APIError.notFound
        case 400: throw APIError.badRequest
        default: throw APIError.server
        }
    }
}
