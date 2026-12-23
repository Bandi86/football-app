import XCTest
@testable import FootballAppCore

/// A `/v1/signals` szerződés, magyar szövegek és HTTP-kliens tesztjei.
final class SignalsModelsTests: XCTestCase {
    private let sampleJSON = #"""
    {
      "date": "2026-12-23",
      "as_of": "2026-12-23T13:00:00Z",
      "timezone": "Europe/Budapest",
      "upcoming_only": true,
      "limit": 5,
      "facets": {
        "markets": [{"key": "cards", "label": "Kártyák", "count": 1}],
        "outcomes": [{"key": "cards:4.5:over", "label": "Kártyák Over 4.5", "count": 1}],
        "competitions": [{"key": "22222222-2222-2222-2222-222222222222", "label": "Comp One", "count": 1}],
        "upcoming_matches": 12, "total_matches": 15
      },
      "signals": [
        {
          "rank": 1, "match_id": "55555555-5555-5555-5555-555555555555",
          "kickoff_at": "2026-12-23T19:45:00Z", "kickoff_local": "20:45",
          "home": "Team A", "away": "Team B",
          "competition_id": "22222222-2222-2222-2222-222222222222", "competition_name": "Comp One",
          "board_key": "cards:4.5:over", "market": "cards", "line": 4.5, "outcome": "over",
          "title": "Kártyák Over 4.5", "avg_pct": 75.0,
          "model_pct": 70.0, "forebet_pct": 80.0, "fair_market_pct": null,
          "best_odds": null, "best_odds_source": null, "sources": ["model", "forebet"]
        }
      ]
    }
    """#

    func testDecodesSignalsResponse() throws {
        let dto = try APIDecoding.makeDecoder()
            .decode(SignalsResponseDTO.self, from: Data(sampleJSON.utf8))
        XCTAssertEqual(dto.date, "2026-12-23")
        XCTAssertTrue(dto.upcomingOnly)
        XCTAssertEqual(dto.limit, 5)
        XCTAssertEqual(dto.facets.upcomingMatches, 12)
        XCTAssertEqual(dto.facets.totalMatches, 15)
        XCTAssertEqual(dto.facets.markets.first?.label, "Kártyák")
        XCTAssertEqual(dto.signals.count, 1)
        let row = try XCTUnwrap(dto.signals.first)
        XCTAssertEqual(row.title, "Kártyák Over 4.5")
        XCTAssertEqual(row.kickoffLocal, "20:45")
        XCTAssertEqual(row.avgPct, 75.0)
        XCTAssertEqual(row.modelPct, 70.0)
        XCTAssertEqual(row.forebetPct, 80.0)
        XCTAssertNil(row.fairMarketPct)
        XCTAssertNil(row.bestOdds)
        XCTAssertEqual(row.sources, ["model", "forebet"])
    }

    func testPresentationTextsAreHungarian() throws {
        let dto = try APIDecoding.makeDecoder()
            .decode(SignalsResponseDTO.self, from: Data(sampleJSON.utf8))
        let row = try XCTUnwrap(dto.signals.first)
        XCTAssertEqual(SignalsPresentation.matchTitle(row), "Team A – Team B")
        XCTAssertEqual(SignalsPresentation.percent(row.avgPct), "75.0%")
        XCTAssertEqual(SignalsPresentation.percent(nil), "–")
        XCTAssertEqual(SignalsPresentation.odds(row.bestOdds), "–")
        XCTAssertEqual(SignalsPresentation.odds(1.91), "1.91")
        XCTAssertEqual(SignalsPresentation.summaryText(dto),
                       "12 el nem kezdődött meccs · Top 5 · Átlag % szerint")
        XCTAssertEqual(SignalsPresentation.dateTitle("2026-12-23"), "23. december 2026.")
        XCTAssertEqual(SignalsPresentation.dateTitle("rossz"), "rossz")
        let label = SignalsPresentation.rowAccessibilityLabel(row)
        XCTAssertTrue(label.contains("1. Kártyák Over 4.5"))
        XCTAssertTrue(label.contains("Team A – Team B"))
        XCTAssertTrue(label.contains("Átlag 75.0%"))
        XCTAssertTrue(label.contains("Modell 70.0%"))
        XCTAssertTrue(label.contains("Forebet 80.0%"))
        XCTAssertTrue(label.contains("Legjobb odds –"))
    }

    func testServiceSendsFiltersBearerAndDecodes() async throws {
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
        let service = HTTPSignalsService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        let dto = try await service.signals(
            date: "2026-12-23", upcomingOnly: true, market: "cards", line: 4.5,
            outcome: "cards:4.5:over", competitionId: "22222222-2222-2222-2222-222222222222",
            minAvgPct: 60, require: "both", limit: 5
        )
        XCTAssertEqual(dto.signals.count, 1)
        let request = try XCTUnwrap(captured.value)
        XCTAssertEqual(request.url?.path, "/v1/signals")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        let query = try XCTUnwrap(URLComponents(url: try XCTUnwrap(request.url),
                                               resolvingAgainstBaseURL: false)?.queryItems)
        let items = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["date"], "2026-12-23")
        XCTAssertEqual(items["upcoming_only"], "true")
        XCTAssertEqual(items["market"], "cards")
        XCTAssertEqual(items["line"], "4.5")
        XCTAssertEqual(items["outcome"], "cards:4.5:over")
        XCTAssertEqual(items["min_avg_pct"], "60.0")
        XCTAssertEqual(items["require"], "both")
        XCTAssertEqual(items["limit"], "5")
    }

    func testServiceMapsErrorStatuses() async {
        defer { StubURLProtocol.handler = nil }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = HTTPSignalsService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        let cases: [(Int, Data, APIError)] = [
            (401, Data(), .unauthorized),
            (400, Data(#"{"code":"BAD_REQUEST","message":"A min_avg_pct 0 és 100 között legyen."}"#.utf8),
             .serverMessage("A min_avg_pct 0 és 100 között legyen.")),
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
                _ = try await service.signals(limit: 5)
                XCTFail("Várt hiba a \(code) státuszra")
            } catch let error as APIError {
                XCTAssertEqual(error, expected, "status \(code)")
            } catch {
                XCTFail("Váratlan hibatípus: \(error)")
            }
        }
    }
}
