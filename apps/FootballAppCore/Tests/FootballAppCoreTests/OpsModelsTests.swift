import Foundation
import Testing
@testable import FootballAppCore

struct OpsModelsTests {
    @Test func decodesOpsStatus() throws {
        let json = """
        {"pending_jobs":2,"leased_jobs":0,"quarantined":1,"pending_reviews":3,
         "sources":[
           {"source_slug":"footballdata","mode":"live","enabled":true,
            "attempts_today":10,"daily_budget":25,"breaker_state":"closed"},
           {"source_slug":"soccerway","mode":"canary","enabled":true,
            "attempts_today":14,"daily_budget":14,"breaker_state":"open"}
         ]}
        """.data(using: .utf8)!
        let status = try APIDecoding.makeDecoder().decode(OpsStatus.self, from: json)
        #expect(status.pendingJobs == 2)
        #expect(status.pendingReviews == 3)
        #expect(status.sources.count == 2)
        #expect(status.sources[1].sourceSlug == "soccerway")
        #expect(status.sources[1].breakerState == "open")
        #expect(status.sources[1].attemptsToday == 14)
    }

    @Test func legacyStatusWithoutExtendedFieldsStillDecodes() throws {
        let json = """
        {"pending_jobs":0,"leased_jobs":0,"quarantined":0,"pending_reviews":0,
         "sources":[],
         "integrity":{"verdict":"OK","duplicate_kickoff_groups":0,
          "duplicate_fixture_groups":0,"orphan_provenance":0,
          "active_refs_to_merged":0,"pending_reviews":0,
          "withheld_gates":0,"failed_jobs":0,"open_breakers":0}}
        """.data(using: .utf8)!
        let status = try APIDecoding.makeDecoder().decode(OpsStatus.self, from: json)
        // Régi szerver: nincs stale/failed_checks/computed_at, de nem dob.
        #expect(status.integrity?.isStale == false)
        #expect(status.integrity?.failedCheckDetails.isEmpty == true)
        #expect(status.asOf == nil)
    }

    @Test func staleCacheProducesSTALEVerdictWithExplanation() throws {
        let json = """
        {"as_of":"2026-11-20T12:00:00Z","pending_jobs":0,"leased_jobs":0,
         "quarantined":0,"pending_reviews":0,"sources":[],
         "integrity":{"verdict":"FAIL","computed_at":"2026-11-20T08:40:38Z",
          "stale":true,"failed_checks":["unresolved_duplicate_fixture_groups"],
          "duplicate_kickoff_groups":0,"duplicate_fixture_groups":0,
          "unresolved_duplicate_fixture_groups":1,"orphan_provenance":0,
          "active_refs_to_merged":0,"active_match_refs_without_match":0,
          "pending_reviews":0,"withheld_gates":0,"failed_jobs":0,"open_breakers":0}}
        """.data(using: .utf8)!
        let status = try APIDecoding.makeDecoder().decode(OpsStatus.self, from: json)
        #expect(status.verdict == .stale)
        #expect(status.verdictExplanationHu.contains("elavult"))
        #expect(status.integrity?.computedAt != nil)
        #expect(status.integrity?.failedCheckDetails.first?.count == 1)
        #expect(OpsIntegrity.checkLabel("unresolved_duplicate_fixture_groups").contains("duplikátum"))
    }

    @Test func hardFailureProducesFAILAndDegradedWhenOnlyAttentionNeeded() throws {
        let fail = try APIDecoding.makeDecoder().decode(OpsStatus.self, from: """
        {"pending_jobs":0,"leased_jobs":0,"quarantined":0,"pending_reviews":0,
         "sources":[],
         "integrity":{"verdict":"FAIL","computed_at":"2026-11-20T12:00:00Z",
          "stale":false,"failed_checks":["orphan_provenance"],
          "duplicate_kickoff_groups":0,"duplicate_fixture_groups":0,
          "unresolved_duplicate_fixture_groups":0,"orphan_provenance":3,
          "active_refs_to_merged":0,"active_match_refs_without_match":0,
          "pending_reviews":0,"withheld_gates":0,"failed_jobs":0,"open_breakers":0}}
        """.data(using: .utf8)!)
        #expect(fail.verdict == .fail)
        #expect(fail.verdictExplanationHu.contains("Árva bizonyíték: 3"))

        let degraded = try APIDecoding.makeDecoder().decode(OpsStatus.self, from: """
        {"pending_jobs":0,"leased_jobs":0,"quarantined":0,"pending_reviews":2,
         "sources":[],
         "integrity":{"verdict":"OK","computed_at":"2026-11-20T12:00:00Z",
          "stale":false,"failed_checks":[],
          "duplicate_kickoff_groups":0,"duplicate_fixture_groups":0,
          "unresolved_duplicate_fixture_groups":0,"orphan_provenance":0,
          "active_refs_to_merged":0,"active_match_refs_without_match":0,
          "pending_reviews":2,"withheld_gates":0,"failed_jobs":0,"open_breakers":0}}
        """.data(using: .utf8)!)
        #expect(degraded.verdict == .degraded)
        #expect(degraded.verdictExplanationHu.contains("2 függő review"))
    }

    @Test func decodesIntegritySnapshot() throws {
        let json = """
        {"pending_jobs":0,"leased_jobs":0,"quarantined":0,"pending_reviews":0,
         "sources":[],
         "integrity":{"verdict":"OK","duplicate_kickoff_groups":0,
          "duplicate_fixture_groups":0,"unresolved_duplicate_fixture_groups":0,
          "orphan_provenance":0,"active_refs_to_merged":0,
          "active_match_refs_without_match":0,
          "pending_reviews":0,"withheld_gates":0,"failed_jobs":2,"open_breakers":0}}
        """.data(using: .utf8)!
        let status = try APIDecoding.makeDecoder().decode(OpsStatus.self, from: json)
        #expect(status.integrity?.verdict == "OK")
        #expect(status.integrity?.failedJobs == 2)
        #expect(status.integrity?.duplicateFixtureGroups == 0)
        #expect(status.integrity?.unresolvedDuplicateFixtureGroups == 0)
        #expect(status.integrity?.activeMatchRefsWithoutMatch == 0)
    }

    @Test func decodesIssuesPageWithFacetsCursorAndSubjectLabel() throws {
        let json = """
        {"issues":[{"id":"aaaaaaaa-0000-0000-0000-000000000001","subject_kind":"match",
          "subject_id":"11111111-1111-1111-1111-111111111111",
          "subject_label":"Újpest – Győr · NB I · 2026-11-14 19:00 · scheduled",
          "code":"missing_odds","severity":"warning","detail":{"source":"research"},
          "first_seen_at":"2026-11-20T08:00:00Z","last_seen_at":"2026-11-20T09:30:00Z",
          "resolved_at":null,"source":"daily-check"}],
         "count":1,"total":3,"next_cursor":"v1:recent:abc","has_more":true,
         "as_of":"2026-11-20T12:00:00Z",
         "facets":{"by_code":[{"key":"missing_odds","count":2}],
                   "by_severity":[{"key":"warning","count":2}],
                   "by_source":[{"key":"daily-check","count":2}]}}
        """.data(using: .utf8)!
        let page = try APIDecoding.makeDecoder().decode(IssuesResponseDTO.self, from: json)
        #expect(page.total == 3)
        #expect(page.nextCursor == "v1:recent:abc")
        #expect(page.hasMore == true)
        #expect(page.asOf != nil)
        #expect(page.facets?.byCode.first?.key == "missing_odds")
        #expect(page.facets?.byCode.first?.count == 2)
        #expect(page.issues[0].subjectLabel?.contains("Győr") == true)
        #expect(page.issues[0].detail?.displayText.contains("research") == true)
    }

    @Test func decodesOpsSourcesHealthAndNullBudget() throws {
        let json = """
        {"as_of":"2026-11-20T12:00:00Z","sources":[
          {"source_slug":"research","transport":"rust_http","mode":"live","enabled":true,
           "daily_budget":null,"attempts_today":4,"remaining_quota":null,
           "min_delay_ms":1000,"jitter_ms":50,
           "breaker":{"state":"open","failure_count":3,
                      "opened_at":"2026-11-20T11:20:00Z",
                      "next_probe_at":"2026-11-20T12:20:00Z"},
           "last_success":{"at":"2026-11-20T11:00:00Z","latency_ms":120,"byte_size":5000},
           "last_error":{"at":"2026-11-20T10:00:00Z","outcome":"http_error","http_status":503},
           "last_attempt":{"at":"2026-11-20T11:00:00Z","latency_ms":120,"byte_size":5000},
           "quota_blocked_24h":2,"breaker_open_24h":1,
           "coverage":{"total":4,"done":2,"no_data":0,"failed":1,"blocked":0,
                       "quarantined":1,"stale":0,"pending":0,"fetching":0,"skipped":0},
           "latest_quarantined_at":"2026-11-20T09:00:00Z",
           "pending_jobs":2,"next_job_at":"2026-11-20T12:30:00Z"}
        ]}
        """.data(using: .utf8)!
        let response = try APIDecoding.makeDecoder().decode(OpsSourcesResponseDTO.self, from: json)
        #expect(response.sources.count == 1)
        let source = try #require(response.sources.first)
        #expect(source.dailyBudget == nil, "a null budget nem 0")
        #expect(source.remainingQuota == nil)
        #expect(source.breaker.state == "open")
        #expect(source.breaker.nextProbeAt != nil)
        #expect(source.lastSuccess?.latencyMs == 120)
        #expect(source.lastError?.outcome == "http_error")
        #expect(source.lastError?.httpStatus == 503)
        #expect(source.coverage.quarantined == 1)
        #expect(source.latestQuarantinedAt != nil)
        #expect(source.nextJobAt != nil)
    }

    @Test func decodesAuditPageWithDetailTotalAndCursor() throws {
        let json = """
        {"entries":[
          {"id":"bbbbbbbb-0000-0000-0000-000000000001","actor":"ops",
           "action":"issue_resolved","subject_kind":"match","subject_id":null,
           "detail":{"reason":"ellenőrizve","rows":2},"created_at":"2026-11-20T12:00:00Z"}],
         "count":1,"total":3,"has_more":true,"next_cursor":"v1:next",
         "as_of":"2026-11-20T12:30:00Z"}
        """.data(using: .utf8)!
        let page = try APIDecoding.makeDecoder().decode(AuditResponseDTO.self, from: json)
        #expect(page.count == 1)
        #expect(page.total == 3)
        #expect(page.hasMore == true)
        #expect(page.nextCursor == "v1:next")
        #expect(page.asOf != nil)
        let detail = try #require(page.entries.first?.detail)
        let items = OpsFormatting.detailItems(detail)
        #expect(items.first?.label == "Indoklás")
        #expect(items.first?.value == "ellenőrizve")
        #expect(items.contains { $0.label == "Sorok" && $0.value == "2" })
    }

    @Test func decodesResolveResponseWithIdempotencyOutcome() throws {
        let json = """
        {"issue_id":"aaaaaaaa-0000-0000-0000-000000000001","resolved":true,
         "changed":true,"reused":false,"audit_id":"cccccccc-0000-0000-0000-000000000001",
         "resolved_at":"2026-11-20T12:00:00Z","subject_kind":"match",
         "subject_id":"11111111-1111-1111-1111-111111111111"}
        """.data(using: .utf8)!
        let response = try APIDecoding.makeDecoder().decode(ResolveResponseDTO.self, from: json)
        #expect(response.resolved)
        #expect(response.changed == true)
        #expect(response.reused == false)
        #expect(response.auditId != nil)
        #expect(response.resolvedAt != nil)
        #expect(response.subjectKind == "match")
        #expect(response.subjectId != nil)
    }

    @Test func formatsAuditActionsAndSubjectKindsInHungarian() {
        #expect(OpsFormatting.auditActionLabel("issue_resolved") == "Hiányjel lezárva")
        #expect(OpsFormatting.auditActionLabel("manual_match_edit") == "Kézi meccsszerkesztés")
        #expect(OpsFormatting.auditActionLabel("ismeretlen_akcio") == "ismeretlen_akcio")
        #expect(OpsFormatting.subjectKindLabel("match") == "Meccs")
        #expect(OpsFormatting.subjectKindLabel("day") == "Nap")
        #expect(OpsFormatting.detailItems(nil).isEmpty)
    }

    @Test func formatsSourceHealthInHungarian() {
        #expect(OpsFormatting.bytes(500) == "500 B")
        #expect(OpsFormatting.bytes(5000) == "4,9 KB")
        #expect(OpsFormatting.bytes(nil) == "—")
        #expect(OpsFormatting.latency(120) == "120 ms")
        #expect(OpsFormatting.latency(nil) == "—")
        #expect(OpsFormatting.breakerLabel("closed") == "zárva (OK)")
        #expect(OpsFormatting.breakerLabel("open") == "nyitva")
        #expect(OpsFormatting.breakerLabel("half_open") == "félig nyitva")
        let coverage = try! APIDecoding.makeDecoder().decode(OpsCoverageCountsDTO.self, from: """
        {"total":4,"done":2,"no_data":0,"failed":1,"blocked":0,"quarantined":1,
         "stale":0,"pending":0,"fetching":0,"skipped":0}
        """.data(using: .utf8)!)
        let summary = OpsFormatting.coverageSummary(coverage)
        #expect(summary.contains("kész 2"))
        #expect(summary.contains("hiba 1"))
        #expect(summary.contains("karantén 1"))
        #expect(!summary.contains("nincs adat"))
        let empty = try! APIDecoding.makeDecoder().decode(OpsCoverageCountsDTO.self, from: """
        {"total":0,"done":0,"no_data":0,"failed":0,"blocked":0,"quarantined":0,
         "stale":0,"pending":0,"fetching":0,"skipped":0}
        """.data(using: .utf8)!)
        #expect(OpsFormatting.coverageSummary(empty) == "még nincs lefedettségi adat")
    }

    @Test func decodesSystemHealthDistinguishingNullFromZero() throws {
        let json = """
        {"as_of":"2026-11-20T12:00:00Z",
         "daemon":{"pid":4242,"started_at":"2026-11-20T09:00:00Z","uptime_seconds":10800},
         "worker":{"last_tick_at":null,"pending_jobs":0,"leased_jobs":0,"failed_jobs":0,
                   "next_run_at":null,"next_runs":[]},
         "database":{"size_bytes":26843545600,"matches":1235657,"teams":25554,
                     "issues":4918,"audit_events":158692},
         "publish_gates":{"verified_publish":10,"provisional_publish":0,
                          "withheld":3,"quarantined":0},
         "withheld_reasons":[{"rule_key":"MATCH_RESULT_REQUIRED","count":2}],
         "withheld_without_blocker":1}
        """.data(using: .utf8)!
        let system = try APIDecoding.makeDecoder().decode(OpsSystemDTO.self, from: json)
        #expect(system.daemon.pid == 4242)
        #expect(system.daemon.uptimeSeconds == 10800)
        #expect(system.worker.lastTickAt == nil, "nincs tick: ismeretlen, nem nulla időpont")
        #expect(system.worker.nextRunAt == nil, "nincs függő job: ismeretlen, nem nulla időpont")
        #expect(system.worker.pendingJobs == 0)
        #expect(system.worker.failedJobs == 0)
        #expect(system.worker.nextRuns.isEmpty)
        #expect(system.database.sizeBytes == 26843545600)
        #expect(system.database.matches == 1235657)
        #expect(system.publishGates.withheld == 3)
        #expect(system.publishGates.provisionalPublish == 0)
        #expect(system.withheldReasons.first?.ruleKey == "MATCH_RESULT_REQUIRED")
        #expect(system.withheldReasons.first?.count == 2)
        #expect(system.withheldWithoutBlocker == 1)
    }

    @Test func decodesSystemHealthWithScheduledRunAndMissingOptionalAggregates() throws {
        let json = """
        {"as_of":"2026-11-20T12:00:00Z",
         "daemon":{"pid":7,"started_at":"2026-11-20T09:00:00Z","uptime_seconds":59},
         "worker":{"last_tick_at":"2026-11-20T11:59:30Z","pending_jobs":1,
                   "leased_jobs":2,"failed_jobs":3,
                   "next_run_at":"2026-11-20T12:30:00Z",
                   "next_runs":[{"source_slug":"research","due_at":"2026-11-20T12:30:00Z"}]},
         "database":{"size_bytes":500,"matches":1,"teams":2,"issues":3,"audit_events":4},
         "publish_gates":{"verified_publish":0,"provisional_publish":0,
                          "withheld":0,"quarantined":0}}
        """.data(using: .utf8)!
        let system = try APIDecoding.makeDecoder().decode(OpsSystemDTO.self, from: json)
        #expect(system.worker.lastTickAt != nil)
        #expect(system.worker.nextRunAt != nil)
        #expect(system.worker.nextRuns.count == 1)
        #expect(system.worker.nextRuns.first?.sourceSlug == "research")
        #expect(system.withheldReasons.isEmpty)
        #expect(system.withheldWithoutBlocker == 0)
    }

    @Test func formatsSystemHealthInHungarian() {
        #expect(OpsFormatting.bytes(26843545600) == "25,0 GB")
        #expect(OpsFormatting.bytes(1_073_741_824) == "1,0 GB")
        #expect(OpsFormatting.count(2516) == "2 516")
        #expect(OpsFormatting.count(1235657) == "1 235 657")
        #expect(OpsFormatting.count(0) == "0")
        #expect(OpsFormatting.count(-1234) == "-1 234")
        #expect(OpsFormatting.uptime(10800) == "3 óra")
        #expect(OpsFormatting.uptime(11220) == "3 óra 7 perc")
        #expect(OpsFormatting.uptime(90) == "1 perc")
        #expect(OpsFormatting.uptime(45) == "45 másodperc")
        #expect(OpsFormatting.uptime(90000) == "1 nap 1 óra")
        #expect(OpsFormatting.uptime(nil) == "—")
        #expect(OpsFormatting.gateStateLabel("verified_publish") == "Ellenőrzött publikálható")
        #expect(OpsFormatting.gateStateLabel("provisional_publish") == "Ideiglenesen publikálható")
        #expect(OpsFormatting.gateStateLabel("withheld") == "Visszatartva")
        #expect(OpsFormatting.gateStateLabel("quarantined") == "Karanténban")
        #expect(OpsFormatting.withheldReasonLabel("MATCH_RESULT_REQUIRED")
            == "Lezárt meccshez hiányzik az érvényes eredmény")
        #expect(OpsFormatting.withheldReasonLabel("RESULT_STATUS_INVARIANT").contains("ellentmond"))
        #expect(OpsFormatting.withheldReasonLabel("UNKNOWN_RULE") == "UNKNOWN_RULE")
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(OpsFormatting.relativeAge(now.addingTimeInterval(-30), now: now) == "30 másodperce")
        #expect(OpsFormatting.relativeAge(now.addingTimeInterval(-180), now: now) == "3 perce")
        #expect(OpsFormatting.relativeAge(now.addingTimeInterval(-7200), now: now) == "2 órája")
        #expect(OpsFormatting.relativeAge(now.addingTimeInterval(-172800), now: now) == "2 napja")
        #expect(OpsFormatting.relativeAge(nil, now: now) == "ismeretlen")
        #expect(AccessibilityLabels.withheldReasonLabel(reason: "Ok", count: "2 516") == "Ok: 2 516")
        #expect(AccessibilityLabels.systemDaemonLabel(pid: 4242, startedAt: "indult", uptime: "3 óra")
            == "Daemon fut, PID 4242, indult indult, uptime 3 óra")
    }
}
