import Foundation

public protocol KittiBotServing: Sendable {
    func day(for date: Date) async throws -> KittiBotDayDTO
    func stats(from: Date, to: Date) async throws -> [KittiBotThemeStatDTO]
    func rules() async throws -> KittiBotRulesDTO
    func themeOverlap(from: Date, to: Date) async throws -> [KittiBotThemeOverlapDTO]
}

/// Olvasó HTTP-kliens a `/v1/kittibot/*` végpontokhoz.
/// A dátumokat a szerver `NaiveDate` formátumában (`yyyy-MM-dd`) küldjük.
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
        try await fetch("v1/kittibot/day/\(Self.format(date))")
    }

    /// Téma-szintű összesítés a KPI-kártyákhoz.
    public func stats(from: Date, to: Date) async throws -> [KittiBotThemeStatDTO] {
        try await fetch("v1/kittibot/stats", query: [
            URLQueryItem(name: "from", value: Self.format(from)),
            URLQueryItem(name: "to", value: Self.format(to))
        ])
    }

    /// Aktuális kockázati szabályok a beállítás-panelhoz.
    public func rules() async throws -> KittiBotRulesDTO {
        try await fetch("v1/kittibot/rules")
    }

    /// Két szelvény-téma közös előfordulási napjai (Venn-widget).
    public func themeOverlap(from: Date, to: Date) async throws -> [KittiBotThemeOverlapDTO] {
        try await fetch("v1/kittibot/theme-overlap", query: [
            URLQueryItem(name: "from", value: Self.format(from)),
            URLQueryItem(name: "to", value: Self.format(to))
        ])
    }

    private func fetch<T: Decodable>(_ path: String,
                                     query: [URLQueryItem] = []) async throws -> T {
        var url = baseURL.appendingPathComponent(path)
        if !query.isEmpty,
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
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
                return try APIDecoding.makeDecoder().decode(T.self, from: data)
            } catch {
                throw APIError.decoding
            }
        case 401:
            throw APIError.unauthorized
        default:
            throw APIError.server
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
