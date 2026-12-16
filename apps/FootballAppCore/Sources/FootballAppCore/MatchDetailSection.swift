import Foundation

/// A meccsrészletező egyetlen, tesztelt szekció-leírója (S281).
///
/// A fül-sor, a görgetési horgonyok, az AX-azonosítók és az üres állapotok
/// innen olvasnak — így nem tud szétcsúszni a navigáció és a tartalom.
/// A szekciók **nem tűnnek el** adathiány miatt: ilyenkor őszinte magyar
/// magyarázat jelenik meg, nem csendes kihagyás és nem kitalált adat.
public enum MatchDetailSection: String, CaseIterable, Sendable {
    case overview
    case analysis
    case prematch
    case events
    case h2h
    case stats
    case lineups
    case shots
    case odds
    case research

    public var title: String {
        switch self {
        case .overview: return "Áttekintés"
        case .analysis: return "Elemzés"
        case .prematch: return "Pre-match"
        case .events: return "Események"
        case .h2h: return "Egymás ellen"
        case .stats: return "Statisztika"
        case .lineups: return "Felállás"
        case .shots: return "Lövések"
        case .odds: return "Odds"
        case .research: return "Research"
        }
    }

    public var symbol: String {
        switch self {
        case .overview: return "rectangle.grid.1x2"
        case .analysis: return "function"
        case .prematch: return "chart.line.uptrend.xyaxis"
        case .events: return "clock.arrow.circlepath"
        case .h2h: return "arrow.left.arrow.right"
        case .stats: return "chart.bar.xaxis"
        case .lineups: return "soccerball"
        case .shots: return "scope"
        case .odds: return "percent"
        case .research: return "sparkles"
        }
    }

    /// Rövid, tényszerű magyarázat, ha a szekció adata nincs a forrásban.
    public var emptyStateText: String {
        switch self {
        case .overview: return "A meccs alapadatai még nem érkeztek meg."
        case .analysis: return "Nincs modell-elemzés vagy piaci összevetés ehhez a meccshez."
        case .prematch: return "A meccs előtti statisztika nincs a forrásban."
        case .events: return AccessibilityLabels.timelineEmptySubtitle
        case .h2h: return "Nincs elég rögzített adat a két csapat egymás elleni meccseiről."
        case .stats: return "Nincs rögzített statisztika vagy tabella ehhez a meccshez."
        case .lineups: return "A forrás nem adott felállást vagy játékosstatisztikát."
        case .shots: return "A forrás nem adott lövésadatot."
        case .odds: return "Nincs érvényes odds vagy piaci adat a meccshez."
        case .research: return "Nincs magyar riport, forráslink, jegyzet vagy eseménylista."
        }
    }

    /// A meccs állapota a szekciók sorrendjéhez.
    public enum Phase: String, CaseIterable, Sendable {
        case upcoming
        case live
        case finished
    }

    /// A szekciók egyetlen érvényes sorrendje fázisonként (S285).
    ///
    /// Ráspont: rúgás előtt a meccs előtti kontextus vezet, rúgás után az
    /// események. A fül-sor és a görgethető tartalom is ebből a listából
    /// dolgozik, hogy a kettő ne csússzon szét. A Pre-match mindkét
    /// esetben a végén marad, mert utólag már csak háttér.
    public static func ordered(for phase: Phase) -> [MatchDetailSection] {
        switch phase {
        case .upcoming:
            return [.overview, .analysis, .prematch, .h2h, .odds, .research,
                    .events, .stats, .lineups, .shots]
        case .live, .finished:
            return [.overview, .analysis, .events, .stats, .lineups, .shots,
                    .h2h, .odds, .research, .prematch]
        }
    }

    /// A legutóbbi szekció, amelynek felső éle elérte a küszöböt (S286).
    ///
    /// A görgetés közbeni fül-kijelölés tiszta logikája: a hiányzó mérés nem
    /// számít elérhetőnek (végtelen), és ha egy sem éri el a küszöböt, az
    /// első szekció aktív. Így a viselkedés tesztelhető, a nézet csak hívja.
    public static func active(in order: [MatchDetailSection],
                              tops: [MatchDetailSection: CGFloat],
                              threshold: CGFloat = 12) -> MatchDetailSection {
        order.last { (tops[$0] ?? .infinity) <= threshold } ?? order.first ?? .overview
    }

    public func anchorID(prefix: String) -> String { "\(prefix).anchor.\(rawValue)" }
    public func controlID(prefix: String) -> String { "\(prefix).section.\(rawValue)" }
}
