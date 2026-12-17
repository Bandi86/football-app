import Foundation

/// Egy allowlistelt részlet-mező emberi címkével és értékkel (audit/issue detail).
public struct OpsDetailItem: Equatable, Sendable, Identifiable {
    public let key: String
    public let label: String
    public let value: String

    public var id: String { key }

    public init(key: String, label: String, value: String) {
        self.key = key
        self.label = label
        self.value = value
    }
}

/// Üzemeltetési szövegek egyetlen forrása. A szín itt sem hordoz egyedül
/// információt: minden jelhez tartozik magyar szöveg is.
public enum OpsFormatting {
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    public static func issueCodeLabel(_ code: IssueCode) -> String {
        switch code {
        case .missingLogo: return "Hiányzó logó"
        case .missingOdds: return "Hiányzó odds"
        case .openPast: return "Lejárt, nyitott"
        case .missingResult: return "Eredmény nélkül"
        case .duplicateSuspect: return "Duplikátum gyanú"
        case .identityReview: return "Identitás-review"
        case .staleStatus: return "Elavult státusz"
        case .sourceConflict: return "Forrásütközés"
        case .resultStatusConflict: return "Állapot–eredmény ellentmondás"
        case .other(let raw): return raw.isEmpty ? "Egyéb hiány" : "Egyéb hiány: \(raw)"
        }
    }

    public static func severityLabel(_ severity: IssueSeverity) -> String {
        switch severity {
        case .info: return "Tájékoztatás"
        case .warning: return "Figyelmeztetés"
        case .hard: return "Súlyos"
        case .unknown: return "Ismeretlen súlyosság"
        }
    }

    public static func sourceLabel(_ source: String) -> String {
        switch source {
        case "daily-check": return "Napi ellenőrzés"
        case "integrity": return "Integritás"
        case "manual": return "Kézi javítás"
        case "agent": return "Ügynök"
        default: return source.isEmpty ? "Ismeretlen forrás" : source
        }
    }

    public static func subjectLabel(_ kind: IssueSubjectKind) -> String {
        switch kind {
        case .match: return "Meccs"
        case .team: return "Csapat"
        case .competition: return "Verseny"
        case .unknown: return "Ismeretlen tárgy"
        }
    }

    public static func noteKindLabel(_ kind: String) -> String {
        switch kind {
        case "info": return "Információ"
        case "problem": return "Probléma"
        case "fix": return "Javítás"
        case "question": return "Kérdés"
        case "resolved": return "Megoldva"
        default: return kind.isEmpty ? "Jegyzet" : kind
        }
    }

    /// Első/utolsó láttatás magyar időbélyege (a nyers UTC helyett).
    public static func timestamp(_ date: Date) -> String {
        timestampFormatter.string(from: date)
    }

    /// Forrás-egészség: emberi adatméret (KB/MB/GB, magyar tizedesvesszővel).
    public static func bytes(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value < 1024 { return "\(value) B" }
        if value < 1024 * 1024 {
            let kb = String(format: "%.1f", Double(value) / 1024).replacingOccurrences(of: ".", with: ",")
            return "\(kb) KB"
        }
        if value < 1024 * 1024 * 1024 {
            let mb = String(format: "%.1f", Double(value) / (1024 * 1024)).replacingOccurrences(of: ".", with: ",")
            return "\(mb) MB"
        }
        let gb = String(format: "%.1f", Double(value) / (1024 * 1024 * 1024)).replacingOccurrences(of: ".", with: ",")
        return "\(gb) GB"
    }

    /// Darabszám ezres csoportosítással, normál szóközzel (pl. „2 516”).
    public static func count(_ value: Int) -> String {
        let negative = value < 0
        let digits = String(abs(value))
        var grouped = ""
        for (index, digit) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 {
                grouped.append(" ")
            }
            grouped.append(digit)
        }
        return negative ? "-\(grouped)" : grouped
    }

    /// Uptime emberi szövege („3 óra 4 perc”); ismeretlen időtartamnál „—”.
    public static func uptime(_ seconds: Int?) -> String {
        guard let seconds else { return "—" }
        let total = max(0, seconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 {
            return hours > 0 ? "\(days) nap \(hours) óra" : "\(days) nap"
        }
        if hours > 0 {
            return minutes > 0 ? "\(hours) óra \(minutes) perc" : "\(hours) óra"
        }
        if minutes > 0 {
            return "\(minutes) perc"
        }
        return "\(total) másodperc"
    }

    /// Egy ismert időpont relatív kora („3 perce”, „2 órája”); `nil` → „ismeretlen”.
    public static func relativeAge(_ date: Date?, now: Date = Date()) -> String {
        guard let date else { return "ismeretlen" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 { return "\(seconds) másodperce" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) perce" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) órája" }
        return "\(hours / 24) napja"
    }

    /// Publish gate állapot emberi címkéje.
    public static func gateStateLabel(_ raw: String) -> String {
        switch raw {
        case "verified_publish": return "Ellenőrzött publikálható"
        case "provisional_publish": return "Ideiglenesen publikálható"
        case "withheld": return "Visszatartva"
        case "quarantined": return "Karanténban"
        default: return raw.isEmpty ? "Ismeretlen állapot" : raw
        }
    }

    /// Withheld ok (rule_key) emberi címkéje; ismeretlen kulcsnál a nyers kulcs marad.
    public static func withheldReasonLabel(_ ruleKey: String) -> String {
        switch ruleKey {
        case "MATCH_RESULT_REQUIRED": return "Lezárt meccshez hiányzik az érvényes eredmény"
        case "RESULT_STATUS_INVARIANT": return "Az eredmény és a státusz ellentmond egymásnak"
        case "SAME_TEAM_BOTH_SIDES": return "Ugyanaz a csapat mindkét oldalon"
        case "FOREIGN_TEAMS_DOMESTIC_COMPETITION": return "Külföldi csapatok hazai versenyben"
        case "MATERIAL_SOURCE_CONFLICT": return "Lényegi forrásütközés"
        default: return ruleKey.isEmpty ? "Ismeretlen ok" : ruleKey
        }
    }

    /// Forrás-egészség: késleltetés milliszekundumban.
    public static func latency(_ ms: Int?) -> String {
        guard let ms else { return "—" }
        return "\(ms) ms"
    }

    /// Breaker-állapot magyar címkéje (a nyers enum helyett).
    public static func breakerLabel(_ state: String) -> String {
        switch state {
        case "closed": return "zárva (OK)"
        case "open": return "nyitva"
        case "half_open": return "félig nyitva"
        default: return state.isEmpty ? "ismeretlen" : state
        }
    }

    /// Forrás-lefedettség emberi összefoglalója; a nulla értékek nem kerülnek bele.
    public static func coverageSummary(_ coverage: OpsCoverageCountsDTO) -> String {
        guard coverage.total > 0 else { return "még nincs lefedettségi adat" }
        var parts = ["kész \(coverage.done)"]
        if coverage.noData > 0 { parts.append("nincs adat \(coverage.noData)") }
        if coverage.failed > 0 { parts.append("hiba \(coverage.failed)") }
        if coverage.blocked > 0 { parts.append("blokkolva \(coverage.blocked)") }
        if coverage.quarantined > 0 { parts.append("karantén \(coverage.quarantined)") }
        if coverage.stale > 0 { parts.append("elavult \(coverage.stale)") }
        if coverage.pending > 0 { parts.append("függő \(coverage.pending)") }
        if coverage.fetching > 0 { parts.append("lekérés alatt \(coverage.fetching)") }
        if coverage.skipped > 0 { parts.append("kihagyva \(coverage.skipped)") }
        return parts.joined(separator: " · ")
    }

    /// RFC 3339 időbélyeg az API `from`/`to` szűrőihez.
    public static func iso8601(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// Tárgy-típus emberi címkéje (audit-sorokhoz).
    public static func subjectKindLabel(_ raw: String) -> String {
        switch raw {
        case "match": return "Meccs"
        case "team": return "Csapat"
        case "competition": return "Verseny"
        case "day": return "Nap"
        default: return raw.isEmpty ? "Ismeretlen tárgy" : raw
        }
    }

    /// Audit-akciók magyar címkéje; ismeretlen akciónál a nyers név marad.
    public static func auditActionLabel(_ action: String) -> String {
        switch action {
        case "manual_match_edit": return "Kézi meccsszerkesztés"
        case "issue_resolved": return "Hiányjel lezárva"
        case "issues_detected": return "Hiányjelek észlelve"
        case "identity_approve_create": return "Identitás jóváhagyva"
        case "match_dedupe_merge": return "Duplikátum összevonva"
        case "player_import": return "Játékosimport"
        case "team_stats_import": return "Csapatstatisztika-import"
        case "referee_null_backfill": return "Játékvezető pótlása"
        case "research_match_link": return "Kutatási meccs-link"
        case "match_team_relink": return "Csapat újrakapcsolása"
        default: return action.isEmpty ? "Ismeretlen művelet" : action
        }
    }

    private static func detailLabel(_ key: String) -> String {
        switch key {
        case "reason": return "Indoklás"
        case "note": return "Megjegyzés"
        case "policy": return "Szabályzat"
        case "rule", "rule_key": return "Szabály"
        case "source": return "Forrás"
        case "source_ref": return "Forrás-hivatkozás"
        case "file": return "Fájl"
        case "batch": return "Köteg"
        case "rows": return "Sorok"
        case "official_rows": return "Hivatalos sorok"
        case "uid": return "Azonosító"
        case "ok": return "Rendben"
        case "duplicate_id": return "Duplikátum"
        case "home": return "Hazai"
        case "away": return "Vendég"
        case "competition": return "Verseny"
        case "winner": return "Győztes"
        case "label": return "Címke"
        case "date": return "Dátum"
        case "code": return "Kód"
        case "issue_id": return "Hiányjel"
        case "match_id": return "Meccs"
        case "severity": return "Súlyosság"
        case "side": return "Oldal"
        case "bytes": return "Méret (byte)"
        case "key": return "Kulcs"
        case "field_key": return "Mező"
        case "action": return "Művelet"
        case "reverify_day": return "Újraellenőrzés napja"
        default: return key.replacingOccurrences(of: "_", with: " ")
        }
    }

    private static let detailPriority: [String] = [
        "reason", "note", "policy", "rule", "rule_key", "source", "source_ref",
        "file", "batch", "rows", "official_rows", "ok",
    ]

    /// Az allowlistelt `detail` emberi mezői: az indoklás/megjegyzés elöl,
    /// a többi kulcs rendezve; az ismeretlen kulcs is olvasható marad.
    public static func detailItems(_ detail: JSONValue?) -> [OpsDetailItem] {
        guard case .object(let fields)? = detail else { return [] }
        let keys = fields.keys.sorted { lhs, rhs in
            let l = detailPriority.firstIndex(of: lhs) ?? Int.max
            let r = detailPriority.firstIndex(of: rhs) ?? Int.max
            return l == r ? lhs < rhs : l < r
        }
        return keys.compactMap { key in
            guard let value = fields[key] else { return nil }
            let text = value.displayText
            guard !text.isEmpty else { return nil }
            return OpsDetailItem(key: key, label: detailLabel(key), value: text)
        }
    }

    /// A `/v1/ops/summary?date=` és a DTO `date` mezőjének közös kulcsa.
    /// Az API a napot Europe/Budapest szerint értelmezi, ezért itt sem a gép
    /// időzónája dönt.
    public static func dateKey(_ date: Date) -> String {
        DayBoundary.dateKey(for: date)
    }

    /// Az összefoglaló dátumválasztója: a mai nap és az előző hat nap,
    /// magyar címkével. A kulcs megegyezik az API `date` paraméterével.
    public static func summaryDateOptions(
        from date: Date = Date(),
        count: Int = 7
    ) -> [(key: String, label: String)] {
        let calendar = DayBoundary.calendar
        return (0..<max(1, count)).map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: date) ?? date
            let label = offset == 0 ? "Mai nap" : offset == 1 ? "Előző nap" : "\(offset) napja"
            return (dateKey(day), label)
        }
    }
}
