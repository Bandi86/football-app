import XCTest
@testable import FootballAppCore

/// A `/v1/goal-windows` szerződés, a magyar szövegek és a HTTP-kliens tesztjei.
final class GoalWindowsModelsTests: XCTestCase {
    private let sampleJSON = #"""
    {
      "as_of": "2026-12-27T12:00:00Z", "hours": 24,
      "sample_matches": 20, "min_matches": 5,
      "eligible_matches": 14, "skipped_matches": 3,
      "windows": [
        {
          "match_id": "55555555-5555-5555-5555-555555555555",
          "kickoff_at": "2026-12-27T14:00:00Z",
          "competition_id": "22222222-2222-2222-2222-222222222222",
          "competition_name": "Comp One",
          "home_team_id": "11111111-1111-1111-1111-111111111111",
          "home": "Team A",
          "away_team_id": "33333333-3333-3333-3333-333333333333",
          "away": "Team B",
          "home_sample": 5, "away_sample": 5,
          "window_index": 2, "window_label": "31–45'",
          "lift_pct": 275, "expected_goals": 1.6,
          "baseline_expected_goals": 0.267, "peak_expected_goals": 1.0,
          "window_expected_goals": [0.2, 0.2, 1.0, 0.0, 0.0, 0.2]
        }
      ]
    }
    """#

    func testDecodesGoalWindowsResponse() throws {
        let dto = try APIDecoding.makeDecoder()
            .decode(GoalWindowsResponseDTO.self, from: Data(sampleJSON.utf8))
        XCTAssertEqual(dto.asOf, "2026-12-27T12:00:00Z")
        XCTAssertEqual(dto.hours, 24)
        XCTAssertEqual(dto.sampleMatches, 20)
        XCTAssertEqual(dto.minMatches, 5)
        XCTAssertEqual(dto.eligibleMatches, 14)
        XCTAssertEqual(dto.skippedMatches, 3)
        let row = try XCTUnwrap(dto.windows.first)
        XCTAssertEqual(row.matchId, "55555555-5555-5555-5555-555555555555")
        XCTAssertEqual(row.competitionName, "Comp One")
        XCTAssertEqual(row.home, "Team A")
        XCTAssertEqual(row.away, "Team B")
        XCTAssertEqual(row.windowIndex, 2)
        XCTAssertEqual(row.windowLabel, "31–45'")
        XCTAssertEqual(row.liftPct, 275)
        XCTAssertEqual(row.expectedGoals, 1.6)
        XCTAssertEqual(row.windowExpectedGoals.count, 6)
        XCTAssertEqual(row.windowExpectedGoals[2], 1.0)
    }

    func testPresentationTextsAreHungarian() throws {
        let dto = try APIDecoding.makeDecoder()
            .decode(GoalWindowsResponseDTO.self, from: Data(sampleJSON.utf8))
        let row = try XCTUnwrap(dto.windows.first)
        XCTAssertEqual(GoalWindowsPresentation.matchTitle(row), "Team A – Team B")
        XCTAssertEqual(GoalWindowsPresentation.liftText(row), "+275%")
        XCTAssertEqual(
            GoalWindowsPresentation.countdownText(from: dto.asOf, to: row.kickoffAt),
            "2ó 0p múlva"
        )
        XCTAssertEqual(
            GoalWindowsPresentation.countdownText(from: "2026-12-27T14:00:00Z",
                                                   to: "2026-12-27T14:00:00Z"),
            "most"
        )
        XCTAssertEqual(
            GoalWindowsPresentation.countdownText(from: "2026-12-27T14:00:00Z",
                                                   to: "2026-12-27T14:30:00Z"),
            "30p múlva"
        )
        XCTAssertEqual(
            GoalWindowsPresentation.countdownText(from: "nem", to: "sem"),
            "időpont nincs"
        )
        XCTAssertEqual(
            GoalWindowsPresentation.summaryText(dto),
            "14 értékelt meccs · 3 kihagyva · 24 órás ablak"
        )
        let label = GoalWindowsPresentation.rowAccessibilityLabel(row, asOf: dto.asOf)
        XCTAssertTrue(label.contains("Team A – Team B"))
        XCTAssertTrue(label.contains("31–45' ablak"))
        XCTAssertTrue(label.contains("+275% emelés"))
        XCTAssertTrue(label.contains("2ó 0p múlva"))
        XCTAssertTrue(label.contains("Comp One"))
        XCTAssertTrue(label.contains("minta 5/5"))
    }

    func testServiceSendsQueryBearerAndDecodes() async throws {
        defer { StubURLProtocol.handler = nil }
        let captured = CapturedRequest()
        StubURLProtocol.handler = { request in
            captured.store(request)
            let response = HTTPURLResponse(
                url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil
            )!
            return (response, Data(self.sampleJSON.utf8))
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = HTTPGoalWindowsService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        let response = try await service.goalWindows(
            at: "2026-12-27T12:00:00Z", hours: 24, limit: 14
        )
        XCTAssertEqual(response.windows.count, 1)
        let request = try XCTUnwrap(captured.value)
        XCTAssertEqual(request.url?.path, "/v1/goal-windows")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        let query = try XCTUnwrap(URLComponents(url: try XCTUnwrap(request.url),
                                               resolvingAgainstBaseURL: false)?.queryItems)
        let items = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["at"], "2026-12-27T12:00:00Z")
        XCTAssertEqual(items["hours"], "24")
        XCTAssertEqual(items["limit"], "14")
    }

    func testServiceMapsErrorStatuses() async {
        defer { StubURLProtocol.handler = nil }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = HTTPGoalWindowsService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        let cases: [(Int, Data, APIError)] = [
            (401, Data(), .unauthorized),
            (400, Data(#"{"code":"BAD_REQUEST","message":"A hours 1 és 48 között legyen."}"#.utf8),
             .serverMessage("A hours 1 és 48 között legyen.")),
            (500, Data(), .server),
            (200, Data("not-json".utf8), .decoding)
        ]
        for (code, body, expected) in cases {
            StubURLProtocol.handler = { request in
                let response = HTTPURLResponse(
                    url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil
                )!
                return (response, body)
            }
            do {
                _ = try await service.goalWindows(hours: 24, limit: 14)
                XCTFail("Várt hiba a \(code) státuszra")
            } catch let error as APIError {
                XCTAssertEqual(error, expected, "status \(code)")
            } catch {
                XCTFail("Váratlan hibatípus: \(error)")
            }
        }
    }
}
