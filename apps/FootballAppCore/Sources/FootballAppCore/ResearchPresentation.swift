import Foundation

/// S237: a research-blokk tiszta, tesztelhető magyar formázója.
/// A nézet csak ezt hívja: itt nincs szín és SwiftUI, csak szöveg.
/// A hiány mindenhol „–", sosem kitalált 0 vagy hamis dátum.
public enum ResearchPresentation {
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy. MM. dd. HH:mm"
        return f
    }()

    /// „Research · forrás · rögzítve …" — a generált tartalom jelzése külön kártyán.
    public static func stamp(source: String?, capturedAt: Date) -> String {
        let name = DetailPresentation.sourceLabel(source) ?? "ismeretlen forrás"
        let prefix = name.caseInsensitiveCompare("research") == .orderedSame
            ? "Research" : "Research · \(name)"
        return "\(prefix) · rögzítve \(stampFormatter.string(from: capturedAt))"
    }

    /// Egy tabella-pillanatkép sora: helyezés, pont, meccs, gólkülönbség.
    public static func standingRow(_ s: InsightStanding?) -> String {
        guard let s else { return "–" }
        var parts: [String] = []
        if let p = s.position { parts.append("\(p).") }
        if let t = s.team, !t.isEmpty { parts.append(t) }
        if let pts = s.points { parts.append("\(pts) pont") }
        if let played = s.played { parts.append("\(played) m") }
        if let gd = s.goalDifference { parts.append(gd >= 0 ? "+\(gd)" : "\(gd)") }
        if let record = s.record, !record.isEmpty { parts.append(record) }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    /// A tabella-pillanatkép forrása; ismeretlen forrás sem tűnik el csendben.
    public static func standingSource(_ s: StandingPair?) -> String? {
        guard let s else { return nil }
        return DetailPresentation.sourceLabel(s.source).map { "forrás: \($0)" }
    }

    /// H2H-streak két számlálója; a hiányzó számláló nem jelenik meg nullaként.
    public static func streak(_ s: H2HStreak?) -> String {
        guard let s else { return "nincs rögzített streak" }
        var parts: [String] = []
        if let n = s.noWin { parts.append("győzelem nélkül: \(n)") }
        if let n = s.noCleanSheet { parts.append("clean sheet nélkül: \(n)") }
        return parts.isEmpty ? "nincs rögzített streak" : parts.joined(separator: " · ")
    }

    /// A szurfolói voksok rövid összefoglalója kérdésenként.
    public static func pollLine(_ q: FanPollQuestion) -> String {
        let question = q.question?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fact = q.fact?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (question?.isEmpty == false ? question : nil, fact?.isEmpty == false ? fact : nil) {
        case (let a?, let b?): return "\(a): \(b)"
        case (let a?, nil): return a
        case (nil, let b?): return b
        default: return "–"
        }
    }

    /// „N piac · forrás · rögzítve …" — a nyers piacszótár nem kerül ki a képernyőre.
    public static func marketSummary(_ markets: InsightOdds?) -> String {
        guard let markets, let raw = markets.marketsRaw, !raw.isEmpty else {
            return "nincs rögzített piac"
        }
        let source = DetailPresentation.sourceLabel(markets.marketsSource) ?? "forrás nem megadott"
        var text = "\(raw.count) piac · \(source)"
        if let at = markets.observedAt {
            text += " · \(stampFormatter.string(from: at))"
        }
        return text
    }

    /// Helyszín: név, város, ország, kapacitás, borítás — csak a megadottak.
    public static func venueText(_ v: InsightVenue?) -> String {
        guard let v else { return "–" }
        var parts: [String] = []
        if let n = v.name, !n.isEmpty { parts.append(n) }
        if let c = v.city, !c.isEmpty { parts.append(c) }
        if let co = v.country, !co.isEmpty { parts.append(co) }
        if let cap = v.capacity { parts.append("\(cap) férőhely") }
        if let s = v.surface, !s.isEmpty { parts.append(s) }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }
}
