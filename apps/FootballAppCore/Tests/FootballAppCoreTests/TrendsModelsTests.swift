import XCTest
@testable import FootballAppCore

/// A `/v1/trends` szerződésének és a megjelenítési szövegeknek a tesztjei.
final class TrendsModelsTests: XCTestCase {
    private let sampleJSON = #"""
    {
      "as_of": "2026-12-23", "window": 20, "days": 7,
      "boards": [
        {
          "key": "result", "title": "Eredmény-sorozat",
          "description": "Az aktuális győzelem/döntetlen/vereség sorozat.",
          "rows": [
            {
              "team_id": "11111111-1111-1111-1111-111111111111",
              "team_name": "Team A",
              "competition_id": "22222222-2222-2222-2222-222222222222",
              "competition_name": "Comp One",
              "next_kickoff_at": "2026-12-27T17:00:00Z",
              "next_opponent": "Opp 1",
              "next_is_home": true,
              "value": "W", "label": "Győzelem",
              "length": 3, "known": 5, "sample": 5, "hits": 3,
              "sequence": ["W", "W", "W", "L", "D"]
            }
          ]
        },
        {
          "key": "first_half_goal", "title": "Gól az 1. félidőben",
          "description": "Csak félidő-adattal.",
          "rows": [
            {
              "team_id": "33333333-3333-3333-3333-333333333333",
              "team_name": "Team B",
              "competition_id": "22222222-2222-2222-2222-222222222222",
              "competition_name": "Comp Two",
              "next_kickoff_at": "2026-12-26T18:00:00Z",
              "next_opponent": "Opp 2",
              "next_is_home": false,
              "value": "Y", "label": "Gól az 1. félidőben",
              "length": 2, "known": 4, "sample": 5, "hits": 3,
              "sequence": ["Y", "Y", "N", "Y"]
            }
          ]
        }
      ]
    }
    """#

    func testDecodesTrendsResponse() throws {
        let dto = try APIDecoding.makeDecoder()
            .decode(TrendsResponseDTO.self, from: Data(sampleJSON.utf8))
        XCTAssertEqual(dto.asOf, "2026-12-23")
        XCTAssertEqual(dto.window, 20)
        XCTAssertEqual(dto.days, 7)
        XCTAssertEqual(dto.boards.map(\.key), ["result", "first_half_goal"])
        let row = try XCTUnwrap(dto.boards.first?.rows.first)
        XCTAssertEqual(row.teamName, "Team A")
        XCTAssertEqual(row.nextOpponent, "Opp 1")
        XCTAssertTrue(row.nextIsHome)
        XCTAssertEqual(row.length, 3)
        XCTAssertEqual(row.known, 5)
        XCTAssertEqual(row.sample, 5)
        XCTAssertEqual(row.hits, 3)
        XCTAssertEqual(row.sequence, ["W", "W", "W", "L", "D"])
    }

    func testPresentationTextsAreHungarian() throws {
        let dto = try APIDecoding.makeDecoder()
            .decode(TrendsResponseDTO.self, from: Data(sampleJSON.utf8))
        let home = try XCTUnwrap(dto.boards.first?.rows.first)
        XCTAssertEqual(TrendsPresentation.nextMatchText(home), "vs Opp 1")
        XCTAssertEqual(TrendsPresentation.streakText(home), "3× Győzelem")
        XCTAssertEqual(TrendsPresentation.sampleText(home), "5 meccs")
        XCTAssertEqual(TrendsPresentation.summaryText(dto),
                       "20 meccses ablak · következő 7 nap · 2026-12-23")
        XCTAssertTrue(TrendsPresentation.kickoffText(from: "2026-12-27T12:00:00Z").contains("12. 27."))
        XCTAssertEqual(TrendsPresentation.kickoffText(from: "nem-datum"), "időpont nincs")

        let away = try XCTUnwrap(dto.boards.last?.rows.first)
        XCTAssertEqual(TrendsPresentation.nextMatchText(away), "@ Opp 2")
        XCTAssertEqual(TrendsPresentation.sampleText(away), "adat 4/5 meccs")

        let label = TrendsPresentation.rowAccessibilityLabel(home)
        XCTAssertTrue(label.contains("Team A"))
        XCTAssertTrue(label.contains("3× Győzelem"))
        XCTAssertTrue(label.contains("következő: vs Opp 1"))
        XCTAssertTrue(label.contains("sorozat: Gy Gy Gy V D"))

        XCTAssertEqual(TrendsPresentation.chipText("W"), "Gy")
        XCTAssertEqual(TrendsPresentation.chipText("Y"), "I")
        XCTAssertEqual(TrendsPresentation.chipText("N"), "N")
        XCTAssertEqual(TrendsPresentation.chipText("W-W"), "Gy-Gy")
        XCTAssertEqual(TrendsPresentation.chipText("D-L"), "D-V")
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
        let service = HTTPTrendsService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        let response = try await service.trends(
            date: "2026-12-23", window: 20, days: 7, limit: 30
        )
        XCTAssertEqual(response.boards.count, 2)
        let request = try XCTUnwrap(captured.value)
        XCTAssertEqual(request.url?.path, "/v1/trends")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        let query = try XCTUnwrap(URLComponents(url: try XCTUnwrap(request.url),
                                               resolvingAgainstBaseURL: false)?.queryItems)
        let items = Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["date"], "2026-12-23")
        XCTAssertEqual(items["window"], "20")
        XCTAssertEqual(items["days"], "7")
        XCTAssertEqual(items["limit"], "30")
    }

    func testServiceMapsErrorStatuses() async {
        defer { StubURLProtocol.handler = nil }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let service = HTTPTrendsService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        let cases: [(Int, Data, APIError)] = [
            (401, Data(), .unauthorized),
            (400, Data(#"{"code":"BAD_REQUEST","message":"A window 5 és 30 között legyen."}"#.utf8),
             .serverMessage("A window 5 és 30 között legyen.")),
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
                _ = try await service.trends(window: 20, days: 7, limit: 30)
                XCTFail("Várt hiba a \(code) státuszra")
            } catch let error as APIError {
                XCTAssertEqual(error, expected, "status \(code)")
            } catch {
                XCTFail("Váratlan hibatípus: \(error)")
            }
        }
    }
}
