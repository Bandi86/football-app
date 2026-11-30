import Foundation

/// S238: az öt meccs alapján számolt pre-match várakozás és a tényleges
/// meccsadat összehasonlítása. Lezárt meccsnél ez érdekesebb, mint önmagában
/// aforma — a kettő együtt mutatja, mit jelzett előre a forrás és mi történt.
public struct PrematchVsActualRow: Equatable, Sendable {
    public let label: String
    public let homeExpected: String
    public let homeActual: String
    public let awayExpected: String
    public let awayActual: String
    public let coverage: String?

    public init(label: String, homeExpected: String, homeActual: String,
                awayExpected: String, awayActual: String, coverage: String?) {
        self.label = label; self.homeExpected = homeExpected; self.homeActual = homeActual
        self.awayExpected = awayExpected; self.awayActual = awayActual
        self.coverage = coverage
    }
}

public enum PrematchComparison {
    private static func num(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.2f", locale: Locale(identifier: "hu_HU"), v)
    }
    private static func int(_ v: Int?) -> String { v.map(String.init) ?? "–" }

    /// Egyértelmű borítottság: az átlag hány meccsből számolt, hány ötös formából.
    /// A hiányt nem rejtjük véka alá: "3/5 meccs" azt jelenti, hogy az öt
    /// formameccsből csak háromhoz volt meg a statisztika.
    private static func coverage(_ counted: Int, of total: Int, field: String) -> String {
        "\(counted)/\(total) meccs · \(field)"
    }

    /// A két oldal borítottságából egy szöveget ad: a kisebbikat mutatjuk,
    /// hogy a gyengébb adat ne nézzen jobbnak, mint amilyen.
    private static func coverage(_ homeCounted: Int, _ awayCounted: Int,
                                 of homeTotal: Int, _ awayTotal: Int,
                                 field: String) -> String {
        let h = coverage(homeCounted, of: homeTotal, field: field)
        let a = coverage(awayCounted, of: awayTotal, field: field)
        return h == a ? h : "H: \(h) · V: \(a)"
    }

    /// Csak akkor ad sort, ha van legalább egy elvárt és egy tényleges érték.
    /// A hiány mindenhol „–", nem 0.
    public static func rows(
        home: PrematchStats?, away: PrematchStats?,
        homeGoals: Int?, awayGoals: Int?,
        homeXg: Double?, awayXg: Double?,
        homeCorners: Int?, awayCorners: Int?,
        homeShots: Int?, awayShots: Int?,
        homeShotsOnTarget: Int?, awayShotsOnTarget: Int?,
        homeYellow: Int?, awayYellow: Int?,
        homeFouls: Int?, awayFouls: Int?
    ) -> [PrematchVsActualRow] {
        guard let home, let away else { return [] }
        var result: [PrematchVsActualRow] = []

        let gfH = home.goalsForAvg.map(num), gfA = away.goalsForAvg.map(num)
        if gfH != nil || gfA != nil || homeGoals != nil || awayGoals != nil {
            result.append(PrematchVsActualRow(
                label: "Gól / meccs",
                homeExpected: gfH ?? "–", homeActual: int(homeGoals),
                awayExpected: gfA ?? "–", awayActual: int(awayGoals),
                coverage: coverage(home.matches, away.matches,
                                   of: home.matches, away.matches, field: "gólok")))
        }

        let xH = home.xgForAvg.map(num), xA = away.xgForAvg.map(num)
        if xH != nil || xA != nil || homeXg != nil || awayXg != nil {
            result.append(PrematchVsActualRow(
                label: "xG",
                homeExpected: xH ?? "–", homeActual: num(homeXg),
                awayExpected: xA ?? "–", awayActual: num(awayXg),
                coverage: coverage(home.xgMatches, away.xgMatches,
                                   of: home.matches, away.matches, field: "xG")))
        }

        let cH = home.cornersForAvg.map(num), cA = away.cornersForAvg.map(num)
        if cH != nil || cA != nil || homeCorners != nil || awayCorners != nil {
            result.append(PrematchVsActualRow(
                label: "Szöglet",
                homeExpected: cH ?? "–", homeActual: int(homeCorners),
                awayExpected: cA ?? "–", awayActual: int(awayCorners),
                coverage: coverage(home.cornersMatches, away.cornersMatches,
                                   of: home.matches, away.matches, field: "szöglet")))
        }
        let extra: [(String, Double?, Double?, Int?, Int?, Int, Int, String)] = [
            ("Lövés", home.shotsForAvg, away.shotsForAvg, homeShots, awayShots,
             home.shotsMatches, away.shotsMatches, "lövés"),
            ("Kapura lövés", home.shotsOnTargetForAvg, away.shotsOnTargetForAvg,
             homeShotsOnTarget, awayShotsOnTarget,
             home.shotsMatches, away.shotsMatches, "kapura lövés"),
            ("Sárga lap", home.yellowForAvg, away.yellowForAvg, homeYellow, awayYellow,
             home.cardsMatches, away.cardsMatches, "lap"),
            ("Szabálytalanság", home.foulsForAvg, away.foulsForAvg, homeFouls, awayFouls,
             home.foulsMatches, away.foulsMatches, "szabálytalanság")
        ]
        for item in extra {
            let (label, he, ae, ha, aa, hc, ac, field) = item
            guard he != nil || ae != nil || ha != nil || aa != nil else { continue }
            result.append(PrematchVsActualRow(
                label: label,
                homeExpected: he.map(num) ?? "–", homeActual: ha.map(int) ?? "–",
                awayExpected: ae.map(num) ?? "–", awayActual: aa.map(int) ?? "–",
                coverage: coverage(hc, ac, of: home.matches, away.matches, field: field)))
        }
        return result
    }
}
