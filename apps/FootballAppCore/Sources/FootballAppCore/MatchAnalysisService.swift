import Foundation

/// A meccs-elemzés aggregátum (modell + piac + kontextus) read tokennel.
public protocol MatchAnalysisService: Sendable {
    func load(matchId: UUID) async throws -> MatchAnalysisResponseDTO
}

public struct HTTPMatchAnalysisService: MatchAnalysisService {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession

    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
    }

    public func load(matchId: UUID) async throws -> MatchAnalysisResponseDTO {
        var request = URLRequest(
            url: baseURL.appendingPathComponent("v1/match/\(matchId.uuidString.lowercased())/analysis")
        )
        request.setValue("Bearer \(readToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do { return try APIDecoding.makeDecoder().decode(MatchAnalysisResponseDTO.self, from: data) }
            catch { throw APIError.decoding }
        case 401: throw APIError.unauthorized
        case 404: throw APIError.notFound
        case 400: throw APIError.badRequest
        default: throw APIError.server
        }
    }
}
