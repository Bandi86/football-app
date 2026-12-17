import Foundation

/// A rendszer-egészség aggregátum (U4): daemon, worker, adatbázis, publikálási
/// kapu megoszlás és a withheld okok. A `null` ismeretlen értéket jelent, a
/// valódi nulla 0; a kettőt a típus is megkülönbözteti.

public struct OpsDaemonInfoDTO: Decodable, Equatable, Sendable {
    public let pid: Int
    public let startedAt: Date
    public let uptimeSeconds: Int

    public init(pid: Int, startedAt: Date, uptimeSeconds: Int) {
        self.pid = pid
        self.startedAt = startedAt
        self.uptimeSeconds = uptimeSeconds
    }

    enum CodingKeys: String, CodingKey {
        case pid
        case startedAt = "started_at"
        case uptimeSeconds = "uptime_seconds"
    }
}

public struct OpsNextRunDTO: Decodable, Equatable, Sendable, Identifiable {
    public let sourceSlug: String
    public let dueAt: Date

    public var id: String { "\(sourceSlug)|\(dueAt.timeIntervalSince1970)" }

    public init(sourceSlug: String, dueAt: Date) {
        self.sourceSlug = sourceSlug
        self.dueAt = dueAt
    }

    enum CodingKeys: String, CodingKey {
        case sourceSlug = "source_slug"
        case dueAt = "due_at"
    }
}

public struct OpsWorkerInfoDTO: Decodable, Equatable, Sendable {
    /// Az utolsó worker tick-kísérlet ideje; `nil`, ha még nem futott vagy a
    /// szerver nem küldi.
    public let lastTickAt: Date?
    public let pendingJobs: Int
    public let leasedJobs: Int
    public let failedJobs: Int
    /// A legkorábbi függő job ideje; `nil`, ha nincs függő job.
    public let nextRunAt: Date?
    public let nextRuns: [OpsNextRunDTO]

    public init(
        lastTickAt: Date? = nil,
        pendingJobs: Int,
        leasedJobs: Int,
        failedJobs: Int,
        nextRunAt: Date? = nil,
        nextRuns: [OpsNextRunDTO] = []
    ) {
        self.lastTickAt = lastTickAt
        self.pendingJobs = pendingJobs
        self.leasedJobs = leasedJobs
        self.failedJobs = failedJobs
        self.nextRunAt = nextRunAt
        self.nextRuns = nextRuns
    }

    enum CodingKeys: String, CodingKey {
        case lastTickAt = "last_tick_at"
        case pendingJobs = "pending_jobs"
        case leasedJobs = "leased_jobs"
        case failedJobs = "failed_jobs"
        case nextRunAt = "next_run_at"
        case nextRuns = "next_runs"
    }
}

public struct OpsDatabaseInfoDTO: Decodable, Equatable, Sendable {
    public let sizeBytes: Int
    public let matches: Int
    public let teams: Int
    public let issues: Int
    public let auditEvents: Int

    public init(sizeBytes: Int, matches: Int, teams: Int, issues: Int, auditEvents: Int) {
        self.sizeBytes = sizeBytes
        self.matches = matches
        self.teams = teams
        self.issues = issues
        self.auditEvents = auditEvents
    }

    enum CodingKeys: String, CodingKey {
        case sizeBytes = "size_bytes"
        case matches, teams, issues
        case auditEvents = "audit_events"
    }
}

public struct OpsGateDistributionDTO: Decodable, Equatable, Sendable {
    public let verifiedPublish: Int
    public let provisionalPublish: Int
    public let withheld: Int
    public let quarantined: Int

    public init(
        verifiedPublish: Int,
        provisionalPublish: Int,
        withheld: Int,
        quarantined: Int
    ) {
        self.verifiedPublish = verifiedPublish
        self.provisionalPublish = provisionalPublish
        self.withheld = withheld
        self.quarantined = quarantined
    }

    enum CodingKeys: String, CodingKey {
        case verifiedPublish = "verified_publish"
        case provisionalPublish = "provisional_publish"
        case withheld, quarantined
    }
}

public struct OpsWithheldReasonDTO: Decodable, Equatable, Sendable, Identifiable {
    public let ruleKey: String
    public let count: Int

    public var id: String { ruleKey }

    public init(ruleKey: String, count: Int) {
        self.ruleKey = ruleKey
        self.count = count
    }

    enum CodingKeys: String, CodingKey {
        case ruleKey = "rule_key"
        case count
    }
}

public struct OpsSystemDTO: Decodable, Equatable, Sendable {
    public let asOf: Date
    public let daemon: OpsDaemonInfoDTO
    public let worker: OpsWorkerInfoDTO
    public let database: OpsDatabaseInfoDTO
    public let publishGates: OpsGateDistributionDTO
    public let withheldReasons: [OpsWithheldReasonDTO]
    /// Withheld gate-ek blocker-azonosító nélkül; hiányzó mezőnél 0 (a
    /// régebbi válasz nem különböztette meg, de ez az új végpont mindig küldi).
    public let withheldWithoutBlocker: Int

    public init(
        asOf: Date,
        daemon: OpsDaemonInfoDTO,
        worker: OpsWorkerInfoDTO,
        database: OpsDatabaseInfoDTO,
        publishGates: OpsGateDistributionDTO,
        withheldReasons: [OpsWithheldReasonDTO] = [],
        withheldWithoutBlocker: Int = 0
    ) {
        self.asOf = asOf
        self.daemon = daemon
        self.worker = worker
        self.database = database
        self.publishGates = publishGates
        self.withheldReasons = withheldReasons
        self.withheldWithoutBlocker = withheldWithoutBlocker
    }

    enum CodingKeys: String, CodingKey {
        case asOf = "as_of"
        case daemon, worker, database
        case publishGates = "publish_gates"
        case withheldReasons = "withheld_reasons"
        case withheldWithoutBlocker = "withheld_without_blocker"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        asOf = try container.decode(Date.self, forKey: .asOf)
        daemon = try container.decode(OpsDaemonInfoDTO.self, forKey: .daemon)
        worker = try container.decode(OpsWorkerInfoDTO.self, forKey: .worker)
        database = try container.decode(OpsDatabaseInfoDTO.self, forKey: .database)
        publishGates = try container.decode(OpsGateDistributionDTO.self, forKey: .publishGates)
        withheldReasons = try container.decodeIfPresent([OpsWithheldReasonDTO].self, forKey: .withheldReasons) ?? []
        withheldWithoutBlocker = try container.decodeIfPresent(Int.self, forKey: .withheldWithoutBlocker) ?? 0
    }
}
