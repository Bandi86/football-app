import Foundation

/// A Jelzések nézet magyar szövegei és akadálymentességi címkéi.
public enum SignalsPresentation {
    public static func percent(_ value: Double?) -> String {
        value.map { String(format: "%.1f%%", $0) } ?? "–"
    }

    public static func odds(_ value: Double?) -> String {
        value.map { String(format: "%.2f", $0) } ?? "–"
    }

    public static func matchTitle(_ row: SignalRowDTO) -> String {
        "\(row.home) – \(row.away)"
    }

    public static func summaryText(_ response: SignalsResponseDTO) -> String {
        "\(response.facets.upcomingMatches) el nem kezdődött meccs · Top \(response.limit) · Átlag % szerint"
    }

    public static func rowAccessibilityLabel(_ row: SignalRowDTO) -> String {
        [
            "\(row.rank). \(row.title)",
            matchTitle(row),
            row.kickoffLocal,
            row.competitionName,
            "Átlag \(percent(row.avgPct))",
            "Modell \(percent(row.modelPct))",
            "Forebet \(percent(row.forebetPct))",
            "Fair piac \(percent(row.fairMarketPct))",
            "Legjobb odds \(odds(row.bestOdds))"
        ].joined(separator: ", ")
    }

    /// A dátumkulcs (`YYYY-MM-DD`) magyar olvasható alakja: `2026. december 23.`
    public static func dateTitle(_ dateKey: String) -> String {
        let parts = dateKey.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month) else { return dateKey }
        let months = ["január", "február", "március", "április", "május", "június",
                      "július", "augusztus", "szeptember", "október", "november", "december"]
        return "\(day). \(months[month - 1]) \(year)."
    }
}
