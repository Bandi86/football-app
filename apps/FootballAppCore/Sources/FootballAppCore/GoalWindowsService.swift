import Foundation

public protocol GoalWindowsServing: Sendable {
    func goalWindows(at: String?, hours: Int, limit: Int) async throws -> GoalWindowsResponseDTO
}

/// Olvasó HTTP-kliens a `/v1/goal-windows` végponthoz. Az `at` RFC 3339 UTC
/// időpont; elhagyva a szerver a mostani időt használja.
public struct HTTPGoalWindowsService: GoalWindowsServing {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession

    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
    }

    public func goalWindows(at: String? = nil, hours: Int = 24,
                            limit: Int = 14) async throws -> GoalWindowsResponseDTO {
        var url = baseURL.appendingPathComponent("v1/goal-windows")
        var query = [
            URLQueryItem(name: "hours", value: String(hours)),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let at {
            query.append(URLQueryItem(name: "at", value: at))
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
                return try APIDecoding.makeDecoder().decode(GoalWindowsResponseDTO.self, from: data)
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
