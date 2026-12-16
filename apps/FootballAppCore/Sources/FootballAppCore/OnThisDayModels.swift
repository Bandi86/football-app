import Foundation

public struct OnThisDayMatchDTO: Decodable, Equatable, Sendable, Identifiable {
    public let matchId: UUID
    public let kickoffAt: Date
    public let homeName: String
    public let awayName: String
    public let homeFt: Int?
    public let awayFt: Int?
    public let competitionName: String
    public var id: UUID { matchId }
    enum CodingKeys: String, CodingKey {
        case matchId = "match_id", kickoffAt = "kickoff_at"
        case homeName = "home_name", awayName = "away_name"
        case homeFt = "home_ft", awayFt = "away_ft"
        case competitionName = "competition_name"
    }
}

public struct OnThisDayResponseDTO: Decodable, Equatable, Sendable {
    public let month: Int
    public let day: Int
    public let matches: [OnThisDayMatchDTO]
}

public protocol OnThisDayService: Sendable {
    func load(month: Int, day: Int, limit: Int) async throws -> OnThisDayResponseDTO
}

public struct HTTPOnThisDayService: OnThisDayService {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession
    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL; self.readToken = readToken; self.session = session
    }
    public func load(month: Int, day: Int, limit: Int = 5) async throws -> OnThisDayResponseDTO {
        var components = URLComponents(url: baseURL.appendingPathComponent("v1/history/on-this-day"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "month", value: "\(month)"),
            URLQueryItem(name: "day", value: "\(day)"),
            URLQueryItem(name: "limit", value: "\(limit)"),
        ]
        guard let url = components?.url else { throw APIError.network }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(readToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do { return try APIDecoding.makeDecoder().decode(OnThisDayResponseDTO.self, from: data) }
            catch { throw APIError.decoding }
        case 401: throw APIError.unauthorized
        case 400: throw APIError.badRequest
        default: throw APIError.server
        }
    }
}
