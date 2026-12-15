import Foundation

/// Üres lista-állapotok közös, magyar szövegei (S283).
/// A nézetek nem szórják szét a szöveget, és nem használnak egymásénak
/// nem megfelelő üzenetet (pl. „Nincs meccs” a Csapatok oldalon).
public enum ListEmptyState: String, CaseIterable, Sendable {
    case matchesForDay
    case competitions
    case teams
    case competitionStandings
    case competitionTeams
    case competitionSeasons
    case teamMatches

    public var symbol: String {
        switch self {
        case .matchesForDay: return "calendar"
        case .competitions: return "trophy"
        case .teams: return "person.3"
        case .competitionStandings: return "tablecells"
        case .competitionTeams: return "person.3"
        case .competitionSeasons: return "calendar"
        case .teamMatches: return "calendar.badge.exclamationmark"
        }
    }

    public var title: String {
        switch self {
        case .matchesForDay: return "Nincs meccs ezen a napon."
        case .competitions: return "Nincs verseny ezen a napon."
        case .teams: return "Nincs csapat a keresésnek megfelelően."
        case .competitionStandings: return "Ehhez a versenyhez még nincs tabella."
        case .competitionTeams: return "Nincs eredmény a megfigyelt ablakban."
        case .competitionSeasons: return "Nincs szezonadat."
        case .teamMatches: return "Nincs ellenőrzött meccs a megfigyelt ablakban."
        }
    }

    public var detail: String {
        switch self {
        case .matchesForDay: return "Próbálj másik napot, vagy frissítsd az adatot."
        case .competitions: return "A nap ellenőrzött versenyei itt jelennek meg."
        case .teams: return "Más keresőszóval vagy frissítéssel próbálkozz."
        case .competitionStandings: return "A tabella akkor jelenik meg, ha a forrás adja."
        case .competitionTeams: return "A mérleg nem számolható lejátszott meccsek nélkül."
        case .competitionSeasons: return "A szezonok a verseny adatlapjáról töltenek be."
        case .teamMatches: return "A megfigyelt időablakban nincs publikált meccs ehhez a csapathoz."
        }
    }

    public var accessibilityIdentifier: String { "empty.state.\(rawValue)" }
}
