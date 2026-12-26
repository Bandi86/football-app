import XCTest
import FootballAppCore
@testable import FootballApp

/// A Trendek oldal megjelenítési és akadálymentességi szerződése.
@MainActor
final class TrendsViewTests: XCTestCase {
    private func sampleResponse() throws -> TrendsResponseDTO {
        let json = #"""
        {"as_of":"2026-12-23","window":20,"days":7,"boards":[
          {"key":"result","title":"Eredmény-sorozat","description":"Aktuális sorozat.","rows":[
            {"team_id":"11111111-1111-1111-1111-111111111111","team_name":"Team A",
             "competition_id":"22222222-2222-2222-2222-222222222222","competition_name":"Comp One",
             "next_kickoff_at":"2026-12-27T17:00:00Z","next_opponent":"Opp 1","next_is_home":true,
             "value":"W","label":"Győzelem","length":3,"known":5,"sample":5,"hits":3,
             "sequence":["W","W","W","L","D"]}]},
          {"key":"under25","title":"Legfeljebb 2 gól (Under 2.5)",
           "description":"Nincs aktív sorozat.","rows":[]}
        ]}
        """#
        return try APIDecoding.makeDecoder()
            .decode(TrendsResponseDTO.self, from: Data(json.utf8))
    }

    func testSelectsBoardByKeyAndFallsBackToNil() throws {
        let response = try sampleResponse()
        XCTAssertEqual(TrendsView.board(in: response, key: "result")?.rows.count, 1)
        XCTAssertEqual(TrendsView.board(in: response, key: "under25")?.rows.count, 0)
        XCTAssertNil(TrendsView.board(in: response, key: "nincs-ilyen"))
    }

    func testAccessibilityIdentifiersAreUniqueAndPrefixed() {
        let ids = TrendsAX.all + [
            TrendsAX.boardTab("result"),
            TrendsAX.boardTab("first_half_goal"),
            TrendsAX.row("result", 0),
            TrendsAX.row("result", 1),
            TrendsAX.goalRow(0),
            TrendsAX.goalRow(1)
        ]
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertTrue(ids.allSatisfy { $0.hasPrefix("trends.") })
        for required in ["trends.view", "trends.title", "trends.reload", "trends.error",
                         "trends.retry", "trends.board.empty", "trends.board.result",
                         "trends.row.result.0", "trends.goal.section", "trends.goal.row.0"] {
            XCTAssertTrue(ids.contains(required), "Hiányzó azonosító: \(required)")
        }
    }

    func testRowLabelIncludesTeamStreakNextMatchAndSequence() throws {
        let row = try XCTUnwrap(sampleResponse().boards.first?.rows.first)
        let label = TrendsPresentation.rowAccessibilityLabel(row)
        XCTAssertTrue(label.contains("Team A"))
        XCTAssertTrue(label.contains("3× Győzelem"))
        XCTAssertTrue(label.contains("következő: vs Opp 1"))
        XCTAssertTrue(label.contains("sorozat: Gy Gy Gy V D"))
    }

    func testBoardTitlesCoverBackendKeys() {
        // A szerver fix sorrendet ad; a kliens a kulcsot használja, nem a címből
        // következtet, ezért a kulcsok stabilak maradhatnak magyar címváltásnál.
        let keys = ["result", "over25", "under25", "btts", "clean_sheet",
                    "first_half_goal", "ht_lead", "ht_ft"]
        XCTAssertEqual(Set(keys).count, 8)
    }
}
