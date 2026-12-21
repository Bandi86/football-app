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
            ("Csoport", { $0.group }),
            ("Mérkőzés", { $0.matches.map(intText) }),
            ("Győzelem / döntetlen / vereség", {
                guard let w = $0.wins, let d = $0.draws, let l = $0.losses else { return nil }
                return "\(w)/\(d)/\(l)"
            }),
            ("Pontok", { $0.points.map(intText) }),
            ("Győzelmi arány", {
                guard let w = $0.wins, let m = $0.matches, m > 0 else { return nil }
                return String(format: "%.0f%%", locale: Locale(identifier: "hu_HU"),
                              Double(w) * 100.0 / Double(m))
            }),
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

    /// A hiány „–”, nem 0. A statisztikai sorok coverage-e a mutató saját
    /// meccsszáma (pl. xG), nem a szélesebb `with_stats`.
    public static func prematchRows(home: PrematchStats?, away: PrematchStats?) -> [PrematchRow] {
        guard let home, let away else { return [] }
        // A coverage a mutató saját meccsszámából jön: az xG például sokkal
        // ritkább, mint a lövés, ezért nem hazudhatjuk mindre a with_stats-ot.
        func coverageText(_ counts: [Int], matches: Int) -> String {
            let present = counts.filter { $0 > 0 }
            let used = present.min() ?? 0
            return "\(used)/\(matches) meccs"
        }
        func row(_ group: String, _ label: String, _ pick: (PrematchStats) -> String?,
                 _ coverageOf: (PrematchStats) -> Int) -> PrematchRow? {
            let h = pick(home), a = pick(away)
            guard h != nil || a != nil else { return nil }
            return PrematchRow(
                label: label, home: h ?? "–", away: a ?? "–",
                coverage: coverageText([coverageOf(home), coverageOf(away)], matches: home.matches),
                group: group
            )
        }
        let all: (PrematchStats) -> Int = { $0.matches }
        let spec: [(String, String, (PrematchStats) -> String?, (PrematchStats) -> Int)] = [
            ("Gólok", "Összes gól", { $0.goalsFor.map(intText) }, all),
            ("Gólok", "Gól / meccs", { $0.goalsForAvg.map(doubleText) }, all),
            ("Gólok", "Kapott gól / meccs", { $0.goalsAgainstAvg.map(doubleText) }, all),
            ("Támadás", "Összes xG", { $0.xgFor.map(doubleText) }, { $0.xgMatches }),
            ("Támadás", "xG / meccs", { $0.xgForAvg.map(doubleText) }, { $0.xgMatches }),
            ("Támadás", "Lövés / meccs", { $0.shotsForAvg.map(doubleText) }, { $0.shotsMatches }),
            ("Támadás", "Kapura lövés / meccs",
             { $0.shotsOnTargetForAvg.map(doubleText) }, { $0.shotsMatches }),
            ("Támadás", "Szöglet / meccs", { $0.cornersForAvg.map(doubleText) }, { $0.cornersMatches }),
            ("Védekezés", "Kapott xG / meccs", { $0.xgAgainstAvg.map(doubleText) }, { $0.xgMatches }),
            ("Védekezés", "Kapott szöglet / meccs",
             { $0.cornersAgainstAvg.map(doubleText) }, { $0.cornersMatches }),
            ("Fegyelmi", "Sárga lap / meccs", { $0.yellowForAvg.map(doubleText) }, { $0.cardsMatches }),
            ("Fegyelmi", "Piros lap / meccs", { $0.redForAvg.map(doubleText) }, { $0.cardsMatches }),
            ("Fegyelmi", "Szabálytalanság / meccs",
             { $0.foulsForAvg.map(doubleText) }, { $0.foulsMatches }),
            ("Trend", "BTTS", { $0.bttsPct.map(doubleText) }, all),
            ("Trend", "2,5 felett", { $0.over25Pct.map(doubleText) }, all),
            ("Trend", "Clean sheet", { $0.cleanSheetPct.map(doubleText) }, all)
        ]
        return spec.compactMap { row($0.0, $0.1, $0.2, $0.3) }
    }

    /// A forrás-azonosítók magyar felirata. Ismeretlen forrásnál a nyers
    /// értéket adja vissza, hogy semmi ne tűnjön el csendben.
    public static func sourceLabel(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "fotmob": return "FotMob"
        case "fotmob_table": return "FotMob tabella"
        case "sofascore": return "Sofascore"
        case "research": return "Research"
        case "tipplap": return "Tipplap"
        case "footballdata": return "Football-Data"
        case "soccerway": return "Soccerway"
        case "espn": return "ESPN"
        case "openfoot": return "OpenFoot"
        case "clubelo": return "ClubElo"
        case "forebet": return "Forebet"
        default: return raw
        }
    }

    /// Az esemény forrás-szövegének magyar felirata. A nyers érték az adatban
    /// változatlan marad; a fordítás csak a megjelenítésben történik, és az
    /// ismeretlen szöveget változatlanul hagyja (nincs kitalált fordítás).
    public static func incidentDetailText(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "goal", "goal - scored": return "Gól"
        case "own goal": return "Öngól"
        case "header", "goal - header": return "Fejes"
        case "goal - volley", "overhead kick": return "Volley"
        case "direct freekick", "goal - free-kick": return "Szabadrúgás"
        case "penalty", "penalty - scored": return "Büntető"
        case "penalty - missed": return "Kihagyott büntető"
        case "penalty - saved": return "Kivédett büntető"
        case "penalty - hit woodwork": return "Büntető a kapufán"
        case "yellow card": return "Sárga lap"
        case "red card": return "Piros lap"
        case "substitution": return "Csere"
        case "var": return "VAR-ellenőrzés"
        default: return raw
        }
    }

    /// A kezdés megjelenítése. `date_only` esetén a tárolt idő csak
    /// helyőrző: nem mutatunk hamis órápárt, csak a naptári napot és a
    /// „időpont egyeztetés alatt” jelzést.
    public struct KickoffDisplay: Equatable, Sendable {
        public let primary: String
        public let secondary: String
        public let dateText: String
        public let isExact: Bool
        /// Melyik időzóna szerinti óra ez (`date_only`-nál nincs óra, ezért `nil`).
        /// A napfejléc Budapest-napot mutat, a kezdési idő a gép helyi ideje —
        /// a feliratnak meg kell mondania, melyik melyik.
        public let zoneLabel: String?

        public init(
            primary: String,
            secondary: String,
            dateText: String,
            isExact: Bool,
            zoneLabel: String? = nil
        ) {
            self.primary = primary
            self.secondary = secondary
            self.dateText = dateText
            self.isExact = isExact
            self.zoneLabel = zoneLabel
        }

        /// Dátum + óra pontos időnél, a pontos időzóna megnevezésével;
        /// `date_only` esetén csak a naptári nap, mert a tárolt idő helyőrző.
        public var fullText: String {
            guard isExact else { return dateText }
            let base = "\(dateText) \(primary)"
            return zoneLabel.map { "\(base) · \($0)" } ?? base
        }

        /// Az adatlap „Időpont” sora: `date_only`-nál is látszik a nap, nem
        /// csak a jelzés — a dátum az egyetlen valós információ.
        public var gridText: String {
            isExact ? fullText : "\(dateText) · időpont egyeztetés alatt"
        }
    }

    private static func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    public static func kickoffDisplay(
        precision: String,
        kickoffAt: Date,
        timeZone: TimeZone = .current
    ) -> KickoffDisplay {
        let isDateOnly = precision == "date_only"
        // A date_only helyőrző naptári napja UTC-ben értendő (S148); a pontos
        // idő a megjelenítő időzónájában, ahogy a napi lista is.
        let zone = isDateOnly ? (TimeZone(secondsFromGMT: 0) ?? timeZone) : timeZone
        let dateText = formatter("yyyy. MMMM d.", timeZone: zone).string(from: kickoffAt)
        if isDateOnly {
            return KickoffDisplay(
                primary: "–:–",
                secondary: "időpont egyeztetés alatt",
                dateText: dateText,
                isExact: false
            )
        }
        let weekday = formatter("EEEE", timeZone: zone).string(from: kickoffAt)
        return KickoffDisplay(
            primary: formatter("HH:mm", timeZone: zone).string(from: kickoffAt),
            secondary: "\(dateText), \(weekday)",
            dateText: dateText,
            isExact: true,
            zoneLabel: kickoffZoneLabel(zone)
        )
    }

    /// A megjelenített kezdési idő időzónájának olvasható megnevezése.
    /// Budapestet névvel jelöljük (a napfejléc is ezt használja), minden más
    /// zónát „helyi idő (IANA)” formában, hogy ne lehessen összetéveszteni.
    public static func kickoffZoneLabel(_ timeZone: TimeZone) -> String {
        if timeZone.identifier == DayBoundary.timeZone.identifier {
            return "Budapest idő"
        }
        return "helyi idő (\(timeZone.identifier))"
    }

    /// A végeredmény csak lezárt (`finished`) vagy megítélt (`awarded`) meccsnél
    /// érvényes. Törölt, elhalasztott vagy félbeszakadt meccsnél a forrásból
    /// megmaradt gólszám nem eredmény, ezért nem szabad pontszámként mutatni.
    public static func resultIsFinal(status: String) -> Bool {
        status == "finished" || status == "awarded"
    }

    /// A nem érvényes eredmény magyarázata a részletező számára; `nil`, ha a
    /// státuszhoz tartozhat érvényes eredmény (vagy élő meccs).
    public static func voidResultNote(status: String) -> String? {
        switch status {
        case "canceled": return "Törölt meccs — a rögzített gólszám nem érvényes eredmény."
        case "postponed": return "Elhalasztott meccs — a rögzített gólszám nem érvényes eredmény."
        case "abandoned": return "Félbeszakadt meccs — a rögzített gólszám nem érvényes eredmény."
        default: return nil
        }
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
        // A szöglet/lap sor a saját meccspár-coverage-ét használja, nem a
        // szélesebb with_stats-ot (a fél oldali adat nem ad átlagot).
        let coverage = "\(min(summary.cornersMatches, summary.cardsMatches))/\(summary.matches) meccs alapján"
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
