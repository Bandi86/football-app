import Foundation

public protocol TrendsServing: Sendable {
    func trends(date: String?, window: Int, days: Int, limit: Int) async throws -> TrendsResponseDTO
}

/// Olvasó HTTP-kliens a `/v1/trends` végponthoz. A dátum a szerver
/// `YYYY-MM-DD` formátumában megy, ha a hívó megadja; különben a szerver
/// mai (budapesti) napját használja.
public struct HTTPTrendsService: TrendsServing {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession

    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
    }

    public func trends(date: String? = nil, window: Int = 20,
                       days: Int = 7, limit: Int = 30) async throws -> TrendsResponseDTO {
        var url = baseURL.appendingPathComponent("v1/trends")
        var query = [
            URLQueryItem(name: "window", value: String(window)),
            URLQueryItem(name: "days", value: String(days)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let date {
            query.append(URLQueryItem(name: "date", value: date))
        }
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
                return try APIDecoding.makeDecoder().decode(TrendsResponseDTO.self, from: data)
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
