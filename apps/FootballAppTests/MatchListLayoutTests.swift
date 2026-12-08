import XCTest
@testable import FootballApp

/// S213: a bal oszlop szélessége pontosan a kártya tartalmi minimumából jön.
/// Ezek a számok a valódi fix oszlopok összegei, nem tetszőleges százalékok.
final class MatchListLayoutTests: XCTestCase {
    func testCardMinimumIsDerivedFromRealColumnWidths() {
        XCTAssertEqual(MatchItemRow.kickoffWidth, 76)
        XCTAssertEqual(MatchItemRow.teamMinWidth, 190)
        XCTAssertEqual(MatchItemRow.scoreMinWidth, 56)
        XCTAssertEqual(MatchItemRow.oddsWidth, 180)
        XCTAssertEqual(MatchItemRow.minimumContentWidth, 574)
    }

    func testWideWindowGivesTheListExactlyTheNeededWidth() {
        let columns = MatchListView.columnWidths(totalWidth: 1440)
        XCTAssertTrue(columns.twoColumns)
        XCTAssertEqual(columns.list, 574)
        XCTAssertEqual(columns.side, 754)
        XCTAssertEqual(columns.list + columns.side
                       + MatchListView.columnSpacing
                       + 2 * MatchListView.listHorizontalPadding, 1440)
    }

    /// S264: 1200 pt-on a 0,5-ös felső korlát 552 pt-ra szorította a listát,
    /// ami 22 pt-tal kevesebb a kártya tartalmi minimumánál — a sor kilógott
    /// és a lista balra csúszott. A minimum mostantól elsőbbséget élvez.
    func testNarrowWideEnoughWindowNeverDropsBelowTheCardMinimum() {
        let columns = MatchListView.columnWidths(totalWidth: 1200)
        XCTAssertEqual(columns.list, 574)
        XCTAssertEqual(columns.side, 514)
    }

    /// Bármely kétoszlopos szélességen a lista-oszlop eléri a kártya minimumát,
    /// és a két oszlop együtt pontosan kitölti a rendelkezésre álló helyet.
    func testEveryTwoColumnWidthKeepsTheCardFit() {
        for total in stride(from: 1200.0, through: 1600.0, by: 1.0) {
            let columns = MatchListView.columnWidths(totalWidth: total)
            XCTAssertGreaterThanOrEqual(columns.list, MatchItemRow.minimumContentWidth,
                                        "túl keskeny lista \(total) pt-nál")
            XCTAssertEqual(columns.list + columns.side
                           + MatchListView.columnSpacing
                           + 2 * MatchListView.listHorizontalPadding, total)
        }
    }

    // S267: a beágyazott részletező panel belső szöveg-szélessége. A blokkok
    // fix oszlopai ehhez mérhetők; 1200 pt-on 514 pt panel = 430 pt szöveg.
    func testSidePanelTextWidthFollowsTheColumnMath() {
        XCTAssertEqual(MatchListView.sidePanelTextWidth(totalWidth: 1200), 430)
        XCTAssertEqual(MatchListView.sidePanelTextWidth(totalWidth: 1284), 514)
        XCTAssertEqual(MatchListView.sidePanelTextWidth(totalWidth: 1600), 830)
        // Egyoszlopos (keskeny) elrendezésben nincs panel — a részletező sheet.
        XCTAssertEqual(MatchListView.sidePanelTextWidth(totalWidth: 1_100), 0)
    }

    /// A hero forma+odds sora a legszűkebb panelbe is be kell hogy férjen.
    /// A régi fix 32/44 pt-os cellákkal 552 pt volt a sor minimuma (122 pt-tal
    /// több a 430 pt-os helynél) — a jobb oldali forma-oszlop levágódott.
    func testHeroFormStripFitsTheNarrowestSidePanel() {
        let narrowest = MatchListView.sidePanelTextWidth(totalWidth: 1200)
        XCTAssertEqual(HeroFormOddsStrip.minimumWidth, 412)
        XCTAssertLessThanOrEqual(HeroFormOddsStrip.minimumWidth, narrowest)
    }

    func testAtBreakEvenBothColumnsExactlyFit() {
        let columns = MatchListView.columnWidths(totalWidth: 1284)
        XCTAssertEqual(columns.list, 574)
        XCTAssertEqual(columns.side, 598)
    }

    /// S265: 670 pt alatt a 48 pt-os oldalkeret + a kártya minimuma már nem fér
    /// el egy ablakban — ilyenkor a keret 24 pt-ra szűkül (640 pt-os ablakban a
    /// kártya kilógott a listából).
    func testNarrowWindowUsesTheTighterPagePadding() {
        XCTAssertEqual(MatchListView.listPadding(totalWidth: 640), 24)
        XCTAssertEqual(MatchListView.listPadding(totalWidth: 669), 24)
        XCTAssertEqual(MatchListView.listPadding(totalWidth: 670), 48)
        XCTAssertEqual(MatchListView.listPadding(totalWidth: 900), 48)
    }

    /// A szűkített kerettel a kártya minden 640–1200 pt-os szélességen eléri a
    /// tartalmi minimumát, és a lista kitölti a rendelkezésre álló helyet.
    func testEveryNarrowWidthKeepsTheCardFit() {
        for total in stride(from: 640.0, through: 1200.0, by: 1.0) {
            let padding = MatchListView.listPadding(totalWidth: total)
            let columns = MatchListView.columnWidths(totalWidth: total, padding: padding)
            XCTAssertGreaterThanOrEqual(columns.list, MatchItemRow.minimumContentWidth,
                                        "túl keskeny lista \(total) pt-nál")
            if !columns.twoColumns {
                XCTAssertEqual(columns.list, total - 2 * padding)
            }
        }
    }

    func testSmallWindowUsesOneFullWidthColumn() {
        let columns = MatchListView.columnWidths(totalWidth: 900)
        XCTAssertFalse(columns.twoColumns)
        XCTAssertEqual(columns.list, 804)
        XCTAssertEqual(columns.side, 0)
    }
}
