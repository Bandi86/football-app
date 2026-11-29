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
