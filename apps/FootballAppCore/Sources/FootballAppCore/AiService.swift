import Foundation

public protocol AiService {
    func ask(_ question: String) async throws -> AiAnswer
}

/// A helyi AI-t kizárólag a tokenes 127.0.0.1 API-n keresztül hívja;
/// a Magnitude/SearXNG végpontok nem részei a kliens szerződésének.
public struct HTTPAiService: AiService {
    private let baseURL: URL
    private let opsToken: String
    private let session: URLSession

    public init(baseURL: URL, opsToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.opsToken = opsToken
        self.session = session
    }

    public func ask(_ question: String) async throws -> AiAnswer {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw APIError.badRequest }
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/ai/ask"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(opsToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["question": trimmed])
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw APIError.network
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do {
                return try APIDecoding.makeDecoder().decode(AiAnswer.self, from: data)
            } catch {
                throw APIError.decoding
            }
        case 401:
            throw APIError.unauthorized
        case 400:
            throw APIError.badRequest
        case 503:
            throw APIError.server
        default:
            throw APIError.server
        }
    }
}
