import Foundation
import Testing
@testable import FootballAppCore

/// Szálbiztos tároló arra, hogy a `URLProtocol` callback szálán rögzített kérést
/// a teszt taszkjában lehessen ellenőrizni.
final class CapturedRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: URLRequest?

    func store(_ request: URLRequest) {
        lock.lock()
        defer { lock.unlock() }
        storage = request
    }

    var value: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

@Suite(.serialized)
struct HTTPDayServiceTests {
    private func makeService(
        handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> HTTPDayService {
        StubURLProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        return HTTPDayService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
    }

    private func response(_ url: URL?, _ code: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url!, statusCode: code, httpVersion: nil, headerFields: nil)!
    }

    private var sampleDate: Date {
        DayBoundary.calendar.date(
            from: DateComponents(year: 2026, month: 11, day: 9, hour: 12)
        )!
    }

    /// A kliens és az API ugyanazt a naphatárt használja: egy 23:30 UTC-s
    /// pillanat Budapesten már a következő nap.
    @Test func defaultCalendarUsesTheBudapestDayBoundary() {
        let late = ISO8601DateFormatter().date(from: "2026-11-29T23:30:00Z")!
        #expect(DayBoundary.dateKey(for: late) == "2026-11-30")
        #expect(HTTPDayService.formatDate(late, calendar: DayBoundary.calendar) == "2026-11-30")
        #expect(DayBoundary.dateKey(for: late.addingTimeInterval(-3600)) == "2026-11-29")
    }

    @Test func sendsBearerTokenAndParsesMatches() async throws {
        defer { StubURLProtocol.handler = nil }
        let captured = CapturedRequest()
        let service = makeService { request in
            captured.store(request)
            let body = """
            {"date":"2026-11-09","timezone":"Europe/Budapest","refreshed_at":"2026-11-09T20:15:00Z","matches":[
              {"id":"00000000-0000-0000-0000-000000000101","kickoff_at":"2026-11-09T18:00:00Z",
               "status":"scheduled","home":"Újpest","away":"Győr","home_score":null,"away_score":null,
               "publish_state":"verified_publish","blockers":[]}
            ]}
            """.data(using: .utf8)!
            return (self.response(request.url, 200), body)
        }
        let feed = try await service.day(for: sampleDate)
        let request = try #require(captured.value, "A stub nem rögzített kérést")
        #expect(request.url?.path == "/v1/day/2026-11-09")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token")
        #expect(feed.matches.count == 1)
        #expect(feed.matches[0].home == "Újpest")
        #expect(feed.refreshedAt != nil, "refreshed_at dekódolva")
    }

    @Test func mapsStatusCodesToErrors() async {
        defer { StubURLProtocol.handler = nil }
        let cases: [(Int, APIError)] = [
            (401, .unauthorized),
            (400, .badRequest),
            (404, .server),
            (500, .server),
        ]
        for (code, expected) in cases {
            let service = makeService { request in (self.response(request.url, code), Data()) }
            do {
                _ = try await service.day(for: sampleDate)
                Issue.record("Várt hiba a \(code) státuszra")
            } catch let error as APIError {
                #expect(error == expected)
            } catch {
                Issue.record("Váratlan hibatípus: \(error)")
            }
        }
    }

    /// A `URLSession` a megszakított kérést `URLError(.cancelled)` formában dobja,
    /// amit a szolgáltatásnak `CancellationError`-rá kell alakítania, hogy a hívó
    /// figyelmen kívül hagyhassa (és ne hálózati hibaként jelenjen meg).
    @Test func cancellationIsRethrownAsCancellationError() async {
        defer { StubURLProtocol.handler = nil }
        let service = makeService { _ in
            throw URLError(.cancelled)
        }
        do {
            _ = try await service.day(for: sampleDate)
            Issue.record("Várt megszakítási hiba")
        } catch is CancellationError {
            // Elvárt: a megszakítást nem alakítjuk hálózati hibává.
        } catch {
            Issue.record("Váratlan hibatípus: \(error)")
        }
    }

    @Test func networkErrorMapsToNetwork() async {
        defer { StubURLProtocol.handler = nil }
        let service = makeService { _ in
            throw URLError(.notConnectedToInternet)
        }
        do {
            _ = try await service.day(for: sampleDate)
            Issue.record("Várt hálózati hiba")
        } catch let error as APIError {
            #expect(error == .network)
        } catch {
            Issue.record("Váratlan hibatípus: \(error)")
        }
    }

    @Test func badJSONMapsToDecoding() async {
        defer { StubURLProtocol.handler = nil }
        let service = makeService { request in
            (self.response(request.url, 200), Data("nem json".utf8))
        }
        do {
            _ = try await service.day(for: sampleDate)
            Issue.record("Várt decoding hiba")
        } catch let error as APIError {
            #expect(error == .decoding)
        } catch {
            Issue.record("Váratlan hibatípus: \(error)")
        }
    }

    // MARK: - S70 kézi eredménybevitel (ugyanebben a sorozatban a globális stub miatt)

    private func makeManualService(
        handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> HTTPManualEntryService {
        StubURLProtocol.handler = handler
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return HTTPManualEntryService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            opsToken: "ops-token",
            session: URLSession(configuration: config)
        )
    }

    private static func bodyData(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: 4096)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }

    @Test func manualResultSendsPutWithOpsToken() async throws {
        defer { StubURLProtocol.handler = nil }
        let captured = CapturedRequest()
        let matchId = UUID()
        let service = makeManualService { request in
            captured.store(request)
            let body = """
            {"match_id":"\(matchId.uuidString.lowercased())",
             "observation_id":"00000000-0000-0000-0000-0000000000aa",
             "audit_id":"00000000-0000-0000-0000-0000000000bb",
             "state":"provisional_publish"}
            """.data(using: .utf8)!
            return (self.response(request.url, 200), body)
        }
        let result = try await service.submitResult(
            matchId: matchId,
            request: ManualResultRequest(homeFt: 2, awayFt: 1, note: "kézi javítás")
        )
        let request = try #require(captured.value)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/v1/match/\(matchId.uuidString.lowercased())/manual-result")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer ops-token")
        let payload = try #require(Self.bodyData(request))
        let json = try #require(try JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(json["home_ft"] as? Int == 2)
        #expect(json["away_ft"] as? Int == 1)
        #expect(json["note"] as? String == "kézi javítás")
        #expect(result.state == "provisional_publish")
    }

    @Test func manualResultMapsStatusCodes() async throws {
        defer { StubURLProtocol.handler = nil }
        let matchId = UUID()
        for (code, expected) in [(401, APIError.unauthorized), (400, APIError.badRequest), (404, APIError.notFound), (500, APIError.server)] {
            let service = makeManualService { request in (self.response(request.url, code), Data()) }
            do {
                _ = try await service.submitResult(
                    matchId: matchId,
                    request: ManualResultRequest(homeFt: 1, awayFt: 0, note: "x")
                )
                Issue.record("a \(code) státusznak hibát kellett volna adnia")
            } catch let error as APIError {
                #expect(error == expected)
            }
        }
    }

    // MARK: - Teljes meccsszerkesztő (S71)

    private static func makeEditRequest(
        note: String = "javítás",
        withResult: Bool = true
    ) -> ManualEditRequest {
        ManualEditRequest(
            note: note,
            kickoffAt: Date(timeIntervalSince1970: 1_800_000_000),
            kickoffPrecision: "exact",
            status: "finished",
            homeFt: withResult ? 2 : nil,
            awayFt: withResult ? 1 : nil,
            homeHt: withResult ? 1 : nil,
            awayHt: withResult ? 0 : nil,
            homeEt: nil,
            awayEt: nil,
            homePens: nil,
            awayPens: nil,
            decidedBy: withResult ? "ft" : nil
        )
    }

    @Test func submitEditSendsPutWithFullResultBlock() async throws {
        defer { StubURLProtocol.handler = nil }
        let captured = CapturedRequest()
        let matchId = UUID()
        let service = makeManualService { request in
            captured.store(request)
            let body = """
            {"match_id":"\(matchId.uuidString.lowercased())",
             "observation_id":"00000000-0000-0000-0000-0000000000aa",
             "audit_id":"00000000-0000-0000-0000-0000000000bb",
             "state":"provisional_publish"}
            """.data(using: .utf8)!
            return (self.response(request.url, 200), body)
        }
        let result = try await service.submitEdit(
            matchId: matchId,
            request: Self.makeEditRequest()
        )
        let request = try #require(captured.value)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/v1/match/\(matchId.uuidString.lowercased())/manual-result")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer ops-token")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let payload = try #require(Self.bodyData(request))
        let json = try #require(try JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(json["kickoff_at"] as? String == "2027-01-15T08:00:00Z")
        #expect(json["status"] as? String == "finished")
        #expect(json["home_ft"] as? Int == 2)
        #expect(json["away_ft"] as? Int == 1)
        #expect(json["home_ht"] as? Int == 1)
        #expect(json["away_ht"] as? Int == 0)
        #expect(json["home_et"] is NSNull)
        #expect(json["decided_by"] as? String == "ft")
        #expect(result.state == "provisional_publish")
    }

    @Test func submitEditSurfacesServerMessageForBadRequest() async throws {
        defer { StubURLProtocol.handler = nil }
        let matchId = UUID()
        let service = makeManualService { request in
            let body = Data(#"{"code":"BAD_REQUEST","message":"A kezdés nem lehet a jövőben."}"#.utf8)
            return (self.response(request.url, 400), body)
        }
        do {
            _ = try await service.submitEdit(matchId: matchId, request: Self.makeEditRequest())
            Issue.record("a 400 státusznak hibát kellett volna adnia")
        } catch let error as APIError {
            #expect(error == .serverMessage("A kezdés nem lehet a jövőben."))
        }
    }

    @Test func submitEditFallsBackToBadRequestWithoutServerMessage() async throws {
        defer { StubURLProtocol.handler = nil }
        let matchId = UUID()
        for body in [Data(), Data(#"{"code":"BAD_REQUEST"}"#.utf8)] {
            let service = makeManualService { request in (self.response(request.url, 400), body) }
            do {
                _ = try await service.submitEdit(matchId: matchId, request: Self.makeEditRequest())
                Issue.record("a 400 státusznak hibát kellett volna adnia")
            } catch let error as APIError {
                #expect(error == .badRequest)
            }
        }
    }

    @Test func submitEditMapsConflictWithServerMessage() async throws {
        defer { StubURLProtocol.handler = nil }
        let matchId = UUID()
        let service = makeManualService { request in
            let body = Data(#"{"code":"CONFLICT","message":"Már létezik ilyen natural key."}"#.utf8)
            return (self.response(request.url, 409), body)
        }
        do {
            _ = try await service.submitEdit(matchId: matchId, request: Self.makeEditRequest())
            Issue.record("a 409 státusznak hibát kellett volna adnia")
        } catch let error as APIError {
            #expect(error == .conflict("Már létezik ilyen natural key."))
        }
    }

    /// A csapat- és versenylista ugyanazt a Budapest-napkulcsot kéri, mint a
    /// napi lista: 23:30 UTC már a következő nap, függetlenül a gép időzónájától.
    @Test func teamAndCompetitionServicesUseTheBudapestDayKey() async throws {
        defer { StubURLProtocol.handler = nil }
        let captured = CapturedRequest()
        StubURLProtocol.handler = { request in
            captured.store(request)
            return (self.response(request.url, 200), Data("[]".utf8))
        }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let late = ISO8601DateFormatter().date(from: "2026-11-29T23:30:00Z")!

        let teams = HTTPTeamService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        _ = try await teams.teams(date: late)
        #expect(captured.value?.url?.query?.contains("date=2026-11-30") == true)

        let competitions = HTTPCompetitionService(
            baseURL: URL(string: "http://127.0.0.1:56782")!,
            readToken: "test-token",
            session: session
        )
        _ = try await competitions.competitions(date: late)
        #expect(captured.value?.url?.query?.contains("date=2026-11-30") == true)
    }
}
