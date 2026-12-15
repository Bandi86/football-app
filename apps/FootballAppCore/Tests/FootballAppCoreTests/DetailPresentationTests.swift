import XCTest
@testable import FootballAppCore

final class DetailPresentationTests: XCTestCase {
    private func seasonStat(
        matches: Int? = nil, wins: Int? = nil, draws: Int? = nil, losses: Int? = nil,
        gf: Int? = nil, ga: Int? = nil, position: Int? = nil, rank: String? = nil,
        points: Int? = nil, cleanSheets: Int? = nil, assists: Int? = nil,
        possession: Double? = nil, rating: Double? = nil, goalsPerGame: Double? = nil
    ) -> InsightSeasonStat {
        InsightSeasonStat(
            matches: matches, wins: wins, draws: draws, losses: losses,
            goalsFor: gf, goalsAgainst: ga, goalsPerGame: goalsPerGame,
            goalsConcededPerGame: nil, position: position, rankLabel: rank, group: nil, source: nil,
            goalDifference: nil, points: points, cleanSheets: cleanSheets, assists: assists,
            possessionPct: possession, averageRating: rating)
    }

    func testSeasonRowsOnlyShowFieldsWithDataAndUseDashForMissingSide() {
        let home = seasonStat(matches: 12, gf: 24, ga: 11, rank: "3/20", cleanSheets: 4)
        let away = seasonStat(matches: 12, gf: 17, ga: 19, rank: "8/20")
        let rows = DetailPresentation.seasonRows(home: home, away: away)
        XCTAssertEqual(rows.first?.label, "Helyezés")
        XCTAssertEqual(rows.first?.home, "3/20")
        let clean = rows.first { $0.label == "Clean sheet" }
        XCTAssertEqual(clean?.home, "4")
        XCTAssertEqual(clean?.away, "–")
        XCTAssertFalse(rows.contains { $0.label == "Assziszt" })
    }

    func testSeasonRowsAreEmptyWithoutData() {
        XCTAssertTrue(DetailPresentation.seasonRows(home: nil, away: nil).isEmpty)
    }

    func testH2HMetricsCarryCoverageAndHideUnknownStats() {
        let summary = H2HSummary(
            matches: 5, withStats: 2, totalGoals: 13, bttsPct: 60,
            over25Pct: nil as Double?, cornersAvg: 9.8, cardsAvg: 4.8,
            cornersMatches: 2, cardsMatches: 2)
        let rows = DetailPresentation.h2hMetrics(summary)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0].value, "13")
        XCTAssertEqual(rows[0].coverage, "5 meccs")
        XCTAssertEqual(rows[1].value, "60%")
        XCTAssertTrue(rows[2].coverage.contains("2/5"))
        XCTAssertFalse(rows.contains { $0.label == "2,5 felett" })
    }

    func testPrematchRowsGroupMetricsAndUseCoverage() {
        func stats(matches: Int, with: Int, xg: Double?, xgMatches: Int) -> PrematchStats {
            PrematchStats(
                matches: matches, withStats: with,
                xgMatches: xgMatches, shotsMatches: 4, cornersMatches: 3,
                cardsMatches: 2, foulsMatches: 1,
                goalsFor: 7, goalsAgainst: 6,
                goalsForAvg: 1.4, goalsAgainstAvg: 1.2, xgFor: xg, xgAgainst: nil as Double?,
                xgForAvg: xg, xgAgainstAvg: nil as Double?, shotsForAvg: 12, shotsAgainstAvg: nil as Double?,
                shotsOnTargetForAvg: nil as Double?, cornersForAvg: 5, cornersAgainstAvg: nil as Double?,
                yellowForAvg: 2, yellowAgainstAvg: nil as Double?, redForAvg: nil as Double?, foulsForAvg: nil as Double?,
                bttsPct: 60, over25Pct: nil as Double?, cleanSheetPct: nil as Double?)
        }
        let rows = DetailPresentation.prematchRows(
            home: stats(matches: 5, with: 5, xg: 8.4, xgMatches: 5),
            away: stats(matches: 5, with: 3, xg: nil, xgMatches: 0))
        XCTAssertEqual(rows.first?.group, "Gólok")
        XCTAssertTrue(rows.contains { $0.label == "Szöglet / meccs" && $0.home == "5,00" })
        let xg = rows.first { $0.label == "Összes xG" }
        XCTAssertEqual(xg?.home, "8,40")
        XCTAssertEqual(xg?.away, "–")
        XCTAssertTrue(xg?.coverage.contains("5/5") == true)
        // A szöglet coverage-e a saját meccsszámából jön, nem a with_stats-ból.
        let corners = rows.first { $0.label == "Szöglet / meccs" }
        XCTAssertEqual(corners?.coverage, "3/5 meccs")
        XCTAssertTrue(Set(rows.map { $0.group }).contains("Támadás"))
        XCTAssertTrue(DetailPresentation.prematchRows(home: nil, away: nil).isEmpty)
    }

    func testPrematchMissingXgIsDashNotZero() {
        let stats = PrematchStats(
            matches: 5, withStats: 5, xgMatches: 0, shotsMatches: 5,
            goalsFor: 4, goalsAgainst: 3, goalsForAvg: 0.8, goalsAgainstAvg: 0.6,
            shotsForAvg: 11, shotsAgainstAvg: 9)
        let rows = DetailPresentation.prematchRows(home: stats, away: stats)
        // Ha egyik oldalon sincs xG, a sor el sem jelenik — nem 0,00 és nem „–”.
        XCTAssertNil(rows.first { $0.label == "xG / meccs" })
        XCTAssertNil(rows.first { $0.label == "Összes xG" })
        XCTAssertEqual(rows.first { $0.label == "Lövés / meccs" }?.home, "11,00")
        XCTAssertEqual(rows.first { $0.label == "Lövés / meccs" }?.coverage, "5/5 meccs")
    }

    func testDateOnlyKickoffNeverShowsAFakeTime() {
        let kickoff = ISO8601DateFormatter().date(from: "2026-11-17T12:00:00Z")!
        let dateOnly = DetailPresentation.kickoffDisplay(
            precision: "date_only", kickoffAt: kickoff,
            timeZone: TimeZone(identifier: "Europe/Budapest")!)
        XCTAssertEqual(dateOnly.primary, "–:–")
        XCTAssertEqual(dateOnly.secondary, "időpont egyeztetés alatt")
        XCTAssertFalse(dateOnly.isExact)
        XCTAssertTrue(dateOnly.dateText.contains("2026"))
        // A láblécben sem jelenhet meg hamis óra, de a dátum igen.
        XCTAssertEqual(dateOnly.fullText, dateOnly.dateText)
        XCTAssertFalse(dateOnly.fullText.contains(":"))
        XCTAssertTrue(dateOnly.gridText.contains(dateOnly.dateText))
        XCTAssertFalse(dateOnly.gridText.contains(":"))

        let exact = DetailPresentation.kickoffDisplay(
            precision: "exact", kickoffAt: kickoff,
            timeZone: TimeZone(identifier: "Europe/Budapest")!)
        XCTAssertEqual(exact.primary, "13:00")
        XCTAssertTrue(exact.isExact)
        XCTAssertTrue(exact.secondary.contains("2026"))
        XCTAssertTrue(exact.fullText.contains("13:00"))
        XCTAssertEqual(exact.gridText, exact.fullText)
        XCTAssertNil(dateOnly.zoneLabel, "dátum mellett nincs óra, nincs időzóna-felirat")
    }

    /// A napfejléc Budapest-napot mutat, a kezdési idő a gép helyi ideje:
    /// a hero/adatlap ezért kiírja, melyik időzóna szerinti az óra.
    func testKickoffTimeNamesItsDisplayTimeZone() {
        let instant = ISO8601DateFormatter().date(from: "2026-11-17T12:00:00Z")!
        let budapest = DetailPresentation.kickoffDisplay(
            precision: "exact", kickoffAt: instant,
            timeZone: TimeZone(identifier: "Europe/Budapest")!)
        XCTAssertEqual(budapest.primary, "13:00")
        XCTAssertEqual(budapest.zoneLabel, "Budapest idő")
        XCTAssertTrue(budapest.fullText.contains("Budapest idő"))
        XCTAssertEqual(budapest.gridText, budapest.fullText)

        let losAngeles = DetailPresentation.kickoffDisplay(
            precision: "exact", kickoffAt: instant,
            timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        XCTAssertEqual(losAngeles.primary, "04:00")
        XCTAssertEqual(losAngeles.zoneLabel, "helyi idő (America/Los_Angeles)")
        XCTAssertTrue(losAngeles.fullText.contains("04:00"))
        XCTAssertTrue(losAngeles.fullText.contains("America/Los_Angeles"))
        // Nem budapesti zóna sem örökölheti a Budapest-feliratot.
        XCTAssertFalse(losAngeles.fullText.contains("Budapest"))
    }

    func testH2HMetricsWithoutSummaryAreEmpty() {
        XCTAssertTrue(DetailPresentation.h2hMetrics(nil).isEmpty)
    }

    func testSourceLabelsAreReadableAndUnknownStaysRaw() {
        XCTAssertEqual(DetailPresentation.sourceLabel("fotmob"), "FotMob")
        XCTAssertEqual(DetailPresentation.sourceLabel("fotmob_table"), "FotMob tabella")
        XCTAssertEqual(DetailPresentation.sourceLabel("valami_uj"), "valami_uj")
        XCTAssertNil(DetailPresentation.sourceLabel("   "))
    }

    /// S279: a nyers esemény-leírás magyarul jelenik meg, az ismeretlen
    /// forrás-szöveg pedig változatlan marad.
    func testIncidentDetailTextTranslatesKnownSourceStrings() {
        XCTAssertEqual(DetailPresentation.incidentDetailText("Goal"), "Gól")
        XCTAssertEqual(DetailPresentation.incidentDetailText("Own Goal"), "Öngól")
        XCTAssertEqual(DetailPresentation.incidentDetailText("Yellow Card"), "Sárga lap")
        XCTAssertEqual(DetailPresentation.incidentDetailText("yellow card"), "Sárga lap")
        XCTAssertEqual(DetailPresentation.incidentDetailText("Red card"), "Piros lap")
        XCTAssertEqual(DetailPresentation.incidentDetailText("Substitution"), "Csere")
        XCTAssertEqual(DetailPresentation.incidentDetailText("Penalty - Missed"), "Kihagyott büntető")
        XCTAssertEqual(DetailPresentation.incidentDetailText("valami uj"), "valami uj")
        XCTAssertNil(DetailPresentation.incidentDetailText("  "))
        XCTAssertNil(DetailPresentation.incidentDetailText(nil))
    }

    /// Törölt meccs góllal: a részletező nem mutathat érvényes pontszámot.
    func testVoidResultStatusesAreNotFinal() {
        XCTAssertTrue(DetailPresentation.resultIsFinal(status: "finished"))
        XCTAssertTrue(DetailPresentation.resultIsFinal(status: "awarded"))
        for status in ["scheduled", "confirmed", "live", "halftime",
                       "postponed", "canceled", "abandoned"] {
            XCTAssertFalse(DetailPresentation.resultIsFinal(status: status), status)
        }
    }

    func testVoidResultNoteExplainsTheStatus() {
        XCTAssertEqual(DetailPresentation.voidResultNote(status: "canceled"),
                       "Törölt meccs — a rögzített gólszám nem érvényes eredmény.")
        XCTAssertEqual(DetailPresentation.voidResultNote(status: "postponed"),
                       "Elhalasztott meccs — a rögzített gólszám nem érvényes eredmény.")
        XCTAssertEqual(DetailPresentation.voidResultNote(status: "abandoned"),
                       "Félbeszakadt meccs — a rögzített gólszám nem érvényes eredmény.")
        for status in ["finished", "awarded", "live", "halftime", "scheduled", "confirmed"] {
            XCTAssertNil(DetailPresentation.voidResultNote(status: status), status)
        }
    }
}
