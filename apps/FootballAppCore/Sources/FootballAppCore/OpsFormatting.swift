import Foundation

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

    /// Forrás-egészség: emberi adatméret (KB/MB, magyar tizedesvesszővel).
    public static func bytes(_ value: Int?) -> String {
        guard let value else { return "—" }
        if value < 1024 { return "\(value) B" }
        if value < 1024 * 1024 {
            let kb = String(format: "%.1f", Double(value) / 1024).replacingOccurrences(of: ".", with: ",")
            return "\(kb) KB"
        }
        let mb = String(format: "%.1f", Double(value) / (1024 * 1024)).replacingOccurrences(of: ".", with: ",")
        return "\(mb) MB"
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
