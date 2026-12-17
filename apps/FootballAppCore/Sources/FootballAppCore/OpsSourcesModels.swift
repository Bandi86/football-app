import Foundation

/// GET /v1/ops/sources válasza: forrásonkénti gazdag egészség.
public struct OpsSourcesResponseDTO: Decodable, Equatable, Sendable {
    public let asOf: Date?
    public let sources: [OpsSourceHealthDTO]

    public init(asOf: Date? = nil, sources: [OpsSourceHealthDTO]) {
        self.asOf = asOf
        self.sources = sources
    }

    enum CodingKeys: String, CodingKey {
        case asOf = "as_of"
        case sources
    }
}

public struct OpsBreakerHealthDTO: Decodable, Equatable, Sendable {
    public let state: String
    public let failureCount: Int
    public let openedAt: Date?
    public let nextProbeAt: Date?

    public init(state: String, failureCount: Int, openedAt: Date? = nil, nextProbeAt: Date? = nil) {
        self.state = state
        self.failureCount = failureCount
        self.openedAt = openedAt
        self.nextProbeAt = nextProbeAt
    }

    enum CodingKeys: String, CodingKey {
        case state
        case failureCount = "failure_count"
        case openedAt = "opened_at"
        case nextProbeAt = "next_probe_at"
    }
}

public struct OpsLastSuccessDTO: Decodable, Equatable, Sendable {
    public let at: Date
    public let latencyMs: Int?
    public let byteSize: Int?

    enum CodingKeys: String, CodingKey {
        case at
        case latencyMs = "latency_ms"
        case byteSize = "byte_size"
    }
}

public struct OpsLastErrorDTO: Decodable, Equatable, Sendable {
    public let at: Date
    public let outcome: String
    public let httpStatus: Int?

    enum CodingKeys: String, CodingKey {
        case at, outcome
        case httpStatus = "http_status"
    }
}

public struct OpsLastAttemptDTO: Decodable, Equatable, Sendable {
    public let at: Date
    public let latencyMs: Int?
    public let byteSize: Int?

    enum CodingKeys: String, CodingKey {
        case at
        case latencyMs = "latency_ms"
        case byteSize = "byte_size"
    }
}

public struct OpsCoverageCountsDTO: Decodable, Equatable, Sendable {
    public let total: Int
    public let done: Int
    public let noData: Int
    public let failed: Int
    public let blocked: Int
    public let quarantined: Int
    public let stale: Int
    public let pending: Int
    public let fetching: Int
    public let skipped: Int

    enum CodingKeys: String, CodingKey {
        case total, done, failed, blocked, quarantined, stale, pending, fetching, skipped
        case noData = "no_data"
    }
}

public struct OpsSourceHealthDTO: Decodable, Equatable, Sendable, Identifiable {
    public let sourceSlug: String
    public let transport: String
    public let mode: String
    public let enabled: Bool
    /// null = nincs napi keret (a backend 0 helyett null-t küld).
    public let dailyBudget: Int?
    public let attemptsToday: Int
    public let remainingQuota: Int?
    public let minDelayMs: Int
    public let jitterMs: Int
    public let breaker: OpsBreakerHealthDTO
    public let lastSuccess: OpsLastSuccessDTO?
    public let lastError: OpsLastErrorDTO?
    public let lastAttempt: OpsLastAttemptDTO?
    public let quotaBlocked24h: Int
    public let breakerOpen24h: Int
    public let coverage: OpsCoverageCountsDTO
    public let latestQuarantinedAt: Date?
    public let pendingJobs: Int
    public let nextJobAt: Date?

    public var id: String { sourceSlug }

    enum CodingKeys: String, CodingKey {
        case sourceSlug = "source_slug"
        case transport, mode, enabled
        case dailyBudget = "daily_budget"
        case attemptsToday = "attempts_today"
        case remainingQuota = "remaining_quota"
        case minDelayMs = "min_delay_ms"
        case jitterMs = "jitter_ms"
        case breaker
        case lastSuccess = "last_success"
        case lastError = "last_error"
        case lastAttempt = "last_attempt"
        case quotaBlocked24h = "quota_blocked_24h"
        case breakerOpen24h = "breaker_open_24h"
        case coverage
        case latestQuarantinedAt = "latest_quarantined_at"
        case pendingJobs = "pending_jobs"
        case nextJobAt = "next_job_at"
    }
}
