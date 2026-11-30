import Foundation

public protocol ModelServing: Sendable {
    func overview() async throws -> ModelOverviewDTO
    func markets() async throws -> [ModelMarketDTO]
    func calibration(market: String) async throws -> [ModelCalibrationDTO]
    func valueBets(date: Date, minEdge: Double) async throws -> [ModelValueBetDTO]
    func coverage(from: Date, to: Date) async throws -> [ModelCoverageDTO]
}

/// Olvasó HTTP-kliens a `/v1/model/*` végpontokhoz. A dátumokat a szerver
/// `NaiveDate` formátumában (`yyyy-MM-dd`) küldjük.
public struct HTTPModelService: ModelServing {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession

    public init(baseURL: URL, readToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
    }

    public func overview() async throws -> ModelOverviewDTO {
        try await fetch("v1/model/overview")
    }

    public func markets() async throws -> [ModelMarketDTO] {
        try await fetch("v1/model/markets")
    }

    public func calibration(market: String) async throws -> [ModelCalibrationDTO] {
        try await fetch("v1/model/calibration", query: [
            URLQueryItem(name: "market", value: market)
        ])
    }

    public func valueBets(date: Date, minEdge: Double) async throws -> [ModelValueBetDTO] {
        try await fetch("v1/model/value-bets", query: [
            URLQueryItem(name: "date", value: Self.format(date)),
            URLQueryItem(name: "min_edge", value: String(format: "%.2f", minEdge))
        ])
    }

    public func coverage(from: Date, to: Date) async throws -> [ModelCoverageDTO] {
        try await fetch("v1/model/coverage", query: [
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
        case 404:
            throw APIError.notFound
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
