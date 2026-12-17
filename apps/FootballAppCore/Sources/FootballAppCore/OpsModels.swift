import Foundation

public struct OpsSource: Decodable, Equatable, Sendable, Identifiable {
    public let sourceSlug: String
    public let mode: String
    public let enabled: Bool
    public let attemptsToday: Int
    public let dailyBudget: Int
    public let breakerState: String

    public var id: String { sourceSlug }

    enum CodingKeys: String, CodingKey {
        case sourceSlug = "source_slug"
        case mode
        case enabled
        case attemptsToday = "attempts_today"
        case dailyBudget = "daily_budget"
        case breakerState = "breaker_state"
    }
}

/// Az Üzemeltetés oldal őszinte verdiktje. A szín és az ikon mellett mindig
/// van magyar szöveg is; a STALE azt jelenti, hogy az integritás-pillanatkép
/// elavult, ezért a verdikt nem megbízható.
public enum OpsVerdict: String, Equatable, Sendable {
    case ok
    case fail
    case degraded
    case stale

    public var title: String {
        switch self {
        case .ok: return "OK"
        case .fail: return "FAIL"
        case .degraded: return "DEGRADED"
        case .stale: return "STALE"
        }
    }

    public var labelHu: String {
        switch self {
        case .ok: return "Rendben"
        case .fail: return "Hiba"
        case .degraded: return "Figyelmet kér"
        case .stale: return "Elavult adat"
        }
    }
}

public struct OpsIntegrity: Decodable, Equatable, Sendable {
    public let verdict: String
    public let duplicateKickoffGroups: Int
    public let duplicateFixtureGroups: Int
    public let orphanProvenance: Int
    public let activeRefsToMerged: Int
    public let pendingReviews: Int
    public let withheldGates: Int
    public let failedJobs: Int
    public let openBreakers: Int

    // A bővített status-válasz mezői; a régi szerver hiányában is dekódolható.
    public let computedAt: Date?
    public let stale: Bool?
    public let failedChecks: [String]?
    public let unresolvedDuplicateFixtureGroups: Int?
    public let activeMatchRefsWithoutMatch: Int?
    public let staleScheduledWithoutResult: Int?
    public let missingFinishedResult: Int?
    public let samePairSameInstantGroups: Int?
    public let samePairSameDayGroups: Int?

    enum CodingKeys: String, CodingKey {
        case verdict
        case duplicateKickoffGroups = "duplicate_kickoff_groups"
        case duplicateFixtureGroups = "duplicate_fixture_groups"
        case unresolvedDuplicateFixtureGroups = "unresolved_duplicate_fixture_groups"
        case orphanProvenance = "orphan_provenance"
        case activeRefsToMerged = "active_refs_to_merged"
        case activeMatchRefsWithoutMatch = "active_match_refs_without_match"
        case pendingReviews = "pending_reviews"
        case withheldGates = "withheld_gates"
        case failedJobs = "failed_jobs"
        case openBreakers = "open_breakers"
        case computedAt = "computed_at"
        case stale
        case failedChecks = "failed_checks"
        case staleScheduledWithoutResult = "stale_scheduled_without_result"
        case missingFinishedResult = "missing_finished_result"
        case samePairSameInstantGroups = "same_pair_same_instant_groups"
        case samePairSameDayGroups = "same_pair_same_day_groups"
    }

    public var isStale: Bool { stale ?? false }

    /// Az integritás-ellenőrzés bukott kemény mutatói kulccsal és darabszámmal.
    public var failedCheckDetails: [(key: String, count: Int)] {
        let keys = failedChecks ?? []
        let known: [(String, Int)] = [
            ("duplicate_kickoff_groups", duplicateKickoffGroups),
            ("duplicate_fixture_groups", duplicateFixtureGroups),
            ("unresolved_duplicate_fixture_groups", unresolvedDuplicateFixtureGroups ?? 0),
            ("orphan_provenance", orphanProvenance),
            ("active_refs_to_merged", activeRefsToMerged),
            ("active_match_refs_without_match", activeMatchRefsWithoutMatch ?? 0),
        ]
        if keys.isEmpty {
            return known.filter { $0.1 > 0 }
        }
        return keys.map { key in
            (key, known.first { $0.0 == key }?.1 ?? 0)
        }
    }

    public static func checkLabel(_ key: String) -> String {
        switch key {
        case "duplicate_kickoff_groups": return "Pontos kickoff duplikátum"
        case "duplicate_fixture_groups": return "Fixture duplikátum"
        case "unresolved_duplicate_fixture_groups": return "Feloldatlan cross-source duplikátum"
        case "orphan_provenance": return "Árva bizonyíték"
        case "active_refs_to_merged": return "Összevont entitásra mutató aktív ref"
        case "active_match_refs_without_match": return "Meccs nélküli aktív match-ref"
        default: return key
        }
    }

    /// Az integritás-pillanatkép magyar verdiktje; az elavult cache STALE.
    public var effectiveVerdict: OpsVerdict {
        if isStale { return .stale }
        if verdict == "FAIL" || !failedCheckDetails.isEmpty { return .fail }
        if openBreakers > 0 || failedJobs > 0 || pendingReviews > 0 {
            return .degraded
        }
        return .ok
    }

    public var explanationHu: String {
        switch effectiveVerdict {
        case .stale:
            if verdict == "FAIL" && !failedCheckDetails.isEmpty {
                return "Az integritás-pillanatkép elavult; az utolsó számítás szerint hibás: \(failedCheckSummary)."
            }
            return "Az integritás-pillanatkép elavult, ezért a verdikt nem megbízható. Frissítés folyamatban."
        case .fail:
            return "Kemény integritáshiba blokkolja a publikálást: \(failedCheckSummary)."
        case .degraded:
            var parts: [String] = []
            if pendingReviews > 0 { parts.append("\(pendingReviews) függő review") }
            if openBreakers > 0 { parts.append("\(openBreakers) nyitott breaker") }
            if failedJobs > 0 { parts.append("\(failedJobs) hibás job") }
            if parts.isEmpty { return "Az integritás-riport hiányzik; a verdikt nem ellenőrizhető." }
            return "Nincs kemény integritáshiba, de figyelmet kér: \(parts.joined(separator: ", "))."
        case .ok:
            return "Minden kemény integritás-ellenőrzés rendben."
        }
    }

    private var failedCheckSummary: String {
        failedCheckDetails
            .map { "\(Self.checkLabel($0.key)): \($0.count)" }
            .joined(separator: ", ")
    }
}

public struct OpsStatus: Decodable, Equatable, Sendable {
    public let asOf: Date?
    public let pendingJobs: Int
    public let leasedJobs: Int
    public let quarantined: Int
    public let pendingReviews: Int
    public let sources: [OpsSource]
    public let integrity: OpsIntegrity?

    enum CodingKeys: String, CodingKey {
        case asOf = "as_of"
        case pendingJobs = "pending_jobs"
        case leasedJobs = "leased_jobs"
        case quarantined
        case pendingReviews = "pending_reviews"
        case sources
        case integrity
    }

    public var verdict: OpsVerdict { integrity?.effectiveVerdict ?? .degraded }

    public var verdictExplanationHu: String {
        integrity?.explanationHu
            ?? "Az integritás-riport hiányzik; a verdikt nem ellenőrizhető."
    }
}
