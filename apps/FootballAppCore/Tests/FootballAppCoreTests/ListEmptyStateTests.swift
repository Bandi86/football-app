import XCTest
@testable import FootballAppCore

final class ListEmptyStateTests: XCTestCase {
    func testEmptyStatesHaveDistinctHungarianMessages() {
        XCTAssertEqual(ListEmptyState.allCases.count, 7)
        XCTAssertEqual(ListEmptyState.matchesForDay.title, "Nincs meccs ezen a napon.")
        XCTAssertEqual(ListEmptyState.competitions.title, "Nincs verseny ezen a napon.")
        XCTAssertEqual(ListEmptyState.teams.title, "Nincs csapat a keresésnek megfelelően.")
        XCTAssertEqual(ListEmptyState.competitionStandings.title, "Ehhez a versenyhez még nincs tabella.")
        XCTAssertEqual(ListEmptyState.competitionTeams.title, "Nincs eredmény a megfigyelt ablakban.")
        XCTAssertEqual(ListEmptyState.competitionSeasons.title, "Nincs szezonadat.")
        XCTAssertEqual(ListEmptyState.teamMatches.title, "Nincs ellenőrzött meccs a megfigyelt ablakban.")
        for state in ListEmptyState.allCases {
            XCTAssertFalse(state.symbol.isEmpty)
            XCTAssertFalse(state.detail.isEmpty)
            XCTAssertEqual(state.accessibilityIdentifier, "empty.state.\(state.rawValue)")
        }
        let titles = Set(ListEmptyState.allCases.map(\.title))
        XCTAssertEqual(titles.count, 7)
    }
}
