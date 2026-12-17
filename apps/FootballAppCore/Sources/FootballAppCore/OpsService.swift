import Foundation

public protocol OpsService: Sendable {
    func status() async throws -> OpsStatus
    func sources() async throws -> OpsSourcesResponseDTO
    func system() async throws -> OpsSystemDTO
    func issues(query: IssuesQueryDTO) async throws -> IssuesResponseDTO
    func history(matchID: UUID, limit: Int) async throws -> HistoryResponseDTO
    func notes(matchID: UUID) async throws -> NotesResponseDTO
    func addNote(matchID: UUID, author: String, body: String, kind: String) async throws -> MatchNoteDTO
    func editNote(id: UUID, body: String, kind: String) async throws -> MatchNoteDTO
    func summary(date: String?) async throws -> OpsSummaryDTO
    func audit(query: AuditQueryDTO) async throws -> AuditResponseDTO
    func resolveIssue(id: UUID, reason: String, idempotencyKey: String) async throws -> ResolveResponseDTO
}

public struct HTTPOpsService: OpsService {
    private let baseURL: URL
    private let opsToken: String
    private let session: URLSession

    public init(baseURL: URL, opsToken: String, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.opsToken = opsToken
        self.session = session
    }

    public func status() async throws -> OpsStatus {
        try await send("GET", "v1/ops/status", query: [], body: nil, as: OpsStatus.self)
    }

    public func sources() async throws -> OpsSourcesResponseDTO {
        try await send("GET", "v1/ops/sources", query: [], body: nil, as: OpsSourcesResponseDTO.self)
    }

    public func system() async throws -> OpsSystemDTO {
        try await send("GET", "v1/ops/system", query: [], body: nil, as: OpsSystemDTO.self)
    }

    public func issues(query: IssuesQueryDTO) async throws -> IssuesResponseDTO {
        var items = [URLQueryItem(name: "scope", value: query.scope)]
        if let date = query.date, !date.isEmpty {
            items.append(URLQueryItem(name: "date", value: date))
        }
        if let code = query.code, !code.isEmpty {
            items.append(URLQueryItem(name: "code", value: code))
        }
        if let severity = query.severity, !severity.isEmpty {
            items.append(URLQueryItem(name: "severity", value: severity))
        }
        if query.openOnly {
            items.append(URLQueryItem(name: "open_only", value: "true"))
        }
        if let limit = query.limit {
            items.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if let offset = query.offset {
            items.append(URLQueryItem(name: "offset", value: String(offset)))
        }
        if let q = query.q, !q.isEmpty {
            items.append(URLQueryItem(name: "q", value: q))
        }
        if let sort = query.sort, !sort.isEmpty {
            items.append(URLQueryItem(name: "sort", value: sort))
        }
        if let subjectKind = query.subjectKind, !subjectKind.isEmpty {
            items.append(URLQueryItem(name: "subject_kind", value: subjectKind))
        }
        if let competitionId = query.competitionId {
            items.append(URLQueryItem(name: "competition_id", value: competitionId.uuidString))
        }
        if let cursor = query.cursor, !cursor.isEmpty {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return try await send("GET", "v1/issues", query: items, body: nil, as: IssuesResponseDTO.self)
    }

    public func history(matchID: UUID, limit: Int) async throws -> HistoryResponseDTO {
        try await send(
            "GET",
            "v1/match/\(matchID.uuidString)/history",
            query: [URLQueryItem(name: "limit", value: String(max(1, min(limit, 200))))],
            body: nil,
            as: HistoryResponseDTO.self
        )
    }

    public func notes(matchID: UUID) async throws -> NotesResponseDTO {
        try await send(
            "GET",
            "v1/match/\(matchID.uuidString)/notes",
            query: [],
            body: nil,
            as: NotesResponseDTO.self
        )
    }

    public func addNote(
        matchID: UUID,
        author: String,
        body: String,
        kind: String
    ) async throws -> MatchNoteDTO {
        let payload = try JSONSerialization.data(withJSONObject: [
            "author": author, "body": body, "kind": kind,
        ])
        return try await send(
            "POST",
            "v1/match/\(matchID.uuidString)/notes",
            query: [],
            body: payload,
            as: MatchNoteDTO.self
        )
    }

    public func editNote(id: UUID, body: String, kind: String) async throws -> MatchNoteDTO {
        let payload = try JSONSerialization.data(withJSONObject: ["body": body, "kind": kind])
        return try await send(
            "PATCH",
            "v1/note/\(id.uuidString)",
            query: [],
            body: payload,
            as: MatchNoteDTO.self
        )
    }

    public func summary(date: String?) async throws -> OpsSummaryDTO {
        var query: [URLQueryItem] = []
        if let date, !date.isEmpty {
            query.append(URLQueryItem(name: "date", value: date))
        }
        return try await send("GET", "v1/ops/summary", query: query, body: nil, as: OpsSummaryDTO.self)
    }

    public func audit(query: AuditQueryDTO) async throws -> AuditResponseDTO {
        var items = [URLQueryItem(name: "limit", value: String(max(1, min(query.limit, 200))))]
        if let subjectKind = query.subjectKind, !subjectKind.isEmpty {
            items.append(URLQueryItem(name: "subject_kind", value: subjectKind))
        }
        if let subjectId = query.subjectId {
            items.append(URLQueryItem(name: "subject_id", value: subjectId.uuidString))
        }
        if let actor = query.actor, !actor.isEmpty {
            items.append(URLQueryItem(name: "actor", value: actor))
        }
        if let action = query.action, !action.isEmpty {
            items.append(URLQueryItem(name: "action", value: action))
        }
        if let from = query.from {
            items.append(URLQueryItem(name: "from", value: OpsFormatting.iso8601(from)))
        }
        if let to = query.to {
            items.append(URLQueryItem(name: "to", value: OpsFormatting.iso8601(to)))
        }
        if let cursor = query.cursor, !cursor.isEmpty {
            items.append(URLQueryItem(name: "cursor", value: cursor))
        }
        return try await send("GET", "v1/ops/audit", query: items, body: nil, as: AuditResponseDTO.self)
    }

    public func resolveIssue(
        id: UUID,
        reason: String,
        idempotencyKey: String
    ) async throws -> ResolveResponseDTO {
        let payload = try JSONSerialization.data(withJSONObject: ["reason": reason])
        return try await send(
            "POST",
            "v1/issue/\(id.uuidString)/resolve",
            query: [],
            body: payload,
            headers: ["Idempotency-Key": idempotencyKey],
            as: ResolveResponseDTO.self
        )
    }

    private func send<T: Decodable>(
        _ method: String,
        _ path: String,
        query: [URLQueryItem],
        body: Data?,
        headers: [String: String] = [:],
        as type: T.Type
    ) async throws -> T {
        var url = baseURL.appendingPathComponent(path)
        if !query.isEmpty {
            url.append(queryItems: query)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(opsToken)", forHTTPHeaderField: "Authorization")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlError as URLError where urlError.code == .cancelled {
            throw CancellationError()
        } catch {
            throw APIError.network
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.network
        }
        switch http.statusCode {
        case 200...299:
            do {
                return try APIDecoding.makeDecoder().decode(type, from: data)
            } catch {
                throw APIError.decoding
            }
        case 401:
            throw APIError.unauthorized
        case 400:
            if let message = Self.errorMessage(from: data) {
                throw APIError.serverMessage(message)
            }
            throw APIError.badRequest
        case 404:
            throw APIError.notFound
        case 409:
            throw APIError.conflict(Self.errorMessage(from: data) ?? "")
        default:
            throw APIError.server
        }
    }

    /// A szerver tipizált JSON hibájából (`{"code","message"}`) a magyar üzenet.
    private static func errorMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = object["message"] as? String,
              !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return message
    }
}
