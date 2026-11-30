import XCTest
@testable import FootballAppCore

final class PlayerPresentationTests: XCTestCase {
    private func feed(ratings: [Double?], goals: Int, cards: Int) -> PlayerFeed {
        let apps = ratings.enumerated().map { index, rating in
            PlayerAppearance(
                matchId: UUID(), kickoffAt: Date(timeIntervalSince1970: Double(index) * 1000),
                status: "finished", competitionName: "Premier League", side: "home",
                role: "starter", rating: rating, capturedAt: Date(), sourceCode: "research"
            )
        }
        var incidents: [PlayerIncident] = []
        for _ in 0..<goals {
            incidents.append(PlayerIncident(matchId: UUID(), incidentType: "Goal",
                                            minute: 23, playerName: "Teszt Játékos",
                                            relatedPlayerName: nil, capturedAt: Date()))
        }
        for _ in 0..<cards {
            incidents.append(PlayerIncident(matchId: UUID(), incidentType: "Yellow card",
                                            minute: 55, playerName: "Teszt Játékos",
                                            relatedPlayerName: nil, capturedAt: Date()))
        }
        return PlayerFeed(
            player: PlayerDetail(id: UUID(), name: "Teszt Játékos", countryCode: "HU"),
            spells: [], appearances: apps, stats: [], incidents: incidents
        )
    }

    func testMetricsUseOnlyAvailableRatings() {
        let m = PlayerPresentation.metrics(feed(ratings: [7.0, 8.0, nil], goals: 2, cards: 1))
        XCTAssertEqual(m.first?.value, "3")
        XCTAssertEqual(m[1].value, "7,50")
        XCTAssertEqual(m[2].value, "2")
        XCTAssertEqual(m[3].value, "1")
    }

    func testMissingRatingIsDash() {
        let m = PlayerPresentation.metrics(feed(ratings: [nil], goals: 0, cards: 0))
        XCTAssertEqual(m[1].value, "–")
    }

    func testStatGroupsAverageByKey() {
        let stats = [
            PlayerStat(matchId: UUID(), statKey: "Goals", value: 2, capturedAt: Date(), sourceCode: "research"),
            PlayerStat(matchId: UUID(), statKey: "Goals", value: 1, capturedAt: Date(), sourceCode: "research"),
            PlayerStat(matchId: UUID(), statKey: "Rating", value: nil, capturedAt: Date(), sourceCode: "research")
        ]
        let groups = PlayerPresentation.statGroups(stats)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].key, "Goals")
        XCTAssertEqual(groups[0].text, "1,50")
        XCTAssertEqual(groups[0].matches, 2)
    }
}
