import Foundation
import Observation
import FootballAppCore

@MainActor
@Observable
final class TeamMetricsModel {
    var data: TeamMetricsResponseDTO?
    private let loader: any RuntimeInfoLoading
    private let serviceFactory: (RuntimeInfo) throws -> TeamMetricsService

    init(loader: any RuntimeInfoLoading = RuntimeInfoLoader(),
         serviceFactory: ((RuntimeInfo) throws -> TeamMetricsService)? = nil) {
        self.loader = loader
        self.serviceFactory = serviceFactory ?? Self.makeService
    }

    func load(teamId: UUID) async {
        do {
            let info = try loader.load()
            let service = try serviceFactory(info)
            data = try await service.load(teamId: teamId, competitionId: nil)
        } catch {
            data = nil
        }
    }

    private static func makeService(_ info: RuntimeInfo) throws -> TeamMetricsService {
        guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
            throw APIError.runtimeMissing
        }
        return HTTPTeamMetricsService(baseURL: baseURL, readToken: info.readToken)
    }
}
