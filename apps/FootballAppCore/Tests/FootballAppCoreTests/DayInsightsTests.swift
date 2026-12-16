import Foundation
import Testing
@testable import FootballAppCore

@Suite struct DayInsightsTests {
    private let json = """
    {"date":"2026-12-16","timezone":"Europe/Budapest","matches":[
      {"id":"00000000-0000-0000-0000-000000000001","kickoff_at":"2026-12-16T18:00:00Z","status":"live","home":"A","away":"B","publish_state":"verified_publish","blockers":[],"home_elo":1600,"away_elo":1400,"market_count":12,"odds":{"home":2.1,"draw":3.2,"away":3.5}},
      {"id":"00000000-0000-0000-0000-000000000002","kickoff_at":"2026-12-16T20:30:00Z","status":"scheduled","home":"C","away":"D","publish_state":"verified_publish","blockers":[],"home_elo":1500,"away_elo":1490},
      {"id":"00000000-0000-0000-0000-000000000003","kickoff_at":"2026-12-15T18:00:00Z","status":"finished","home":"E","away":"F","home_score":2,"away_score":1,"publish_state":"verified_publish","blockers":[]}
    ]}
    """

    private func matches() throws -> [DayMatch] {
        let now = ISO8601DateFormatter().date(from: "2026-12-16T17:00:00Z")!
        let response = try APIDecoding.makeDecoder().decode(DayResponse.self, from: Data(json.utf8))
        return response.matches
    }

    @Test func overviewCountsAndOrdersInsightsDeterministically() throws {
        let list = try matches()
        let now = ISO8601DateFormatter().date(from: "2026-12-16T17:00:00Z")!
        let overview = DayOverviewBuilder.build(matches: list, now: now)
        #expect(overview.total == 3)
        #expect(overview.live == 1)
        #expect(overview.upcoming == 1)
        #expect(overview.finished == 1)
        #expect(overview.withOdds == 1)
        #expect(overview.insights.map(\.kind) == [.liveNow, .nextKickoff, .eloGap, .marketDepth])
        #expect(overview.insights.first?.detail.contains("A – B") == true)
        #expect(overview.insights[2].detail.contains("200 pont") == true)
        #expect(overview.insights[3].detail.contains("12 piac") == true)
    }

    @Test func emptyDayHasNoInventedInsights() {
        let overview = DayOverviewBuilder.build(matches: [], now: Date())
        #expect(overview.total == 0)
        #expect(overview.insights.isEmpty)
        #expect(overview.withOdds == 0)
    }

    @Test func daySummaryDecodesModelProbabilities() throws {
        let summaryJSON = """
        {"date":"2026-12-16","timezone":"Europe/Budapest","model_version":"dixon-coles-eb-v2","matches":[
          {"match_id":"00000000-0000-0000-0000-000000000001","model_version":"dixon-coles-eb-v2",
           "home":0.5,"draw":0.25,"away":0.25,"over25":0.55,"btts_yes":0.6,
           "top_outcome":"home","top_probability":0.5}
        ]}
        """
        let dto = try APIDecoding.makeDecoder().decode(
            DaySummaryResponseDTO.self, from: Data(summaryJSON.utf8)
        )
        #expect(dto.modelVersion == "dixon-coles-eb-v2")
        #expect(dto.matches.count == 1)
        #expect(dto.matches[0].id == UUID(uuidString: "00000000-0000-0000-0000-000000000001"))
        #expect(dto.matches[0].home == 0.5)
        #expect(dto.matches[0].topOutcome == "home")
        #expect(dto.matches[0].over25 == 0.55)
    }
}
