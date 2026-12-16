import Foundation

public protocol DaySummaryService: Sendable {
    func load(for date: Date) async throws -> DaySummaryResponseDTO
}

public struct HTTPDaySummaryService: DaySummaryService {
    private let baseURL: URL
    private let readToken: String
    private let session: URLSession
    private let calendar: Calendar

    public init(baseURL: URL, readToken: String, session: URLSession = .shared,
                calendar: Calendar = DayBoundary.calendar) {
        self.baseURL = baseURL
        self.readToken = readToken
        self.session = session
        self.calendar = calendar
    }

    public func load(for date: Date) async throws -> DaySummaryResponseDTO {
        let key = DayBoundary.dateKey(for: date, using: calendar)
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/day/\(key)/summary"))
        request.setValue("Bearer \(readToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.network }
        switch http.statusCode {
        case 200...299:
            do { return try APIDecoding.makeDecoder().decode(DaySummaryResponseDTO.self, from: data) }
            catch { throw APIError.decoding }
        case 401: throw APIError.unauthorized
        case 404: throw APIError.notFound
        case 400: throw APIError.badRequest
        default: throw APIError.server
        }
    }
}
