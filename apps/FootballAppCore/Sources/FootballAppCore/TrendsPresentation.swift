import Foundation

/// A trend-tábla megjelenítési szövegei (magyar címkék, olvasható sor- és
/// chip-formázás). Tiszta függvények, hogy az app-teszt és a nézet ugyanazt
/// használja.
public enum TrendsPresentation {
    /// A következő meccs rövid alakja: hazai `vs`, vendég `@`.
    public static func nextMatchText(_ row: TrendRowDTO) -> String {
        "\(row.nextIsHome ? "vs" : "@") \(row.nextOpponent)"
    }

    /// Az aktuális sorozat: `3× Győzelem`.
    public static func streakText(_ row: TrendRowDTO) -> String {
        "\(row.length)× \(row.label)"
    }

    /// A minta mérete; hiányzó félidő-adatnál a `known` < `sample` látszik.
    public static func sampleText(_ row: TrendRowDTO) -> String {
        row.known < row.sample
            ? "adat \(row.known)/\(row.sample) meccs"
            : "\(row.sample) meccs"
    }

    /// UTC ISO-8601 időpont → helyi `MM. dd. HH:mm` (magyar locale).
    public static func kickoffText(from iso: String) -> String {
        guard let date = parseISO(iso) else { return "időpont nincs" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "MM. dd. HH:mm"
        return formatter.string(from: date)
    }

    /// A nyers sorozat-szimbólum chipje: W/D/L → Gy/D/V, Y/N → I/N,
    /// HT/FT `W-W` → `Gy-Gy`.
    public static func chipText(_ symbol: String) -> String {
        symbol
            .split(separator: "-", omittingEmptySubsequences: false)
            .map { chipToken(String($0)) }
            .joined(separator: "-")
    }

    private static func chipToken(_ symbol: String) -> String {
        switch symbol {
        case "W": return "Gy"
        case "D": return "D"
        case "L": return "V"
        case "Y": return "I"
        case "N": return "N"
        default: return symbol
        }
    }

    /// Egy teljes sor akadálymentességi címkéje magyarul (VoiceOver).
    public static func rowAccessibilityLabel(_ row: TrendRowDTO) -> String {
        let sequence = row.sequence.map(chipText).joined(separator: " ")
        return [
            row.teamName,
            streakText(row),
            sampleText(row),
            "következő: \(nextMatchText(row)), \(kickoffText(from: row.nextKickoffAt))",
            "\(row.competitionName)",
            "sorozat: \(sequence)"
        ].joined(separator: ", ")
    }

    /// A fejléc összegző sora.
    public static func summaryText(_ response: TrendsResponseDTO) -> String {
        "\(response.window) meccses ablak · következő \(response.days) nap · \(response.asOf)"
    }

    private static func parseISO(_ iso: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: iso) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: iso)
    }
}
