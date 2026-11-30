import Foundation

/// S240: a rögzített predikciók utólagos ellenőrzése. Csak lezárt meccsnél
/// érvényes — a hiányzó tényt nem pótoljuk, a találatot nem számoljuk át.
public struct PredictionCheck: Equatable, Sendable {
    public let source: String
    public let label: String
    public let predicted: String
    public let actual: String
    public let verdict: String
    public let note: String?

    public init(source: String, label: String, predicted: String,
                actual: String, verdict: String, note: String? = nil) {
        self.source = source; self.label = label
        self.predicted = predicted; self.actual = actual
        self.verdict = verdict; self.note = note
    }
}

public enum PredictionValidation {
    private static func num(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.2f", locale: Locale(identifier: "hu_HU"), v)
    }

    private static func outcome(_ h: Int?, _ a: Int?) -> String? {
        guard let h, let a else { return nil }
        return h > a ? "Hazai" : h == a ? "Döntetlen" : "Vendég"
    }

    private static func strongest(_ values: [(String, Double?)]) -> String? {
        let present = values.filter { $0.1 != nil }
        guard !present.isEmpty else { return nil }
        return present.max { ($0.1 ?? -1) < ($1.1 ?? -1) }?.0
    }

    /// A két forrás (research + shadow modell) külön sorban, saját címkével —
    /// a különböző modelleket nem keverjük össze.
    public static func checks(
        research: MatchPrediction?,
        shadow: ShadowPrediction?,
        homeGoals: Int?,
        awayGoals: Int?
    ) -> [PredictionCheck] {
        guard let actualOutcome = outcome(homeGoals, awayGoals) else { return [] }
        var rows: [PredictionCheck] = []

        if let p = research {
            let prob = p.winProbabilityPct
            if let pick = strongest([("Hazai", prob?.home),
                                     ("Döntetlen", prob?.draw),
                                     ("Vendég", prob?.away)]) {
                rows.append(PredictionCheck(
                    source: "Research modell", label: "1X2 favorit",
                    predicted: pick, actual: actualOutcome,
                    verdict: pick == actualOutcome ? "talált" : "nem talált",
                    note: "generált, nem ellenőrzött"))
            }
            if let s = p.mostLikelyScore, let sh = s.home, let sa = s.away,
               let hg = homeGoals, let ag = awayGoals {
                rows.append(PredictionCheck(
                    source: "Research modell", label: "Legvalószínűbb eredmény",
                    predicted: "\(sh)–\(sa)", actual: "\(hg)–\(ag)",
                    verdict: (sh, sa) == (hg, ag) ? "talált" : "nem talált"))
            }
            if let g = p.expectedGoals?.total, let hg = homeGoals, let ag = awayGoals {
                let actual = hg + ag
                let diff = abs(g - Double(actual))
                rows.append(PredictionCheck(
                    source: "Research modell", label: "Várható gólszám",
                    predicted: num(g), actual: "\(actual)",
                    verdict: diff <= 0.5 ? "pontos" : "eltérés \(num(diff))"))
            }
        }

        if let s = shadow {
            if let pick = strongest([("Hazai", s.home),
                                     ("Döntetlen", s.draw),
                                     ("Vendég", s.away)]) {
                rows.append(PredictionCheck(
                    source: "Shadow modell", label: "1X2 favorit",
                    predicted: pick, actual: actualOutcome,
                    verdict: pick == actualOutcome ? "talált" : "nem talált",
                    note: s.modelVersion))
            }
            if let over = s.over25, let hg = homeGoals, let ag = awayGoals {
                let predictedOver = over > 0.5
                let actualOver = (hg + ag) > 2
                rows.append(PredictionCheck(
                    source: "Shadow modell", label: "2,5 felett",
                    predicted: predictedOver ? "igen" : "nem",
                    actual: actualOver ? "igen" : "nem",
                    verdict: predictedOver == actualOver ? "talált" : "nem talált"))
            }
        }
        return rows
    }
}
