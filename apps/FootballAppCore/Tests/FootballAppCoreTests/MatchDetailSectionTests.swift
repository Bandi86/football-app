import XCTest
@testable import FootballAppCore

final class MatchDetailSectionTests: XCTestCase {
    func testEverySectionHasStableIdentityAndHungarianEmptyState() {
        XCTAssertEqual(MatchDetailSection.allCases.count, 13)
        XCTAssertEqual(MatchDetailSection.allCases.map(\.rawValue), [
            "overview", "analysis", "prematch", "events", "h2h", "stats",
            "lineups", "shots", "odds", "referee", "penalties", "corners", "research"
        ])
        for section in MatchDetailSection.allCases {
            XCTAssertFalse(section.title.isEmpty)
            XCTAssertFalse(section.symbol.isEmpty)
            XCTAssertFalse(section.emptyStateText.isEmpty)
            XCTAssertEqual(section.anchorID(prefix: "match.detail"),
                           "match.detail.anchor.\(section.rawValue)")
            XCTAssertEqual(section.controlID(prefix: "match.detail"),
                           "match.detail.section.\(section.rawValue)")
        }
        XCTAssertEqual(MatchDetailSection.events.emptyStateText,
                       AccessibilityLabels.timelineEmptySubtitle)
    }

    func testSectionIdentitiesAreUnique() {
        let anchors = Set(MatchDetailSection.allCases.map { $0.anchorID(prefix: "p") })
        let controls = Set(MatchDetailSection.allCases.map { $0.controlID(prefix: "p") })
        XCTAssertEqual(anchors.count, MatchDetailSection.allCases.count)
        XCTAssertEqual(controls.count, MatchDetailSection.allCases.count)
    }

    func testSpecialistSectionsUseClearHungarianLabels() {
        XCTAssertEqual(MatchDetailSection.referee.title, "Bíró")
        XCTAssertEqual(MatchDetailSection.penalties.title, "Büntetők")
        XCTAssertEqual(MatchDetailSection.corners.title, "Szögletek")
        XCTAssertEqual(MatchDetailSection.analysis.title, "Modell és piac")
        XCTAssertEqual(MatchDetailSection.prematch.title, "Meccs előtt")
    }

    // MARK: - Sorrend (S285)

    func testEveryPhaseListsEverySectionExactlyOnce() {
        for phase in MatchDetailSection.Phase.allCases {
            let order = MatchDetailSection.ordered(for: phase)
            XCTAssertEqual(order.count, MatchDetailSection.allCases.count, "\(phase)")
            XCTAssertEqual(Set(order), Set(MatchDetailSection.allCases), "\(phase)")
        }
    }

    func testUpcomingLeadsWithPrematchContext() {
        let order = MatchDetailSection.ordered(for: .upcoming)
        XCTAssertEqual(Array(order.prefix(5)), [.overview, .prematch, .analysis, .odds, .h2h])
        XCTAssertEqual(order.last, .research)
    }

    func testAfterKickoffLeadsWithEventsAndPrematchIsLast() {
        for phase in [MatchDetailSection.Phase.live, .finished] {
            let order = MatchDetailSection.ordered(for: phase)
            XCTAssertEqual(Array(order.prefix(4)), [.overview, .events, .stats, .shots], "\(phase)")
            XCTAssertEqual(order.last, .prematch, "\(phase)")
        }
    }

    func testLiveAndFinishedShareTheSameOrder() {
        XCTAssertEqual(MatchDetailSection.ordered(for: .live),
                       MatchDetailSection.ordered(for: .finished))
        XCTAssertNotEqual(MatchDetailSection.ordered(for: .live),
                          MatchDetailSection.ordered(for: .upcoming))
    }

    func testAvailableSectionsKeepPhaseOrderAndAlwaysKeepOverview() {
        let available: Set<MatchDetailSection> = [.stats, .corners, .analysis]
        XCTAssertEqual(
            MatchDetailSection.ordered(for: .upcoming, available: available),
            [.overview, .analysis, .stats, .corners]
        )
        XCTAssertEqual(
            MatchDetailSection.ordered(for: .finished, available: [.corners]),
            [.overview, .corners]
        )
    }

    // MARK: - Aktív szekció görgetésnél (S286)

    func testNoMeasurementKeepsTheFirstSection() {
        XCTAssertEqual(MatchDetailSection.active(in: MatchDetailSection.ordered(for: .finished), tops: [:]), .overview)
    }

    func testLastSectionPastTheThresholdWins() {
        let order = MatchDetailSection.ordered(for: .finished)
        let tops: [MatchDetailSection: CGFloat] = [
            .overview: -400, .events: -120, .stats: 8, .lineups: 200,
        ]
        XCTAssertEqual(MatchDetailSection.active(in: order, tops: tops), .stats)
    }

    func testMissingMeasurementDoesNotWin() {
        let order = MatchDetailSection.ordered(for: .finished)
        let tops: [MatchDetailSection: CGFloat] = [.overview: -50, .stats: 300]
        XCTAssertEqual(MatchDetailSection.active(in: order, tops: tops), .overview)
    }

    func testThresholdIsInclusive() {
        let order = MatchDetailSection.ordered(for: .finished)
        XCTAssertEqual(MatchDetailSection.active(in: order, tops: [.events: 12]), .events)
        XCTAssertEqual(MatchDetailSection.active(in: order, tops: [.events: 12.5]), .overview)
    }
}
