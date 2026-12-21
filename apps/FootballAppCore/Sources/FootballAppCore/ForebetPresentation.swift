import Foundation

/// A Forebet blokk megjelenítési szövegei (forrás- és állapotjelöléssel).
public enum ForebetPresentation {
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy.MM.dd. HH:mm"
        return f
    }()

    public static func marketTitle(_ key: String) -> String {
        switch key {
        case "1x2": return "1X2"
        case "score": return "Pontos eredmény"
        case "ou25": return "Over/Under 2.5"
        case "ht_1x2": return "Félidő 1X2"
        case "htft": return "Félidő/végeredmény"
        case "btts": return "Mindkét csapat szerez"
        case "double_chance": return "Kétesély"
        case "asian_handicap": return "Ázsiai hendikep"
        case "cards": return "Kártyák"
        case "corners": return "Szögletek"
        case "goalscorers": return "Gólszerzők"
        default: return key
        }
    }

    public static func sourceStamp(capturedAt: Date?) -> String {
        guard let capturedAt else { return "Forebet · rögzítés nélkül" }
        return "Forebet · rögzítve \(stampFormatter.string(from: capturedAt))"
    }

    /// Ha a predikció rögzítése a kezdés után történt, nem as-of mérésre való.
    public static func captureWarning(_ insight: ForebetInsight) -> String? {
        guard insight.predictionCapturedAfterKickoff == true else { return nil }
        return "A rögzítés a kezdés után történt — nem használható as-of mérésre."
    }

    private static func number(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    public static func marketSummary(_ market: ForebetMarket) -> String {
        var parts: [String] = []
        if let pick = market.pick, !pick.isEmpty {
            parts.append("Tipp: \(pick)")
        }
        if let split = market.probSplit, !split.isEmpty {
            parts.append(split.map(number).joined(separator: "/"))
        } else if let pct = market.probPct {
            parts.append("\(number(pct))%")
        }
        if let score = market.predictedScore, !score.isEmpty {
            parts.append("várható: \(score)")
        }
        if let coef = market.coef {
            parts.append("Forebet szorzó: \(number(coef))")
        }
        if let hit = market.hit {
            var label = hit ? "talált" : "nem talált"
            if let actual = market.actual ?? market.actualScore, !actual.isEmpty {
                label += " · \(actual)"
            }
            parts.append(label)
        }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }
}
