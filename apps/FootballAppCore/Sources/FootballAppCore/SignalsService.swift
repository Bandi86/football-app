import Foundation

public protocol SignalsServing: Sendable {
    func signals(
        date: String?,
        upcomingOnly: Bool,
        market: String?,
        line: Double?,
        outcome: String?,
        competitionId: String?,
        minAvgPct: Double?,
        require: String?,
        limit: Int
    ) async throws -> SignalsResponseDTO
}

/// Olvasó HTTP-kliens a `/v1/signals` végponthoz.
public struct HTTPSignalsService: SignalsServing {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession

    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
    }

    public func signals(
        date: String? = nil,
        upcomingOnly: Bool = true,
        market: String? = nil,
        line: Double? = nil,
        outcome: String? = nil,
        competitionId: String? = nil,
        minAvgPct: Double? = nil,
        require: String? = nil,
        limit: Int = 5
    ) async throws -> SignalsResponseDTO {
        var url = baseURL.appendingPathComponent("v1/signals")
        var query = [
            URLQueryItem(name: "upcoming_only", value: upcomingOnly ? "true" : "false"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let date { query.append(URLQueryItem(name: "date", value: date)) }
        if let market, market != "all" { query.append(URLQueryItem(name: "market", value: market)) }
        if let line { query.append(URLQueryItem(name: "line", value: String(line))) }
        if let outcome, outcome != "all" { query.append(URLQueryItem(name: "outcome", value: outcome)) }
        if let competitionId {
            query.append(URLQueryItem(name: "competition_id", value: competitionId))
        }
        if let minAvgPct {
            query.append(URLQueryItem(name: "min_avg_pct", value: String(minAvgPct)))
        }
        if let require { query.append(URLQueryItem(name: "require", value: require)) }
        if var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            if let composed = components.url { url = composed }
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(readToken)", forHTTPHeaderField: "Authorization")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.network
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do {
                return try APIDecoding.makeDecoder().decode(SignalsResponseDTO.self, from: data)
            } catch {
                throw APIError.decoding
            }
        case 400:
            if let message = APIDecoding.serverErrorMessage(from: data) {
                throw APIError.serverMessage(message)
            }
            throw APIError.badRequest
        case 401:
            throw APIError.unauthorized
        case 404:
            throw APIError.notFound
        default:
            throw APIError.server
        }
    }
}
