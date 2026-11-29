import Foundation

/// S233: a meccsrészletező tiszta, tesztelhető formázó rétege.
/// A nézet csak ezt hívja — itt nincs szín, nincs SwiftUI, nincs hálózat.
/// Alapelv: a hiány és a nulla nem azonos; minden mutatóhoz tartozik
/// „mennyi meccsből" és a forrás/időpont a nézetben.
public enum DetailPresentation {

    public struct CompareRow: Equatable, Sendable {
        public let label: String
        public let home: String
        public let away: String
        public init(label: String, home: String, away: String) {
            self.label = label; self.home = home; self.away = away
        }
    }

    private static func intText(_ value: Int?) -> String { value.map(String.init) ?? "–" }
    private static func doubleText(_ value: Double?) -> String {
        guard let value else { return "–" }
        return String(format: "%.2f", locale: Locale(identifier: "hu_HU"), value)
    }
    private static func percentText(_ value: Double?) -> String {
        guard let value else { return "–" }
        return String(format: "%.0f%%", locale: Locale(identifier: "hu_HU"), value)
    }

    /// Szezon-összehasonlítás: csak az a sor jelenik meg, ahol legalább
    /// az egyik oldalon van érték. A hiányzó oldal „–".
    public static func seasonRows(home: InsightSeasonStat?, away: InsightSeasonStat?) -> [CompareRow] {
        func pair(_ label: String, _ pick: (InsightSeasonStat) -> String?) -> CompareRow? {
            let h = home.flatMap(pick)
            let a = away.flatMap(pick)
            guard h != nil || a != nil else { return nil }
            return CompareRow(label: label, home: h ?? "–", away: a ?? "–")
        }
        let candidates: [(String, (InsightSeasonStat) -> String?)] = [
            ("Helyezés", { $0.rankLabel ?? $0.position.map { "\($0)." } }),
            ("Mérkőzés", { $0.matches.map(intText) }),
            ("Győzelem / döntetlen / vereség", {
                guard let w = $0.wins, let d = $0.draws, let l = $0.losses else { return nil }
                return "\(w)/\(d)/\(l)"
            }),
            ("Pontok", { $0.points.map(intText) }),
            ("Gólok (szerzett : kapott)", {
                guard let gf = $0.goalsFor, let ga = $0.goalsAgainst else { return nil }
                return "\(gf):\(ga)"
            }),
            ("Gólkülönbség", { $0.goalDifference.map { $0 >= 0 ? "+\($0)" : "\($0)" } }),
            ("Gól / mérkőzés", { $0.goalsPerGame.map(doubleText) }),
            ("Kapott gól / mérkőzés", { $0.goalsConcededPerGame.map(doubleText) }),
            ("Clean sheet", { $0.cleanSheets.map(intText) }),
            ("Assziszt", { $0.assists.map(intText) }),
            ("Labdabirtoklás", { $0.possessionPct.map(doubleText) }),
            ("Átlagértékelés", { $0.averageRating.map(doubleText) })
        ]
        return candidates.compactMap { pair($0.0, $0.1) }
    }

    /// S234: pre-match metrikák csapatonként, kétoldalas megjelenítéshez.
    public struct PrematchRow: Equatable, Sendable {
        public let label: String
        public let home: String
        public let away: String
        public let coverage: String
        public let group: String
        public init(label: String, home: String, away: String, coverage: String, group: String) {
            self.label = label; self.home = home; self.away = away
            self.coverage = coverage; self.group = group
        }
    }

    /// A hiány „–", nem 0. A statisztikai sorok coverage-e a `with_stats`.
    public static func prematchRows(home: PrematchStats?, away: PrematchStats?) -> [PrematchRow] {
        guard let home, let away else { return [] }
        let all = "\(home.matches) meccs"
        let stat = "\(home.withStats)/\(home.matches) meccs"
        func row(_ group: String, _ label: String, _ pick: (PrematchStats) -> String?,
                 _ coverage: String) -> PrematchRow? {
            let h = pick(home), a = pick(away)
            guard h != nil || a != nil else { return nil }
            return PrematchRow(label: label, home: h ?? "–", away: a ?? "–",
                               coverage: coverage, group: group)
        }
        let spec: [(String, String, (PrematchStats) -> String?, String)] = [
            ("Gólok", "Összes gól", { $0.goalsFor.map(intText) }, all),
            ("Gólok", "Gól / meccs", { $0.goalsForAvg.map(doubleText) }, all),
            ("Gólok", "Kapott gól / meccs", { $0.goalsAgainstAvg.map(doubleText) }, all),
            ("Támadás", "Összes xG", { $0.xgFor.map(doubleText) }, stat),
            ("Támadás", "xG / meccs", { $0.xgForAvg.map(doubleText) }, stat),
            ("Támadás", "Lövés / meccs", { $0.shotsForAvg.map(doubleText) }, stat),
            ("Támadás", "Kapura lövés / meccs", { $0.shotsOnTargetForAvg.map(doubleText) }, stat),
            ("Támadás", "Szöglet / meccs", { $0.cornersForAvg.map(doubleText) }, stat),
            ("Védekezés", "Kapott xG / meccs", { $0.xgAgainstAvg.map(doubleText) }, stat),
            ("Védekezés", "Kapott szöglet / meccs", { $0.cornersAgainstAvg.map(doubleText) }, stat),
            ("Fegyelmi", "Sárga lap / meccs", { $0.yellowForAvg.map(doubleText) }, stat),
            ("Fegyelmi", "Piros lap / meccs", { $0.redForAvg.map(doubleText) }, stat),
            ("Fegyelmi", "Szabálytalanság / meccs", { $0.foulsForAvg.map(doubleText) }, stat),
            ("Trend", "BTTS", { $0.bttsPct.map(doubleText) }, all),
            ("Trend", "2,5 felett", { $0.over25Pct.map(doubleText) }, all),
            ("Trend", "Clean sheet", { $0.cleanSheetPct.map(doubleText) }, all)
        ]
        return spec.compactMap { row($0.0, $0.1, $0.2, $0.3) }
    }

    public struct H2HMetric: Equatable, Sendable {
        public let label: String
        public let value: String
        public let coverage: String
        public init(label: String, value: String, coverage: String) {
            self.label = label; self.value = value; self.coverage = coverage
        }
    }

    /// A backend `h2h_summary` sorai — minden érték mellett a coverage.
    /// Ha nincs elég rögzített statisztika, a számolt mezők „–"-t mutatnak.
    public static func h2hMetrics(_ summary: H2HSummary?) -> [H2HMetric] {
        guard let summary else { return [] }
        let coverage = "\(summary.withStats)/\(summary.matches) meccs alapján"
        var rows = [
            H2HMetric(label: "Összes gól", value: intText(summary.totalGoals), coverage: "\(summary.matches) meccs"),
            H2HMetric(label: "BTTS", value: percentText(summary.bttsPct), coverage: "\(summary.matches) meccs")
        ]
        if summary.over25Pct != nil {
            rows.append(H2HMetric(label: "2,5 felett", value: percentText(summary.over25Pct), coverage: "\(summary.matches) meccs"))
        }
        if summary.cornersAvg != nil || summary.cardsAvg != nil {
            rows.append(H2HMetric(label: "Szöglet / lap átlag",
                                   value: "\(doubleText(summary.cornersAvg)) / \(doubleText(summary.cardsAvg))",
                                   coverage: coverage))
        }
        return rows
    }
}
