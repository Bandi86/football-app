import XCTest
import FootballAppCore
@testable import FootballApp

@MainActor
final class OpsModelTests: XCTestCase {
    private struct StubLoader: RuntimeInfoLoading {
        let result: Result<RuntimeInfo, APIError>
        func load() throws -> RuntimeInfo { try result.get() }
    }

    private struct StubService: OpsService {
        let status: Result<OpsStatus, APIError>
        let issues: Result<IssuesResponseDTO, APIError>
        let history: Result<HistoryResponseDTO, APIError>

        let summary: Result<OpsSummaryDTO, APIError>
        let audit: Result<AuditResponseDTO, APIError>
        let resolve: Result<ResolveResponseDTO, APIError>
        let summaryDateRecorder: ((String?) -> Void)?
        let sources: Result<OpsSourcesResponseDTO, APIError>
        let issuesResponder: ((IssuesQueryDTO) -> IssuesResponseDTO)?

        init(
            status: Result<OpsStatus, APIError>,
            issues: Result<IssuesResponseDTO, APIError>,
            history: Result<HistoryResponseDTO, APIError>,
            summary: Result<OpsSummaryDTO, APIError>,
            audit: Result<AuditResponseDTO, APIError>,
            resolve: Result<ResolveResponseDTO, APIError>,
            sources: Result<OpsSourcesResponseDTO, APIError> = .success(OpsSourcesResponseDTO(sources: [])),
            summaryDateRecorder: ((String?) -> Void)? = nil,
            issuesResponder: ((IssuesQueryDTO) -> IssuesResponseDTO)? = nil
        ) {
            self.status = status
            self.issues = issues
            self.history = history
            self.summary = summary
            self.audit = audit
            self.resolve = resolve
            self.sources = sources
            self.summaryDateRecorder = summaryDateRecorder
            self.issuesResponder = issuesResponder
        }

        func status() async throws -> OpsStatus { try status.get() }
        func sources() async throws -> OpsSourcesResponseDTO { try sources.get() }
        func issues(query: IssuesQueryDTO) async throws -> IssuesResponseDTO {
            if let issuesResponder { return issuesResponder(query) }
            return try issues.get()
        }
        func history(matchID: UUID, limit: Int) async throws -> HistoryResponseDTO { try history.get() }
        func notes(matchID: UUID) async throws -> NotesResponseDTO {
            NotesResponseDTO(notes: [], count: 0)
        }
        func addNote(matchID: UUID, author: String, body: String, kind: String) async throws -> MatchNoteDTO {
            throw APIError.network
        }
        func editNote(id: UUID, body: String, kind: String) async throws -> MatchNoteDTO {
            throw APIError.network
        }
        func summary(date: String?) async throws -> OpsSummaryDTO {
            summaryDateRecorder?(date)
            return try summary.get()
        }
        func audit(limit: Int, subjectKind: String?, subjectID: UUID?) async throws -> AuditResponseDTO { try audit.get() }
        func resolveIssue(id: UUID) async throws -> ResolveResponseDTO { try resolve.get() }
    }

    private let info = RuntimeInfo(port: 56782, readToken: "r", opsToken: "o")

    private static func decode<T: Decodable>(_ json: String) -> T {
        try! APIDecoding.makeDecoder().decode(T.self, from: Data(json.utf8))
    }

    private static func sampleStatus() -> OpsStatus {
        decode("""
        {"pending_jobs":1,"leased_jobs":0,"quarantined":0,"pending_reviews":2,
         "sources":[{"source_slug":"soccerway","mode":"canary","enabled":true,
                     "attempts_today":14,"daily_budget":14,"breaker_state":"closed"}]}
        """)
    }

    private static let issuesJSON = """
    {"issues":[{"id":"00000000-0000-0000-0000-000000000001","subject_kind":"match",
      "subject_id":"00000000-0000-0000-0000-000000000002","code":"missing_odds",
      "severity":"warning","first_seen_at":"2026-11-26T08:00:00Z",
      "last_seen_at":"2026-11-26T09:30:00Z","resolved_at":null,"source":"daily-check"}],
     "count":1}
    """

    private static func sampleIssues() -> IssuesResponseDTO { decode(issuesJSON) }

    private static func sampleHistory() -> HistoryResponseDTO {
        decode("""
        {"entries":[{"at":"2026-11-26T10:00:00Z","origin":"audit","actor":"ui",
          "action":"manual_match_edit","field_key":null,"before":null,"after":null,"source":null}]}
        """)
    }

    private static func sampleSummary() -> OpsSummaryDTO {
        decode("""
        {"date":"2026-11-25","open_total":1,"previous_day_total":0,
         "by_code":[{"code":"missing_odds","label_hu":"Hiányzó odds","count":1,"hard":0}],
         "top_actions":[],"headline_hu":"2026. 11. 25.: 1 nyitott hiányjel."}
        """)
    }

    private static func sampleAudit() -> AuditResponseDTO {
        decode("""
        {"entries":[{"id":"00000000-0000-0000-0000-000000000009","actor":"detect",
          "action":"issues_detected","subject_kind":"day","subject_id":null,
          "created_at":"2026-11-26T12:00:00Z"}],"count":1}
        """)
    }

    private static func sampleResolve() -> ResolveResponseDTO {
        decode("""
        {"issue_id":"00000000-0000-0000-0000-000000000001","resolved":true}
        """)
    }

    private func makeModel(
        status: Result<OpsStatus, APIError>? = nil,
        issues: Result<IssuesResponseDTO, APIError>? = nil,
        history: Result<HistoryResponseDTO, APIError>? = nil,
        summary: Result<OpsSummaryDTO, APIError>? = nil,
        audit: Result<AuditResponseDTO, APIError>? = nil,
        sources: Result<OpsSourcesResponseDTO, APIError>? = nil,
        summaryDateRecorder: ((String?) -> Void)? = nil,
        issuesResponder: ((IssuesQueryDTO) -> IssuesResponseDTO)? = nil
    ) -> OpsModel {
        OpsModel(
            loader: StubLoader(result: .success(info)),
            serviceFactory: { _ in
                StubService(
                    status: status ?? .success(Self.sampleStatus()),
                    issues: issues ?? .success(Self.sampleIssues()),
                    history: history ?? .success(Self.sampleHistory()),
                    summary: summary ?? .success(Self.sampleSummary()),
                    audit: audit ?? .success(Self.sampleAudit()),
                    resolve: .success(Self.sampleResolve()),
                    sources: sources ?? .success(OpsSourcesResponseDTO(sources: [])),
                    summaryDateRecorder: summaryDateRecorder,
                    issuesResponder: issuesResponder
                )
            }
        )
    }

    func testLoadedState() async {
        let status = Self.sampleStatus()
        let model = OpsModel(
            loader: StubLoader(result: .success(info)),
            serviceFactory: { _ in StubService(
                status: .success(status),
                issues: .success(Self.sampleIssues()),
                history: .success(Self.sampleHistory()),
                summary: .success(Self.sampleSummary()),
                audit: .success(Self.sampleAudit()),
                resolve: .success(Self.sampleResolve())
            ) }
        )
        await model.load()
        XCTAssertEqual(model.state, .loaded(status))
    }

    func testMissingOpsTokenIsUnauthorized() async {
        let model = OpsModel(
            loader: StubLoader(result: .success(RuntimeInfo(port: 56782, readToken: "r"))),
            serviceFactory: nil
        )
        await model.load()
        XCTAssertEqual(model.state, .error(.unauthorized))
    }

    func testServiceFailureShowsError() async {
        let model = makeModel(status: .failure(.server))
        await model.load()
        XCTAssertEqual(model.state, .error(.server))
    }

    func testIssuesLoadIntoListState() async {
        let issues = Self.sampleIssues()
        let model = makeModel(issues: .success(issues))
        await model.loadIssues()
        XCTAssertEqual(model.issuesState, .loaded(issues))
    }

    func testEmptyIssueListIsNotAnError() async {
        let model = makeModel(issues: .success(IssuesResponseDTO(issues: [], count: 0)))
        await model.loadIssues()
        guard case .loaded(let response) = model.issuesState else {
            return XCTFail("Az üres lista is betöltött állapot")
        }
        XCTAssertEqual(response.count, 0)
    }

    func testIssueServiceFailureShowsError() async {
        let model = makeModel(issues: .failure(.unauthorized))
        await model.loadIssues()
        XCTAssertEqual(model.issuesState, .error(.unauthorized))
    }

    func testSelectingMatchIssueLoadsHistory() async {
        let history = Self.sampleHistory()
        let model = makeModel(history: .success(history))
        let issue = Self.sampleIssues().issues[0]
        model.selectIssue(issue)
        XCTAssertNotNil(model.selectedIssue)
        for _ in 0..<20 {
            if case .loaded = model.historyState { break }
            await Task.yield()
        }
        XCTAssertEqual(model.historyState, .loaded(history))
        model.closeIssue()
        XCTAssertNil(model.selectedIssue)
    }

    func testChangingFilterReloadsIssues() async {
        let model = makeModel()
        await model.loadIssues()
        model.query = IssuesQueryDTO(code: "identity_review", openOnly: true)
        for _ in 0..<20 {
            if case .loaded = model.issuesState { break }
            await Task.yield()
        }
        XCTAssertEqual(model.query.code, "identity_review")
        XCTAssertTrue(model.query.openOnly)
    }

    func testSummaryAndAuditLoadIntoStates() async {
        let model = makeModel()
        let summary = Self.sampleSummary()
        let audit = Self.sampleAudit()
        await model.loadSummary()
        await model.loadAudit()
        XCTAssertEqual(model.summaryState, .loaded(summary))
        XCTAssertEqual(model.auditState, .loaded(audit))
    }

    func testSummaryDateChangePassesSelectedDateToAPI() async {
        var requested: [String] = []
        let model = makeModel(summaryDateRecorder: { date in
            if let date { requested.append(date) }
        })
        await model.loadSummary()
        XCTAssertEqual(requested.first ?? "", model.summaryDate)

        model.summaryDate = "2026-11-20"
        for _ in 0..<20 {
            if requested.count >= 2 { break }
            await Task.yield()
        }
        XCTAssertEqual(requested.last ?? "", "2026-11-20")
    }

    func testAuditFilterChangeReloads() async {
        let model = makeModel()
        await model.loadAudit()
        model.auditSubjectKind = "match"
        for _ in 0..<20 {
            if case .loaded = model.auditState { break }
            await Task.yield()
        }
        XCTAssertEqual(model.auditSubjectKind, "match")
    }

    func testDefaultQueryShowsOnlyOpenIssues() {
        let model = makeModel()
        XCTAssertTrue(model.query.openOnly, "az Üzemeltetés alapból csak a nyitott jeleket kéri")
        XCTAssertEqual(model.scope, .global)
    }

    func testSwitchingToDayScopeRestrictsIssuesToToday() {
        let model = makeModel()
        let today = OpsFormatting.dateKey(Date())
        model.setScope(.day)
        XCTAssertEqual(model.scope, .day)
        XCTAssertEqual(model.query.scope, "day")
        XCTAssertEqual(model.query.date, today)
        XCTAssertEqual(model.summaryDate, today)
        model.setScope(.global)
        XCTAssertEqual(model.query.scope, "all")
        XCTAssertNil(model.query.date)
    }

    func testStaleIntegrityStatusExposesStaleVerdict() async {
        let stale: OpsStatus = Self.decode("""
        {"pending_jobs":0,"leased_jobs":0,"quarantined":0,"pending_reviews":0,
         "sources":[],
         "integrity":{"verdict":"FAIL","computed_at":"2026-11-20T08:40:38Z",
          "stale":true,"failed_checks":["unresolved_duplicate_fixture_groups"],
          "duplicate_kickoff_groups":0,"duplicate_fixture_groups":0,
          "unresolved_duplicate_fixture_groups":1,"orphan_provenance":0,
          "active_refs_to_merged":0,"active_match_refs_without_match":0,
          "pending_reviews":0,"withheld_gates":0,"failed_jobs":0,"open_breakers":0}}
        """)
        let model = makeModel(status: .success(stale))
        await model.load()
        guard case .loaded(let loaded) = model.state else {
            return XCTFail("a státusz nem töltődött be")
        }
        XCTAssertEqual(loaded.verdict, .stale)
        XCTAssertTrue(loaded.verdictExplanationHu.contains("elavult"))
    }

    func testResolveIssueRefreshesLists() async {
        let model = makeModel()
        await model.loadIssues()
        await model.resolveIssue(Self.sampleIssues().issues[0].id)
        XCTAssertEqual(model.issuesState, .loaded(Self.sampleIssues()))
    }

    private static func sampleSources() -> OpsSourcesResponseDTO {
        decode("""
        {"as_of":"2026-11-20T12:00:00Z","sources":[
          {"source_slug":"research","transport":"rust_http","mode":"live","enabled":true,
           "daily_budget":null,"attempts_today":4,"remaining_quota":null,
           "min_delay_ms":1000,"jitter_ms":50,
           "breaker":{"state":"closed","failure_count":0},
           "last_success":{"at":"2026-11-20T11:00:00Z","latency_ms":120,"byte_size":5000},
           "last_error":{"at":"2026-11-20T10:00:00Z","outcome":"timeout","http_status":null},
           "last_attempt":{"at":"2026-11-20T11:00:00Z","latency_ms":120,"byte_size":5000},
           "quota_blocked_24h":0,"breaker_open_24h":0,
           "coverage":{"total":4,"done":2,"no_data":0,"failed":1,"blocked":0,
                       "quarantined":1,"stale":0,"pending":0,"fetching":0,"skipped":0},
           "latest_quarantined_at":"2026-11-20T09:00:00Z",
           "pending_jobs":2,"next_job_at":"2026-11-20T12:30:00Z"}
        ]}
        """)
    }

    func testSourcesLoadIntoState() async {
        let sources = Self.sampleSources()
        let model = makeModel(sources: .success(sources))
        await model.loadSources()
        XCTAssertEqual(model.sourcesState, .loaded(sources))
        guard case .loaded(let loaded) = model.sourcesState else { return XCTFail() }
        XCTAssertEqual(loaded.sources.first?.dailyBudget, nil)
        XCTAssertEqual(loaded.sources.first?.coverage.quarantined, 1)
        XCTAssertEqual(loaded.sources.first?.breaker.state, "closed")
    }

    func testSourcesFailureShowsError() async {
        let model = makeModel(sources: .failure(.server))
        await model.loadSources()
        XCTAssertEqual(model.sourcesState, .error(.server))
    }

    func testLoadMoreIssuesUsesCursorAndMergesFacets() async {
        var queries: [IssuesQueryDTO] = []
        let page1: IssuesResponseDTO = Self.decode("""
        {"issues":[{"id":"00000000-0000-0000-0000-000000000001","subject_kind":"match",
          "subject_id":"00000000-0000-0000-0000-000000000002","code":"missing_odds",
          "severity":"warning","first_seen_at":"2026-11-26T08:00:00Z",
          "last_seen_at":"2026-11-26T09:30:00Z","resolved_at":null,"source":"daily-check",
          "subject_label":"Újpest – Győr · NB I"}],
         "count":1,"total":2,"next_cursor":"v1:recent:abc","has_more":true,
         "facets":{"by_code":[{"key":"missing_odds","count":2}],
                   "by_severity":[{"key":"warning","count":2}],
                   "by_source":[{"key":"daily-check","count":2}]}}
        """)
        let page2: IssuesResponseDTO = Self.decode("""
        {"issues":[{"id":"00000000-0000-0000-0000-000000000003","subject_kind":"team",
          "subject_id":"00000000-0000-0000-0000-000000000004","code":"identity_review",
          "severity":"info","first_seen_at":"2026-11-26T08:00:00Z",
          "last_seen_at":"2026-11-26T09:30:00Z","resolved_at":null,"source":"integrity",
          "subject_label":"Ferencváros"}],
         "count":1,"total":2,"next_cursor":null,"has_more":false}
        """)
        let model = makeModel(issuesResponder: { query in
            queries.append(query)
            return query.cursor == "v1:recent:abc" ? page2 : page1
        })
        await model.loadIssues()
        await model.loadMoreIssues()
        XCTAssertEqual(queries.count, 2)
        XCTAssertNil(queries[0].cursor)
        XCTAssertEqual(queries[1].cursor, "v1:recent:abc")
        XCTAssertNil(queries[1].offset, "cursor-os lapozásnál nem küldünk offsetet")
        guard case .loaded(let merged) = model.issuesState else { return XCTFail() }
        XCTAssertEqual(merged.issues.count, 2)
        XCTAssertEqual(merged.issues[1].subjectLabel, "Ferencváros")
        XCTAssertEqual(merged.total, 2)
        XCTAssertEqual(merged.hasMore, false)
        XCTAssertNil(merged.nextCursor)
        XCTAssertEqual(merged.facets?.byCode.first?.count, 2, "a facetek nem vesznek el lapozáskor")
        // Nincs tovább lap: újabb hívás nem indul.
        await model.loadMoreIssues()
        XCTAssertEqual(queries.count, 2)
    }
}
