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
        let system: Result<OpsSystemDTO, APIError>
        let issuesResponder: ((IssuesQueryDTO) async throws -> IssuesResponseDTO)?
        let auditResponder: ((AuditQueryDTO) throws -> AuditResponseDTO)?
        let resolveResponder: ((UUID, String, String) throws -> ResolveResponseDTO)?
        let systemResponder: (() throws -> OpsSystemDTO)?
        let statusResponder: (() async throws -> OpsStatus)?
        let sourcesResponder: (() async throws -> OpsSourcesResponseDTO)?
        let recorder: ((String) -> Void)?

        init(
            status: Result<OpsStatus, APIError>,
            issues: Result<IssuesResponseDTO, APIError>,
            history: Result<HistoryResponseDTO, APIError>,
            summary: Result<OpsSummaryDTO, APIError>,
            audit: Result<AuditResponseDTO, APIError>,
            resolve: Result<ResolveResponseDTO, APIError>,
            sources: Result<OpsSourcesResponseDTO, APIError> = .success(OpsSourcesResponseDTO(sources: [])),
            system: Result<OpsSystemDTO, APIError> = .success(OpsModelTests.sampleSystem()),
            summaryDateRecorder: ((String?) -> Void)? = nil,
            issuesResponder: ((IssuesQueryDTO) async throws -> IssuesResponseDTO)? = nil,
            auditResponder: ((AuditQueryDTO) throws -> AuditResponseDTO)? = nil,
            resolveResponder: ((UUID, String, String) throws -> ResolveResponseDTO)? = nil,
            systemResponder: (() throws -> OpsSystemDTO)? = nil,
            statusResponder: (() async throws -> OpsStatus)? = nil,
            sourcesResponder: (() async throws -> OpsSourcesResponseDTO)? = nil,
            recorder: ((String) -> Void)? = nil
        ) {
            self.status = status
            self.issues = issues
            self.history = history
            self.summary = summary
            self.audit = audit
            self.resolve = resolve
            self.sources = sources
            self.system = system
            self.summaryDateRecorder = summaryDateRecorder
            self.issuesResponder = issuesResponder
            self.auditResponder = auditResponder
            self.resolveResponder = resolveResponder
            self.systemResponder = systemResponder
            self.statusResponder = statusResponder
            self.sourcesResponder = sourcesResponder
            self.recorder = recorder
        }

        func status() async throws -> OpsStatus {
            recorder?("status")
            if let statusResponder { return try await statusResponder() }
            return try status.get()
        }
        func sources() async throws -> OpsSourcesResponseDTO {
            recorder?("sources")
            if let sourcesResponder { return try await sourcesResponder() }
            return try sources.get()
        }
        func system() async throws -> OpsSystemDTO {
            recorder?("system")
            if let systemResponder { return try systemResponder() }
            return try system.get()
        }
        func issues(query: IssuesQueryDTO) async throws -> IssuesResponseDTO {
            recorder?("issues")
            if let issuesResponder { return try await issuesResponder(query) }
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
            recorder?("summary")
            summaryDateRecorder?(date)
            return try summary.get()
        }
        func audit(query: AuditQueryDTO) async throws -> AuditResponseDTO {
            recorder?("audit")
            if let auditResponder { return try auditResponder(query) }
            return try audit.get()
        }
        func resolveIssue(id: UUID, reason: String, idempotencyKey: String) async throws -> ResolveResponseDTO {
            if let resolveResponder { return try resolveResponder(id, reason, idempotencyKey) }
            return try resolve.get()
        }
    }

    private let info = RuntimeInfo(port: 56782, readToken: "r", opsToken: "o")

    /// Aszinkron feltétel kivárása: a didSet-ek által indított Taskok
    /// végrehajtására kis lépésekben vár, hogy terhelés alatt se legyen verseny.
    private func waitUntil(
        timeout: TimeInterval = 2,
        _ condition: () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private nonisolated static func decode<T: Decodable>(_ json: String) -> T {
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

    nonisolated static func sampleSystem() -> OpsSystemDTO {
        decode("""
        {"as_of":"2026-11-20T12:00:00Z",
         "daemon":{"pid":4242,"started_at":"2026-11-20T09:00:00Z","uptime_seconds":10800},
         "worker":{"last_tick_at":"2026-11-20T11:59:30Z","pending_jobs":1,
                   "leased_jobs":0,"failed_jobs":0,
                   "next_run_at":"2026-11-20T12:30:00Z",
                   "next_runs":[{"source_slug":"research","due_at":"2026-11-20T12:30:00Z"}]},
         "database":{"size_bytes":1073741824,"matches":10,"teams":2,"issues":1,"audit_events":3},
         "publish_gates":{"verified_publish":5,"provisional_publish":1,
                          "withheld":2,"quarantined":0},
         "withheld_reasons":[{"rule_key":"MATCH_RESULT_REQUIRED","count":2}],
         "withheld_without_blocker":0}
        """)
    }

    private func makeModel(
        status: Result<OpsStatus, APIError>? = nil,
        issues: Result<IssuesResponseDTO, APIError>? = nil,
        history: Result<HistoryResponseDTO, APIError>? = nil,
        summary: Result<OpsSummaryDTO, APIError>? = nil,
        audit: Result<AuditResponseDTO, APIError>? = nil,
        sources: Result<OpsSourcesResponseDTO, APIError>? = nil,
        system: Result<OpsSystemDTO, APIError>? = nil,
        systemResponder: (() throws -> OpsSystemDTO)? = nil,
        statusResponder: (() async throws -> OpsStatus)? = nil,
        sourcesResponder: (() async throws -> OpsSourcesResponseDTO)? = nil,
        recorder: ((String) -> Void)? = nil,
        summaryDateRecorder: ((String?) -> Void)? = nil,
        issuesResponder: ((IssuesQueryDTO) async throws -> IssuesResponseDTO)? = nil,
        resolve: Result<ResolveResponseDTO, APIError>? = nil,
        auditResponder: ((AuditQueryDTO) throws -> AuditResponseDTO)? = nil,
        resolveResponder: ((UUID, String, String) throws -> ResolveResponseDTO)? = nil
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
                    resolve: resolve ?? .success(Self.sampleResolve()),
                    sources: sources ?? .success(OpsSourcesResponseDTO(sources: [])),
                    system: system ?? .success(Self.sampleSystem()),
                    summaryDateRecorder: summaryDateRecorder,
                    issuesResponder: issuesResponder,
                    auditResponder: auditResponder,
                    resolveResponder: resolveResponder,
                    systemResponder: systemResponder,
                    statusResponder: statusResponder,
                    sourcesResponder: sourcesResponder,
                    recorder: recorder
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

    func testResolveRequiresConfirmationAndReason() async {
        let model = makeModel()
        await model.loadIssues()
        let issue = Self.sampleIssues().issues[0]
        model.beginResolve(issue)
        XCTAssertEqual(model.pendingResolveIssue?.id, issue.id)
        model.resolveReason = "   "
        await model.submitResolve()
        XCTAssertEqual(model.resolveState, .validation(AccessibilityLabels.resolveReasonRequiredMessage))
        XCTAssertNotNil(model.pendingResolveIssue, "üres indoklással a lap nem záródik be")
        XCTAssertEqual(model.issuesState, .loaded(Self.sampleIssues()), "hiba előtt a lista nem változik")
    }

    func testResolveRefreshesListsOnlyAfterConfirmedResponse() async {
        let model = makeModel()
        await model.loadIssues()
        let issue = Self.sampleIssues().issues[0]
        model.beginResolve(issue)
        model.resolveReason = "  ellenőrizve az idővonalon  "
        await model.submitResolve()
        XCTAssertNil(model.pendingResolveIssue, "sikeres válasz után bezárul a lap")
        XCTAssertEqual(model.resolveState, .idle)
        XCTAssertEqual(model.lastResolveOutcome?.issueId, issue.id)
        XCTAssertEqual(model.issuesState, .loaded(Self.sampleIssues()))
    }

    func testResolveFailureKeepsSheetAndList() async {
        let model = makeModel(resolve: .failure(.server))
        await model.loadIssues()
        model.beginResolve(Self.sampleIssues().issues[0])
        model.resolveReason = "indoklás"
        await model.submitResolve()
        XCTAssertEqual(model.resolveState, .failed(.server))
        XCTAssertNotNil(model.pendingResolveIssue, "hiba esetén a megerősítő lap nyitva marad")
        XCTAssertEqual(model.issuesState, .loaded(Self.sampleIssues()), "hiba esetén a lista érintetlen marad")
    }

    func testResolveRetryKeepsIdempotencyKeyForSameReason() async {
        var keys: [String] = []
        var shouldFail = true
        let model = makeModel(resolveResponder: { _, _, key in
            keys.append(key)
            if shouldFail {
                shouldFail = false
                throw APIError.server
            }
            return Self.sampleResolve()
        })
        model.beginResolve(Self.sampleIssues().issues[0])
        model.resolveReason = "ellenőrizve"
        await model.submitResolve()
        XCTAssertEqual(model.resolveState, .failed(.server))
        await model.submitResolve()
        XCTAssertEqual(keys.count, 2)
        XCTAssertEqual(keys[0], keys[1], "ismételt próbánál ugyanaz az Idempotency-Key megy")
        XCTAssertNil(model.pendingResolveIssue)
        XCTAssertNotNil(model.lastResolveOutcome)
    }

    func testLoadMoreAuditUsesCursorAndMergesEntries() async {
        var queries: [AuditQueryDTO] = []
        let page1: AuditResponseDTO = Self.decode("""
        {"entries":[{"id":"00000000-0000-0000-0000-000000000009","actor":"detect",
          "action":"issues_detected","subject_kind":"day","subject_id":null,
          "detail":{"rows":2},"created_at":"2026-11-26T12:00:00Z"}],
         "count":1,"total":2,"has_more":true,"next_cursor":"v1:audit-next",
         "as_of":"2026-11-26T12:00:00Z"}
        """)
        let page2: AuditResponseDTO = Self.decode("""
        {"entries":[{"id":"00000000-0000-0000-0000-000000000008","actor":"ops",
          "action":"issue_resolved","subject_kind":"match",
          "subject_id":"00000000-0000-0000-0000-000000000002",
          "detail":{"reason":"ellenőrizve"},"created_at":"2026-11-26T11:00:00Z"}],
         "count":1,"total":2,"has_more":false,"next_cursor":null,
         "as_of":"2026-11-26T12:00:00Z"}
        """)
        let model = makeModel(auditResponder: { query in
            queries.append(query)
            return query.cursor == "v1:audit-next" ? page2 : page1
        })
        await model.loadAudit()
        await model.loadMoreAudit()
        XCTAssertEqual(queries.count, 2)
        XCTAssertEqual(queries[0].cursor, nil)
        XCTAssertEqual(queries[1].cursor, "v1:audit-next")
        guard case .loaded(let merged) = model.auditState else { return XCTFail() }
        XCTAssertEqual(merged.entries.map(\.actor), ["detect", "ops"])
        XCTAssertEqual(merged.total, 2)
        XCTAssertEqual(merged.hasMore, false)
        await model.loadMoreAudit()
        XCTAssertEqual(queries.count, 2, "nincs tovább lap")
    }

    func testAuditFilterChangeResetsCursorAndReloads() async {
        var queries: [AuditQueryDTO] = []
        let model = makeModel(auditResponder: { query in
            queries.append(query)
            return Self.sampleAudit()
        })
        await model.loadAudit()
        model.updateAuditQuery { query in
            query.actor = "ops"
            query.action = "issue_resolved"
            query.subjectKind = "match"
        }
        await waitUntil { queries.count >= 2 }
        XCTAssertEqual(queries.count, 2)
        XCTAssertEqual(queries[1].actor, "ops")
        XCTAssertEqual(queries[1].action, "issue_resolved")
        XCTAssertEqual(queries[1].subjectKind, "match")
        XCTAssertNil(queries[1].cursor)
        model.resetAuditQuery()
        await waitUntil { queries.count >= 3 }
        XCTAssertEqual(queries.count, 3)
        XCTAssertNil(queries[2].actor)
        XCTAssertNil(queries[2].action)
        XCTAssertNil(queries[2].subjectKind)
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

    func testSystemLoadsIntoState() async {
        let system = Self.sampleSystem()
        let model = makeModel(system: .success(system))
        await model.loadSystem()
        XCTAssertEqual(model.systemState, .loaded(system))
        guard case .loaded(let loaded) = model.systemState else { return XCTFail() }
        XCTAssertEqual(loaded.worker.lastTickAt != nil, true)
        XCTAssertEqual(loaded.withheldReasons.first?.ruleKey, "MATCH_RESULT_REQUIRED")
        XCTAssertEqual(loaded.withheldWithoutBlocker, 0)
    }

    func testSystemFailureShowsErrorWithoutDroppingStatus() async {
        let model = makeModel(system: .failure(.server))
        await model.load()
        await model.loadSystem()
        XCTAssertEqual(model.systemState, .error(.server))
        XCTAssertEqual(model.state, .loaded(Self.sampleStatus()),
                       "a rendszer-egészség hibája nem törli a statusz-verdiktet")
    }

    func testResolveRefreshesSystemDetails() async {
        var calls = 0
        let system = Self.sampleSystem()
        let model = makeModel(systemResponder: {
            calls += 1
            return system
        })
        await model.loadIssues()
        model.beginResolve(Self.sampleIssues().issues[0])
        model.resolveReason = "ellenőrizve"
        await model.submitResolve()
        XCTAssertEqual(calls, 1, "sikeres lezárás után a rendszer-egészség is frissül")
        XCTAssertEqual(model.systemState, .loaded(system))
    }

    // MARK: - U5: pollozás, életciklus, utolsó jó adat

    func testActiveRefreshOnlyLoadsVisibleResources() async {
        var calls: [String] = []
        let model = makeModel(recorder: { calls.append($0) })
        model.activeTab = .sources
        model.lifecyclePhase = .active
        await model.refreshActive()
        XCTAssertEqual(calls, ["status", "summary", "sources"],
                       "források fülön csak a statusz, az összefoglaló és a források kérnek újra")
    }

    func testQualityTabRefreshesSystemAggregate() async {
        var calls: [String] = []
        let model = makeModel(recorder: { calls.append($0) })
        model.activeTab = .quality
        await model.refreshActive()
        XCTAssertEqual(calls, ["status", "summary", "system"],
                       "az Adatminőség a withheld bontást a rendszer-aggregátumból olvassa")
    }

    func testBackgroundStopsPolling() async {
        var calls: [String] = []
        let model = makeModel(recorder: { calls.append($0) })
        model.lifecyclePhase = .background
        await model.refreshActive()
        await model.refreshLoop()
        XCTAssertTrue(calls.isEmpty, "háttérben semmilyen erőforrás nem polloz")
    }

    func testInFlightStatusLoadIsDeduplicated() async {
        let gate = AsyncGate()
        let model = makeModel(statusResponder: {
            await gate.begin()
            return Self.sampleStatus()
        })
        let first = Task { await model.load() }
        await gate.waitForCall()
        let firstCount = await gate.callCount
        XCTAssertEqual(firstCount, 1)
        await model.load()
        let secondCount = await gate.callCount
        XCTAssertEqual(secondCount, 1, "a futó státusz-kérés alatt induló második nem nyit új hívást")
        await gate.open()
        await first.value
        XCTAssertEqual(model.state, .loaded(Self.sampleStatus()))
    }

    func testQueryChangeDuringInFlightIssuesReloadsWithNewQuery() async {
        let gate = AsyncGate()
        let page: IssuesResponseDTO = Self.decode("""
        {"issues":[],"count":0,"total":0}
        """)
        var queries: [String?] = []
        let model = makeModel(issuesResponder: { query in
            queries.append(query.code)
            if queries.count == 1 { await gate.begin() }
            return page
        })
        let first = Task { await model.loadIssues() }
        await gate.waitForCall()
        model.query = IssuesQueryDTO(code: "identity_review", openOnly: true)
        for _ in 0..<50 where queries.count < 2 {
            await Task.yield()
        }
        XCTAssertEqual(queries.count, 1, "a futó kérés alatt nem indul párhuzamos hívás")
        await gate.open()
        await first.value
        XCTAssertEqual(queries, [nil, "identity_review"],
                       "a futó kör a végén az új szűrővel újrakér")
        XCTAssertEqual(model.query.code, "identity_review")
    }

    func testReloadFailureKeepsLastGoodStatusAndMarksStale() async {
        var calls = 0
        let status = Self.sampleStatus()
        let model = makeModel(statusResponder: {
            calls += 1
            if calls == 2 { throw APIError.server }
            return status
        })
        await model.load()
        XCTAssertNil(model.statusRefreshError)
        XCTAssertFalse(model.isStatusStale)
        await model.load()
        XCTAssertEqual(model.state, .loaded(status), "hiba esetén az utolsó jó állapot megmarad")
        XCTAssertEqual(model.statusRefreshError, .server)
        XCTAssertTrue(model.isStatusStale)
        await model.load()
        XCTAssertEqual(model.state, .loaded(status))
        XCTAssertNil(model.statusRefreshError)
        XCTAssertFalse(model.isStatusStale)
    }

    func testReloadFailureKeepsLastGoodIssuesAndMarksStale() async {
        var calls = 0
        let issues = Self.sampleIssues()
        let model = makeModel(issuesResponder: { _ in
            calls += 1
            if calls == 2 { throw APIError.server }
            return issues
        })
        await model.loadIssues()
        await model.loadIssues()
        XCTAssertEqual(model.issuesState, .loaded(issues), "a lista hiba esetén is megmarad")
        XCTAssertEqual(model.issuesRefreshError, .server)
        XCTAssertTrue(model.isIssuesStale)
    }

    func testTabSwitchLoadsMissingResourceOnlyOnce() async {
        var calls: [String] = []
        let model = makeModel(recorder: { calls.append($0) })
        model.activeTab = .sources
        await model.refreshActiveTab()
        XCTAssertEqual(calls, ["sources"], "a fül megnyitásakor csak a saját erőforrása kér")
        await model.refreshActiveTab()
        XCTAssertEqual(calls, ["sources"], "a már betöltött és friss adat nem kér újra")
    }

    func testTabSwitchReloadsStaleResourceAndClearsStaleFlag() async {
        var calls = 0
        let sources = Self.sampleSources()
        let model = makeModel(sourcesResponder: {
            calls += 1
            if calls == 2 { throw APIError.server }
            return sources
        })
        model.activeTab = .sources
        await model.refreshActiveTab()
        await model.loadSources()
        XCTAssertTrue(model.isSourcesStale)
        XCTAssertEqual(model.sourcesState, .loaded(sources), "az utolsó jó forrás-adat megmarad")
        await model.refreshActiveTab()
        XCTAssertEqual(calls, 3, "az elavult fül újra kér")
        XCTAssertFalse(model.isSourcesStale)
    }

    func testManualRefreshLoadsEverythingAndClearsRefreshingFlag() async {
        var calls: [String] = []
        let model = makeModel(recorder: { calls.append($0) })
        await model.refreshAll()
        XCTAssertEqual(calls, ["status", "issues", "sources", "system", "summary", "audit"])
        XCTAssertFalse(model.isRefreshing, "a kézi frissítés visszajelzése a végén eltűnik")
    }
}

/// Teszt-segéd: egy hívásnál megálló, majd kérésre továbbengedő aszinkron kapu.
private actor AsyncGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private(set) var callCount = 0

    func begin() async {
        callCount += 1
        await withCheckedContinuation { continuation = $0 }
    }

    func waitForCall() async {
        while callCount == 0 { await Task.yield() }
    }

    func open() {
        continuation?.resume()
        continuation = nil
    }
}
