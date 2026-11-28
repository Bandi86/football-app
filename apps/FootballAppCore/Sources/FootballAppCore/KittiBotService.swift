import Foundation

public protocol KittiBotServing: Sendable {
    func day(for date: Date) async throws -> KittiBotDayDTO
}

/// Olvasó HTTP-kliens a `/v1/kittibot/day/{date}` végponthoz.
public struct HTTPKittiBotService: KittiBotServing {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession

    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
    }

    public func day(for date: Date) async throws -> KittiBotDayDTO {
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/kittibot/day/\(Self.format(date))"))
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
                return try APIDecoding.makeDecoder().decode(KittiBotDayDTO.self, from: data)
            } catch {
                throw APIError.decoding
            }
        case 401:
            throw APIError.unauthorized
        default:
            throw APIError.server
        }
    }

    /// Két szelvény-téma közös előfordulási napjai (Venn-widget).
    public func themeOverlap(from: Date, to: Date) async throws -> [KittiBotThemeOverlapDTO] {
        var url = baseURL.appendingPathComponent("v1/kittibot/theme-overlap")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "from", value: Self.format(from)),
            URLQueryItem(name: "to", value: Self.format(to)),
        ]
        url = components.url!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(readToken)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { throw APIError.network }
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do { return try APIDecoding.makeDecoder().decode([KittiBotThemeOverlapDTO].self, from: data) }
            catch { throw APIError.decoding }
        case 401: throw APIError.unauthorized
        default: throw APIError.server
        }
    }

    private static func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
