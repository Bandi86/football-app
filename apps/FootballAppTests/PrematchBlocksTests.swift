import XCTest
@testable import FootballAppCore
@testable import FootballApp

/// S222: a három új pre-match blokk tiszta adatlogikája. Nem rajzolunk,
/// nem hívunk hálózatot — csak a kiválasztást és a hiányjelölést ellenőrizzük.
final class PrematchBlocksTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_764_000_000)

    /// S267: a predikció-ellenőrző sor a legszűkebb részletező panel belső
    /// terébe (430 pt szöveg mínusz a kártya 2x12 pt kártya-kerete = 406 pt)
    /// is be kell hogy férjen. A régi fix oszlopokkal 518 pt volt.
    func testPredictionValidationRowFitsTheNarrowestPanel() {
        let inner = MatchListView.sidePanelTextWidth(totalWidth: 1200)
            - 2 * AppTheme.Spacing.m
        XCTAssertEqual(inner, 406)
        XCTAssertEqual(PredictionValidationBlock.minimumWidth, 374)
        XCTAssertLessThanOrEqual(PredictionValidationBlock.minimumWidth, inner,
                                 "a táblázat szélesebb a panel belső terénél")
    }

    private func lineup(
        side: String,
        id: String,
        name: String,
        rating: Double?,
        role: String,
        entity: UUID? = nil
    ) -> LineupEntry {
        LineupEntry(
            side: side,
            role: role,
            sourcePlayerId: id,
            playerEntityId: entity,
            playerName: name,
            position: nil,
            shirtNumber: nil,
            rating: rating,
            capturedAt: now
        )
    }

    func testTopPlayersAreRankedPerSideWithRoleAndEntity() {
        let homeA = UUID()
        let lineups = [
            lineup(side: "home", id: "1", name: "A", rating: 6.8, role: "starter", entity: homeA),
            lineup(side: "home", id: "2", name: "B", rating: 7.4, role: "substitute"),
            lineup(side: "away", id: "3", name: "C", rating: 7.1, role: "starter"),
        ]
        let ranked = PrematchData.rankedPlayers(lineups: lineups, playerStats: [], limit: 1)
        XCTAssertEqual(ranked.count, 2)
        XCTAssertEqual(ranked.first?.name, "B")
        XCTAssertEqual(ranked.first?.role, "substitute")
        XCTAssertEqual(ranked.first?.playerEntityId, nil)
        XCTAssertEqual(ranked.last?.name, "C")
        XCTAssertTrue(ranked.contains { $0.name == "A" } == false)
    }

    func testPlayerStatsRatingDoesNotEraseStarterRole() {
        let lineups = [lineup(side: "home", id: "1", name: "A", rating: 7.0, role: "starter")]
        let stats = [PlayerStatEntry(
            side: "home", sourcePlayerId: "1", playerEntityId: nil,
            playerName: "A", statKey: "FotMob rating", value: 7.6, capturedAt: now
        )]
        let ranked = PrematchData.rankedPlayers(lineups: lineups, playerStats: stats)
        XCTAssertEqual(ranked.count, 1)
        XCTAssertEqual(ranked[0].rating, 7.6)
        XCTAssertEqual(ranked[0].role, "starter")
    }

    func testRoleLabelsNeverClaimConfirmedStarter() {
        XCTAssertEqual(PrematchData.roleLabel("starter"), "kezdő (forrás szerint)")
        XCTAssertEqual(PrematchData.roleLabel("substitute"), "kispad (forrás szerint)")
        XCTAssertEqual(PrematchData.roleLabel(nil), "szerep nem ismert")
    }

    func testGoalsAreCountedOnlyFromRecordedGoalEvents() {
        let incidents = [
            incident(type: "goal", player: "A", minute: 20),
            incident(type: "goal", player: "A", minute: 55),
            incident(type: "yellow_card", player: "B", minute: 70),
        ]
        let goals = PrematchData.goalsByPlayer(incidents)
        XCTAssertEqual(goals["A"], 2)
        XCTAssertNil(goals["B"])
    }

    private func incident(type: String, player: String, minute: Int) -> MatchIncident {
        let json = """
        {"minute":\(minute),"incident_type":"\(type)","side":"home",
         "player_name":"\(player)","score_after_home":1,"score_after_away":0}
        """
        return try! APIDecoding.makeDecoder().decode(MatchIncident.self, from: Data(json.utf8))
    }

    func testInjuriesKeepTheirSide() throws {
        let json = """
        {"captured_at":"2026-11-28T08:00:00Z","source":"research",
         "injuries":{"home":[{"name":"A","type":"Sérülés","expected_return":"2026-12-01"}],
                     "away":[{"name":"B","type":"Eltiltás","expected_return":null}]}}
        """
        let injuries = try APIDecoding.makeDecoder().decode(
            MatchInsight.self, from: Data(json.utf8)
        ).injuries?.items ?? []
        let grouped = PrematchData.injuriesBySide(injuries)
        XCTAssertEqual(grouped.home.first?.name, "A")
        XCTAssertEqual(grouped.home.first?.side, "home")
        XCTAssertEqual(grouped.away.first?.name, "B")
        XCTAssertEqual(grouped.away.first?.side, "away")
        XCTAssertTrue(grouped.other.isEmpty)
    }
}
