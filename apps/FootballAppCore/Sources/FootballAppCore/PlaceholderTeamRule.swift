import Foundation

/// Forrásoldali helyettesítő csapatnevek felismerése.
///
/// A `date_only` playoff-párok forrása néha nem közli a valódi csapatokat,
/// hanem rangsort („4th ranked") vagy `TBD` jelölést használ. Ezek nem
/// csapatnevek: a kliensnek jelzést kell mutatnia, nem úgy kell olvasnia
/// őket, mintha eldőlt pár lennének. A DTO nem hordoz külön flaget,
/// ezért a felismerés a név alapján történik — szándékosan szűk mintákkal,
/// hogy valódi csapatneveket ne jelöljünk hibásan.
public enum PlaceholderTeamRule {
    /// Felhasználó felé mutatott jelzés, ha a pár még nem dőlt el.
    public static let note = "pár még eldőltlen"

    private static let patterns = [
        #"^\d+(st|nd|rd|th)?\s+ranked$"#,
        #"^tbd\b"#,
        #"^to be determined\b"#
    ]

    /// Egyetlen csapatnév helyettesítő-e.
    public static func isPlaceholder(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return patterns.contains { pattern in
            trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// Jelzés, ha a hazai vagy a vendég név helyettesítő; egyébként `nil`.
    public static func note(home: String, away: String) -> String? {
        isPlaceholder(home) || isPlaceholder(away) ? note : nil
    }
}
