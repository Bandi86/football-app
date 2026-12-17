import Foundation

public struct IssueCodeCountDTO: Decodable, Equatable, Sendable {
    public let code: String
    public let labelHu: String
    public let count: Int
    public let hard: Int

    enum CodingKeys: String, CodingKey {
        case code
        case labelHu = "label_hu"
        case count, hard
    }
}

public struct OpsActionDTO: Decodable, Equatable, Sendable, Identifiable {
    public let kind: String
    public let labelHu: String
    public let issueId: UUID
    public let subjectKind: String
    public let subjectId: UUID

    public var id: UUID { issueId }

    enum CodingKeys: String, CodingKey {
        case kind
        case labelHu = "label_hu"
        case issueId = "issue_id"
        case subjectKind = "subject_kind"
        case subjectId = "subject_id"
    }
}

public struct OpsSummaryDTO: Decodable, Equatable, Sendable {
    public let date: String
    public let openTotal: Int
    public let previousDayTotal: Int
    public let byCode: [IssueCodeCountDTO]
    public let topActions: [OpsActionDTO]
    public let headlineHu: String

    enum CodingKeys: String, CodingKey {
        case date
        case openTotal = "open_total"
        case previousDayTotal = "previous_day_total"
        case byCode = "by_code"
        case topActions = "top_actions"
        case headlineHu = "headline_hu"
    }
}

/// A globális audit-feed szűrője. A `limit` 1–200, az alap 50.
public struct AuditQueryDTO: Equatable, Sendable {
    public var limit: Int
    public var subjectKind: String?
    public var subjectId: UUID?
    public var actor: String?
    public var action: String?
    public var from: Date?
    public var to: Date?
    public var cursor: String?

    public init(
        limit: Int = 50,
        subjectKind: String? = nil,
        subjectId: UUID? = nil,
        actor: String? = nil,
        action: String? = nil,
        from: Date? = nil,
        to: Date? = nil,
        cursor: String? = nil
    ) {
        self.limit = limit
        self.subjectKind = subjectKind
        self.subjectId = subjectId
        self.actor = actor
        self.action = action
        self.from = from
        self.to = to
        self.cursor = cursor
    }
}

public struct AuditEntryRowDTO: Decodable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let actor: String
    public let action: String
    public let subjectKind: String
    public let subjectId: UUID?
    /// Allowlistelt, emberi megjelenítésre szánt részletek (pl. indoklás).
    public let detail: JSONValue
    public let createdAt: Date

    public init(
        id: UUID,
        actor: String,
        action: String,
        subjectKind: String,
        subjectId: UUID?,
        detail: JSONValue = .object([:]),
        createdAt: Date
    ) {
        self.id = id
        self.actor = actor
        self.action = action
        self.subjectKind = subjectKind
        self.subjectId = subjectId
        self.detail = detail
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, actor, action
        case subjectKind = "subject_kind"
        case subjectId = "subject_id"
        case detail
        case createdAt = "created_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        actor = try container.decode(String.self, forKey: .actor)
        action = try container.decode(String.self, forKey: .action)
        subjectKind = try container.decode(String.self, forKey: .subjectKind)
        subjectId = try container.decodeIfPresent(UUID.self, forKey: .subjectId)
        detail = try container.decodeIfPresent(JSONValue.self, forKey: .detail) ?? .object([:])
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }
}

public struct AuditResponseDTO: Decodable, Equatable, Sendable {
    public let entries: [AuditEntryRowDTO]
    public let count: Int
    /// A szűrésnek megfelelő összes esemény a lapméret és cursor előtt.
    public let total: Int?
    public let hasMore: Bool?
    public let nextCursor: String?
    public let asOf: Date?

    public init(
        entries: [AuditEntryRowDTO],
        count: Int,
        total: Int? = nil,
        hasMore: Bool? = nil,
        nextCursor: String? = nil,
        asOf: Date? = nil
    ) {
        self.entries = entries
        self.count = count
        self.total = total
        self.hasMore = hasMore
        self.nextCursor = nextCursor
        self.asOf = asOf
    }

    enum CodingKeys: String, CodingKey {
        case entries, count, total
        case hasMore = "has_more"
        case nextCursor = "next_cursor"
        case asOf = "as_of"
    }
}

public struct ResolveResponseDTO: Decodable, Equatable, Sendable {
    public let issueId: UUID
    public let resolved: Bool
    public let changed: Bool?
    public let reused: Bool?
    public let auditId: UUID?
    public let resolvedAt: Date?
    public let subjectKind: String?
    public let subjectId: UUID?

    public init(
        issueId: UUID,
        resolved: Bool,
        changed: Bool? = nil,
        reused: Bool? = nil,
        auditId: UUID? = nil,
        resolvedAt: Date? = nil,
        subjectKind: String? = nil,
        subjectId: UUID? = nil
    ) {
        self.issueId = issueId
        self.resolved = resolved
        self.changed = changed
        self.reused = reused
        self.auditId = auditId
        self.resolvedAt = resolvedAt
        self.subjectKind = subjectKind
        self.subjectId = subjectId
    }

    enum CodingKeys: String, CodingKey {
        case issueId = "issue_id"
        case resolved, changed, reused
        case auditId = "audit_id"
        case resolvedAt = "resolved_at"
        case subjectKind = "subject_kind"
        case subjectId = "subject_id"
    }
}
