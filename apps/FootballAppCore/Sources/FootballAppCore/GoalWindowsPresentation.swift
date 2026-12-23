import Foundation

/// A gólablak-kártya magyar szövegei: páros, ablak, emelés, visszaszámlálás,
/// akadálymentességi címke. Tiszta függvények az app-teszt és a nézet között.
public enum GoalWindowsPresentation {
    public static func matchTitle(_ row: GoalWindowRowDTO) -> String {
        "\(row.home) – \(row.away)"
    }

    /// Előjeles százalék: `+275%`.
    public static func liftText(_ row: GoalWindowRowDTO) -> String {
        String(format: "%+.0f%%", row.liftPct)
    }

    /// Két ISO-8601 időpont közötti magyar visszaszámlálás: `2ó 0p múlva`.
    public static func countdownText(from asOfISO: String, to kickoffISO: String) -> String {
        guard let from = parseISO(asOfISO), let to = parseISO(kickoffISO) else {
            return "időpont nincs"
        }
        let minutes = Int((to.timeIntervalSince(from) / 60).rounded())
        if minutes <= 0 { return "most" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(rest)p múlva" }
        return "\(hours)ó \(rest)p múlva"
    }

    public static func summaryText(_ response: GoalWindowsResponseDTO) -> String {
        "\(response.eligibleMatches) értékelt meccs · \(response.skippedMatches) kihagyva · \(response.hours) órás ablak"
    }

    public static func rowAccessibilityLabel(_ row: GoalWindowRowDTO, asOf: String) -> String {
        [
            matchTitle(row),
            "\(row.windowLabel) ablak",
            "\(liftText(row)) emelés",
            countdownText(from: asOf, to: row.kickoffAt),
            row.competitionName,
            "minta \(row.homeSample)/\(row.awaySample)"
        ].joined(separator: ", ")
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
