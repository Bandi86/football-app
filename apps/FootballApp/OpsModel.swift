import Foundation
import Observation
import FootballAppCore

@MainActor
@Observable
final class OpsModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded(OpsStatus)
        case error(APIError)
    }

    enum ListState: Equatable {
        case idle
        case loading
        case loaded(IssuesResponseDTO)
        case error(APIError)
    }

    enum HistoryState: Equatable {
        case idle
        case loading
        case loaded(HistoryResponseDTO)
        case error(APIError)
    }

    enum SummaryState: Equatable {
        case idle
        case loading
        case loaded(OpsSummaryDTO)
        case error(APIError)
    }

    enum AuditState: Equatable {
        case idle
        case loading
        case loaded(AuditResponseDTO)
        case error(APIError)
    }

    enum SourcesState: Equatable {
        case idle
        case loading
        case loaded(OpsSourcesResponseDTO)
        case error(APIError)
    }

    enum SystemState: Equatable {
        case idle
        case loading
        case loaded(OpsSystemDTO)
        case error(APIError)
    }

    /// A megoldás-művelet állapota: a lista csak visszaigazolt válasz után frissül,
    /// hiba esetén a már betöltött lista megmarad és az indokló lap mutatja a hibát.
    enum ResolveState: Equatable {
        case idle
        case submitting
        case failed(APIError)
        case validation(String)
    }

    var state: State = .idle
    var issuesState: ListState = .idle
    var historyState: HistoryState = .idle
    var summaryState: SummaryState = .idle
    var auditState: AuditState = .idle
    var sourcesState: SourcesState = .idle
    var systemState: SystemState = .idle

    /// Az összefoglaló dátuma `yyyy-MM-dd` kulcsként; változása új lekérést indít.
    /// Az API `/v1/ops/summary?date=` paraméterével azonos formátum.
    var summaryDate = OpsFormatting.dateKey(Date()) {
        didSet { Task { await loadSummary() } }
    }

    /// A globális audit-feed szűrője (tárgy, actor, action, időszak, cursor).
    var auditQuery = AuditQueryDTO() {
        didSet {
            if oldValue != auditQuery {
                Task { await loadAudit() }
            }
        }
    }

    /// A globális audit-feed tárgy szerinti szűrője (kompatibilitás a nézettel).
    var auditSubjectKind: String? {
        get { auditQuery.subjectKind }
        set {
            let normalized = newValue?.isEmpty == false ? newValue : nil
            updateAuditQuery { $0.subjectKind = normalized }
        }
    }

    /// Az oldal scope-ja: globális vagy mai nap. Váltáskor minden
    /// alárendelt erőforrás újra kér (a globális és napi szám nem keveredik).
    var scope: OpsScope = .global

    /// A hiánylista szűrője; alapértelmezésben csak a nyitott jeleket kéri.
    var query = IssuesQueryDTO(openOnly: true) {
        didSet { Task { await loadIssues() } }
    }

    /// Kiválasztott jel: a részletező lap (leírás + idővonal) nyílik meg.
    private(set) var selectedIssue: IssueRowDTO?

    /// A megoldás-megerősítő lap állapota.
    private(set) var pendingResolveIssue: IssueRowDTO?
    var resolveReason = ""
    private(set) var resolveState: ResolveState = .idle
    private(set) var resolveIdempotencyKey = ""
    /// Az utolsó visszaigazolt lezárás válasza (audit_id, reused, resolved_at).
    private(set) var lastResolveOutcome: ResolveResponseDTO?
    private var resolveKeyReason: String?

    private let loader: any RuntimeInfoLoading
    private let serviceFactory: (RuntimeInfo) throws -> OpsService
    private var generation = 0
    private var issuesGeneration = 0
    private var historyGeneration = 0
    private var summaryGeneration = 0
    private var auditGeneration = 0
    private var sourcesGeneration = 0
    private var systemGeneration = 0
    private var resolveGeneration = 0

    init(
        loader: any RuntimeInfoLoading = RuntimeInfoLoader(),
        serviceFactory: ((RuntimeInfo) throws -> OpsService)? = nil
    ) {
        self.loader = loader
        self.serviceFactory = serviceFactory ?? Self.makeService
    }

    func load() async {
        generation &+= 1
        let currentGeneration = generation
        if case .loaded = state {} else { state = .loading }
        do {
            let service = try makeServiceFromRuntime()
            let status = try await service.status()
            guard currentGeneration == generation else { return }
            state = .loaded(status)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard currentGeneration == generation else { return }
            state = .error(error)
        } catch {
            guard currentGeneration == generation else { return }
            state = .error(.network)
        }
    }

    func loadIssues() async {
        issuesGeneration &+= 1
        let currentGeneration = issuesGeneration
        if case .loaded = issuesState {} else { issuesState = .loading }
        do {
            let service = try makeServiceFromRuntime()
            let response = try await service.issues(query: query)
            guard currentGeneration == issuesGeneration else { return }
            issuesState = .loaded(response)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard currentGeneration == issuesGeneration else { return }
            issuesState = .error(error)
        } catch {
            guard currentGeneration == issuesGeneration else { return }
            issuesState = .error(.network)
        }
    }

    /// A következő lap hozzáfűzése a már betöltött hiánylistához.
    /// Cursor-alapú (keyset) lapozás; régi szerver cursor nélkül offsetre esik vissza.
    func loadMoreIssues() async {
        guard case .loaded(let current) = issuesState else { return }
        let hasMore = current.hasMore ?? ((current.total ?? current.count) > current.issues.count)
        guard hasMore else { return }
        var nextQuery = query
        if let cursor = current.nextCursor, !cursor.isEmpty {
            nextQuery.cursor = cursor
            nextQuery.offset = nil
        } else {
            nextQuery.offset = current.issues.count
        }
        nextQuery.limit = query.limit ?? 500
        let generationAtStart = issuesGeneration
        do {
            let service = try makeServiceFromRuntime()
            let more = try await service.issues(query: nextQuery)
            guard generationAtStart == issuesGeneration,
                  case .loaded(let latest) = issuesState else { return }
            let merged = IssuesResponseDTO(
                issues: latest.issues + more.issues,
                count: latest.issues.count + more.issues.count,
                total: more.total ?? latest.total,
                nextCursor: more.nextCursor,
                hasMore: more.hasMore,
                asOf: more.asOf ?? latest.asOf,
                facets: more.facets ?? latest.facets
            )
            issuesState = .loaded(merged)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard generationAtStart == issuesGeneration else { return }
            issuesState = .error(error)
        } catch {
            guard generationAtStart == issuesGeneration else { return }
            issuesState = .error(.network)
        }
    }

    /// Egy jel kiválasztása; a régi idővonal-eredmény nem írja felül az újat.
    func selectIssue(_ issue: IssueRowDTO) {
        selectedIssue = issue
        historyGeneration &+= 1
        guard issue.subjectKind == .match else {
            historyState = .loaded(HistoryResponseDTO(entries: []))
            return
        }
        historyState = .loading
        Task { await loadHistory(for: issue) }
    }

    func closeIssue() {
        historyGeneration &+= 1
        selectedIssue = nil
        historyState = .idle
    }

    func loadHistory(for issue: IssueRowDTO) async {
        historyGeneration &+= 1
        let currentGeneration = historyGeneration
        do {
            let service = try makeServiceFromRuntime()
            let response = try await service.history(
                matchID: issue.subjectId, limit: 50
            )
            guard currentGeneration == historyGeneration else { return }
            historyState = .loaded(response)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard currentGeneration == historyGeneration else { return }
            historyState = .error(error)
        } catch {
            guard currentGeneration == historyGeneration else { return }
            historyState = .error(.network)
        }
    }

    func loadSummary() async {
        summaryGeneration &+= 1
        let current = summaryGeneration
        if case .loaded = summaryState {} else { summaryState = .loading }
        do {
            let service = try makeServiceFromRuntime()
            let summary = try await service.summary(date: summaryDate)
            guard current == summaryGeneration else { return }
            summaryState = .loaded(summary)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard current == summaryGeneration else { return }
            summaryState = .error(error)
        } catch {
            guard current == summaryGeneration else { return }
            summaryState = .error(.network)
        }
    }

    /// Bármely audit-szűrő módosítása: a cursor nullázódik (új pillanatkép) és
    /// a feed újratöltődik.
    func updateAuditQuery(_ transform: (inout AuditQueryDTO) -> Void) {
        var next = auditQuery
        transform(&next)
        next.cursor = nil
        guard next != auditQuery else { return }
        auditQuery = next
    }

    /// Az audit-szűrők visszaállítása az alapértelmezésre.
    func resetAuditQuery() {
        var next = AuditQueryDTO(limit: auditQuery.limit)
        next.subjectId = auditQuery.subjectId
        guard next != auditQuery else { return }
        auditQuery = next
    }

    func loadAudit() async {
        auditGeneration &+= 1
        let current = auditGeneration
        if case .loaded = auditState {} else { auditState = .loading }
        do {
            let service = try makeServiceFromRuntime()
            let response = try await service.audit(query: auditQuery)
            guard current == auditGeneration else { return }
            auditState = .loaded(response)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard current == auditGeneration else { return }
            auditState = .error(error)
        } catch {
            guard current == auditGeneration else { return }
            auditState = .error(.network)
        }
    }

    /// A következő audit-oldal hozzáfűzése cursorral; hiba nem törli a listát.
    func loadMoreAudit() async {
        guard case .loaded(let current) = auditState else { return }
        let hasMore = current.hasMore ?? ((current.total ?? current.count) > current.entries.count)
        guard hasMore, let cursor = current.nextCursor, !cursor.isEmpty else { return }
        var nextQuery = auditQuery
        nextQuery.cursor = cursor
        nextQuery.limit = auditQuery.limit
        let generationAtStart = auditGeneration
        do {
            let service = try makeServiceFromRuntime()
            let more = try await service.audit(query: nextQuery)
            guard generationAtStart == auditGeneration,
                  case .loaded(let latest) = auditState else { return }
            let merged = AuditResponseDTO(
                entries: latest.entries + more.entries,
                count: latest.entries.count + more.entries.count,
                total: more.total ?? latest.total,
                hasMore: more.hasMore,
                nextCursor: more.nextCursor,
                asOf: more.asOf ?? latest.asOf
            )
            auditState = .loaded(merged)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard generationAtStart == auditGeneration else { return }
            auditState = .error(error)
        } catch {
            guard generationAtStart == auditGeneration else { return }
            auditState = .error(.network)
        }
    }

    func loadSources() async {
        sourcesGeneration &+= 1
        let current = sourcesGeneration
        if case .loaded = sourcesState {} else { sourcesState = .loading }
        do {
            let service = try makeServiceFromRuntime()
            let response = try await service.sources()
            guard current == sourcesGeneration else { return }
            sourcesState = .loaded(response)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard current == sourcesGeneration else { return }
            sourcesState = .error(error)
        } catch {
            guard current == sourcesGeneration else { return }
            sourcesState = .error(.network)
        }
    }

    func loadSystem() async {
        systemGeneration &+= 1
        let current = systemGeneration
        if case .loaded = systemState {} else { systemState = .loading }
        do {
            let service = try makeServiceFromRuntime()
            let response = try await service.system()
            guard current == systemGeneration else { return }
            systemState = .loaded(response)
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard current == systemGeneration else { return }
            systemState = .error(error)
        } catch {
            guard current == systemGeneration else { return }
            systemState = .error(.network)
        }
    }

    // MARK: - Megoldás (megerősítés + indoklás + idempotencia)

    /// A megoldás-megerősítő lap megnyitása egy nyitott jelhez.
    func beginResolve(_ issue: IssueRowDTO) {
        resolveGeneration &+= 1
        pendingResolveIssue = issue
        resolveReason = ""
        resolveState = .idle
        lastResolveOutcome = nil
        resolveIdempotencyKey = UUID().uuidString.lowercased()
        resolveKeyReason = nil
    }

    func cancelResolve() {
        resolveGeneration &+= 1
        pendingResolveIssue = nil
        resolveReason = ""
        resolveState = .idle
        resolveIdempotencyKey = ""
        resolveKeyReason = nil
    }

    /// A megerősített lezárás elküldése. Csak a szerver visszaigazolt
    /// válasza után frissül a lista; hiba esetén a lista érintetlen marad.
    func submitResolve() async {
        guard let issue = pendingResolveIssue else { return }
        if resolveState == .submitting { return }
        let reason = resolveReason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reason.isEmpty else {
            resolveState = .validation(AccessibilityLabels.resolveReasonRequiredMessage)
            return
        }
        if resolveKeyReason != reason {
            resolveIdempotencyKey = UUID().uuidString.lowercased()
            resolveKeyReason = reason
        }
        let key = resolveIdempotencyKey
        resolveGeneration &+= 1
        let currentGeneration = resolveGeneration
        resolveState = .submitting
        do {
            let service = try makeServiceFromRuntime()
            let outcome = try await service.resolveIssue(
                id: issue.id, reason: reason, idempotencyKey: key
            )
            guard currentGeneration == resolveGeneration else { return }
            lastResolveOutcome = outcome
            resolveState = .idle
            pendingResolveIssue = nil
            resolveReason = ""
            resolveIdempotencyKey = ""
            resolveKeyReason = nil
            // A válasz visszaigazolása után minden érintett erőforrás frissül.
            await loadIssues()
            await loadSummary()
            await loadAudit()
            await loadSources()
            await loadSystem()
            await load()
        } catch is CancellationError {
            return
        } catch let error as APIError {
            guard currentGeneration == resolveGeneration else { return }
            resolveState = .failed(error)
        } catch {
            guard currentGeneration == resolveGeneration else { return }
            resolveState = .failed(.network)
        }
    }

    /// Kiemelt akcióhoz tartozó jel megkeresése a betöltött listában.
    func issue(withID id: UUID) -> IssueRowDTO? {
        guard case .loaded(let response) = issuesState else { return nil }
        return response.issues.first { $0.id == id }
    }

    /// 60 mp-enkénti automatikus frissítés, amíg a nézet látható.
    func refreshLoop() async {
        while !Task.isCancelled {
            await load()
            await loadIssues()
            await loadSources()
            await loadSystem()
            await loadSummary()
            await loadAudit()
            try? await Task.sleep(for: .seconds(60))
        }
    }

    /// Scope-váltás: a hiánylista és az összefoglaló a kiválasztott scope-ra áll.
    func setScope(_ newScope: OpsScope) {
        guard newScope != scope else { return }
        scope = newScope
        switch newScope {
        case .global:
            var next = query
            next.scope = "all"
            next.date = nil
            query = next
        case .day:
            var next = query
            next.scope = "day"
            next.date = OpsFormatting.dateKey(Date())
            query = next
            summaryDate = OpsFormatting.dateKey(Date())
        }
    }

    /// Kézi frissítés: minden erőforrást újratölt.
    func refreshAll() async {
        await load()
        await loadIssues()
        await loadSources()
        await loadSystem()
        await loadSummary()
        await loadAudit()
    }

    private func makeServiceFromRuntime() throws -> OpsService {
        try serviceFactory(loader.load())
    }

    private static func makeService(_ info: RuntimeInfo) throws -> OpsService {
        guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
            throw APIError.runtimeMissing
        }
        guard let opsToken = info.opsToken, !opsToken.isEmpty else {
            throw APIError.unauthorized
        }
        return HTTPOpsService(baseURL: baseURL, opsToken: opsToken)
    }
}

/// Az Üzemeltetés oldal scope-ja.
enum OpsScope: String, CaseIterable, Equatable {
    case global
    case day

    var label: String {
        switch self {
        case .global: return "Globális"
        case .day: return "Mai nap"
        }
    }
}
