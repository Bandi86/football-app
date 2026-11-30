import Foundation

/// A megjelenített végeredmény a hozzá tartozó jelöléssel.
///
/// Hosszabbításos meccsnél a kijelzett szám a 120. perc állása, ezért nem
/// eshet vissza a rendes játékidőre: a szám és a jelzés ugyanabból az adatból
/// jön, hogy ne legyen „1 – 1, hosszabbítás után” ellentmondás.
public struct ScoreDisplay: Equatable, Sendable {
    /// A végeredmény természete. A kezdés-oszlop jelölése („FT”, „ET”,
    /// „11-ES”) ebből jön, hogy a felirat és a kijelzett szám ugyanabból
    /// az adatból származzon.
    public enum Kind: Equatable, Sendable {
        case regular
        case extraTime
        case penalties
    }

    public let home: Int
    public let away: Int
    /// `nil`, ha a rendes játékidő döntött.
    public let note: String?
    public let kind: Kind

    public init?(
        homeFt: Int?,
        awayFt: Int?,
        homeEt: Int?,
        awayEt: Int?,
        homePens: Int?,
        awayPens: Int?
    ) {
        let hasPens = homePens != nil && awayPens != nil
        if let homeEt, let awayEt {
            home = homeEt
            away = awayEt
            note = hasPens ? "büntetők után" : "hosszabbítás után"
            kind = hasPens ? .penalties : .extraTime
        } else if let homeFt, let awayFt {
            home = homeFt
            away = awayFt
            note = hasPens ? "büntetők után" : nil
            kind = hasPens ? .penalties : .regular
        } else {
            return nil
        }
    }

    public var text: String { "\(home) – \(away)" }

    /// A kezdés-oszlop jelölése a lezárt meccs eredményének természete szerint:
    /// `FT` / `ET` / `11-ES` / `MEGÍTÉLT`; `nil`, ha a meccs nem lezárt.
    ///
    /// A döntés forrása a `decided_by` (`ft`/`et`/`pens`), ha a válasz hozza;
    /// ha nem, a kijelzett `ScoreDisplay` természete dönt — így a felirat és a
    /// pontszám ugyanabból az adatból származik, és nem mondhat ellent.
    public static func finishLabel(
        status: String,
        display: ScoreDisplay?,
        decidedBy: String? = nil
    ) -> String? {
        guard status == "finished" || status == "awarded" else { return nil }
        if status == "awarded" { return "MEGÍTÉLT" }
        switch decidedBy {
        case "pens": return "11-ES"
        case "et": return "ET"
        case "ft": return "FT"
        default: break
        }
        switch display?.kind {
        case .penalties: return "11-ES"
        case .extraTime: return "ET"
        case .regular, nil: return "FT"
        }
    }

    /// VoiceOver-szöveg: a jelzés a szám mellett, ne külön elemként olvasódjon.
    public var accessibilityText: String {
        note.map { "\(text), \($0)" } ?? text
    }
}
