import XCTest
import FootballAppCore
@testable import FootballApp

final class MatchCardModelTests: XCTestCase {
    private func decode(_ json: String) throws -> [DayMatch] {
        let data = json.data(using: .utf8)!
        return try APIDecoding.makeDecoder().decode(DayResponse.self, from: data).matches
    }

    private var budapest: TimeZone { TimeZone(identifier: "Europe/Budapest")! }

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let components = DateComponents(year: year, month: month, day: day,
                                        hour: hour, minute: minute)
        return calendar.date(from: components)!
    }

    /// S134: a research élő perce (`status.minute`) az API-n át a kártyáig jut,
    /// és felülírja a kezdésből számolt becslést.
    func testResearchMinuteReachesCardAndOverridesEstimate() throws {
        let kickoff = ISO8601DateFormatter().string(
            from: Date().addingTimeInterval(-20 * 60))
        let matches = try decode("""
        {"date":"2026-11-24","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000301","kickoff_at":"\(kickoff)",
           "status":"live","home":"Algeria U17","away":"Montenegro U17",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[],
           "minute":87,
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"U17-es VB",
           "country_code":null,"country_name":null,"tier":0,"priority":30}
        ]}
        """)
        XCTAssertEqual(matches[0].minute, 87)
        let card = MatchCardModel.from(matches[0])
        XCTAssertTrue(card.isLive)
        XCTAssertEqual(card.minuteText, "87'")
        XCTAssertEqual(card.livePhaseText, "2. félidő · 87'")
    }

    /// Régi válasz: nincs `minute` mező → a kártya a kezdésből becsül.
    func testMissingMinuteFallsBackToKickoffEstimate() throws {
        let kickoff = ISO8601DateFormatter().string(
            from: Date().addingTimeInterval(-20 * 60))
        let matches = try decode("""
        {"date":"2026-11-24","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000302","kickoff_at":"\(kickoff)",
           "status":"live","home":"A","away":"B",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"Teszt",
           "country_code":null,"country_name":null,"tier":0,"priority":30}
        ]}
        """)
        XCTAssertNil(matches[0].minute)
        XCTAssertEqual(MatchCardModel.from(matches[0]).livePhaseText, "1. félidő · 20'")
    }

    /// Regresszió: a lefújás után befagyott research-perc (17') nem írhatja
    /// felül a kezdésből számolt játékidőt — 2 óra után nem „1. félidő · 17'”.
    func testStaleMinuteIgnoredAfterLiveWindow() {
        let card = makeCard(status: "live",
                            kickoffAt: Date().addingTimeInterval(-160 * 60),
                            minute: 17)
        XCTAssertNil(card.minuteText)
        XCTAssertNil(card.livePhaseText)
    }

    /// A 150 perces live-ablak és a 3 órás open_past közötti elavult `live`
    /// sornak a „Lejárt, nyitott” szűrőben kell megjelennie.
    func testStaleLiveIsOpenPastAfterLiveWindow() {
        let kickoff = Date().addingTimeInterval(-160 * 60)
        let card = makeCard(status: "live", kickoffAt: kickoff, minute: nil)
        XCTAssertFalse(card.isLive)
        XCTAssertTrue(MatchCardModel.isOpenPast(status: "live", kickoffAt: kickoff, now: Date()))
    }

    // MARK: - Kezdés formázása

    func testKickoffFormattingIsHungarianDayAndTime() {
        let kickoff = utcDate(2026, 11, 20, 17, 0)
        XCTAssertEqual(MatchCardModel.dayLabel(for: kickoff, timeZone: budapest), "nov. 20.")
        XCTAssertEqual(MatchCardModel.timeLabel(for: kickoff, timeZone: budapest), "18:00")
    }

    func testTimeLabelIsZeroPadded() {
        let kickoff = utcDate(2026, 1, 5, 8, 5)
        XCTAssertEqual(MatchCardModel.timeLabel(for: kickoff, timeZone: budapest), "09:05")
        XCTAssertEqual(MatchCardModel.dayLabel(for: kickoff, timeZone: budapest), "jan. 5.")
    }

    func testCardCarriesDisplayableKickoff() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000201","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"scheduled","home":"Ferencváros","away":"Újpest",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertEqual(card.dayLabel, MatchCardModel.dayLabel(for: matches[0].kickoffAt))
        XCTAssertEqual(card.time, MatchCardModel.timeLabel(for: matches[0].kickoffAt))
        XCTAssertTrue(card.dayLabel.hasSuffix("."))
        XCTAssertNotNil(card.time.range(of: #"^\d{2}:\d{2}$"#, options: .regularExpression))
    }

    // MARK: - Eredmény

    func testFinalScorePrefersExtraTimeLikeDomainFinalScore() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000202","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"A","away":"B",
           "home_score":1,"away_score":1,"home_ht":0,"away_ht":0,
           "home_et":2,"away_et":1,"publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"Kupa",
           "country_code":"HUN","country_name":"Hungary","tier":0,"priority":3}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertEqual(card.finalScore, MatchScore(home: 2, away: 1))
        XCTAssertEqual(card.scoreText, "2 – 1")
        // A szám hosszabbítás utáni állás, ezt a kártya is jelöli.
        XCTAssertEqual(card.scoreNote, "hosszabbítás után")
        XCTAssertEqual(card.scoreDisplay?.accessibilityText, "2 – 1, hosszabbítás után")
    }

    func testFinalScoreFallsBackToFullTimeAndUsesDashWhenMissing() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000203","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"A","away":"B",
           "home_score":3,"away_score":0,"publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6},
          {"id":"00000000-0000-0000-0000-000000000204","kickoff_at":"2026-11-20T18:00:00Z",
           "status":"scheduled","home":"C","away":"D",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c2","competition_name":"NB II",
           "country_code":"HUN","country_name":"Hungary","tier":2,"priority":7}
        ]}
        """)
        let played = MatchCardModel.from(matches[0])
        XCTAssertEqual(played.finalScore, MatchScore(home: 3, away: 0))
        XCTAssertEqual(played.scoreText, "3 – 0")
        XCTAssertNil(played.scoreNote, "rendes játékidőnél nincs jelzés")

        let upcoming = MatchCardModel.from(matches[1])
        XCTAssertNil(upcoming.finalScore)
        XCTAssertEqual(upcoming.scoreText, "–")
    }

    // MARK: - 1X2 odds

    func testOddsPillsAreOnlyOneXTwoWithHungarianDecimalComma() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000205","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"A","away":"B","home_score":2,"away_score":0,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6,
           "odds":{"home":1.85,"draw":3.4,"away":4.2,
                   "btts_yes":1.9,"btts_no":1.9,"over25":2.1,"under25":1.7},
           "market_count":18,"odds_source":"Demo odds feed"}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertTrue(card.hasOdds)
        XCTAssertEqual(card.oddsPills.map(\.label),
                       ["1", "X", "2", "BTTS I", "BTTS N", "2,5+", "2,5-"])
        XCTAssertEqual(Array(card.oddsPills.prefix(3).map(\.value)), ["1,85", "3,40", "4,20"])
        XCTAssertEqual(Array(card.oddsPills.prefix(3).map(\.isWinner)), [true, false, false])
        XCTAssertEqual(card.oddsAccessibilityText,
                       "1: 1,85, X: 3,40, 2: 4,20, BTTS I: 1,90, BTTS N: 1,90, 2,5+: 2,10, 2,5-: 1,70")
    }

    /// Tipplap-forrásnál nincs 1X2; a kártyán a BTTS/OU pillék jelennek meg,
    /// nem „1: –, X: –, 2: –”, ami odds hiányát sugallná.
    func testTipplapOddsShowSecondaryMarketPills() throws {
        let matches = try decode("""
        {"date":"2026-12-06","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000903","kickoff_at":"2026-12-06T18:00:00Z",
           "status":"scheduled","home":"Honvéd","away":"Ferencváros","home_score":null,"away_score":null,
           "publish_state":"verified_publish","blockers":[],
           "odds":{"home":null,"draw":null,"away":null,"btts_yes":1.68,"btts_no":1.94,
                   "over25":1.53,"under25":2.2}}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertTrue(card.hasOdds)
        XCTAssertEqual(card.oddsPills.map(\.label), ["BTTS I", "BTTS N", "2,5+", "2,5-"])
        XCTAssertEqual(card.oddsPills.map(\.value), ["1,68", "1,94", "1,53", "2,20"])
        XCTAssertEqual(card.oddsAccessibilityText,
                       "BTTS I: 1,68, BTTS N: 1,94, 2,5+: 1,53, 2,5-: 2,20")
    }

    /// S264: a napi lista kártyája legfeljebb három pillt rajzol ki (a fix
    /// 180 pt-os odds-oszlopba ennyi fér; többtől a kártya a tartalmához nőtt
    /// és a lista balra csúszott). A teljes készlet a részletes nézeté és a
    /// VoiceOver-címkéé.
    func testListPillsAreCappedAtThreeButAccessibilityKeepsAll() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000904","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"A","away":"B","home_score":2,"away_score":0,
           "publish_state":"verified_publish","blockers":[],
           "odds":{"home":1.85,"draw":3.4,"away":4.2,
                   "btts_yes":1.9,"btts_no":1.9,"over25":2.1,"under25":1.7}}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertEqual(card.oddsPills.count, 7)
        XCTAssertEqual(card.listOddsPills.map(\.label), ["1", "X", "2"])
        XCTAssertEqual(card.oddsAccessibilityText?.contains("BTTS I"), true)
    }

    /// 1X2 nélküli (tipplap) meccsnél a kártya a BTTS párt mutatja — piacot
    /// nem bontunk meg, fél pár hiányzó oddsnak látszana.
    func testListPillsFallBackToTheBttsPairWhenThereIsNo1X2() throws {
        let matches = try decode("""
        {"date":"2026-12-06","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000905","kickoff_at":"2026-12-06T18:00:00Z",
           "status":"scheduled","home":"Honvéd","away":"Ferencváros",
           "home_score":null,"away_score":null,
           "publish_state":"verified_publish","blockers":[],
           "odds":{"home":null,"draw":null,"away":null,"btts_yes":1.68,"btts_no":1.94,
                   "over25":1.53,"under25":2.2}}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertEqual(card.listOddsPills.map(\.label), ["BTTS I", "BTTS N"])
        // A teljes készlet (BTTS + 2,5) a részletes nézeté marad.
        XCTAssertEqual(card.oddsPills.count, 4)
    }

    /// Ha csak a 2,5 piac van meg, az kerül a kártyára — párban.
    func testListPillsUseTheOverUnderPairWhenOnlyThatMarketExists() throws {
        let matches = try decode("""
        {"date":"2026-12-06","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000906","kickoff_at":"2026-12-06T18:00:00Z",
           "status":"scheduled","home":"A","away":"B","home_score":null,"away_score":null,
           "publish_state":"verified_publish","blockers":[],
           "odds":{"home":null,"draw":null,"away":null,
                   "over25":1.53,"under25":2.2}}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertEqual(card.listOddsPills.map(\.label), ["2,5+", "2,5-"])
    }

    func testMissingOddsHideTheWholeBlock() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000206","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"scheduled","home":"A","away":"B","home_score":null,"away_score":null,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertFalse(card.hasOdds)
        XCTAssertTrue(card.oddsPills.isEmpty)
        XCTAssertNil(card.oddsAccessibilityText)
    }

    // MARK: - Állapot

    /// Közvetlen kártyaépítés az időfüggő állapotokhoz: a napi feed nem hoz
    /// `minute` mezőt, ezért a perc-kijelzést így tudjuk determinisztikusan
    /// vizsgálni.
    private func makeCard(status: String, kickoffAt: Date, minute: Int? = nil,
                          score: (home: Int, away: Int)? = (1, 0),
                          kickoffPrecision: String = "exact") -> MatchCardModel {
        MatchCardModel(
            id: "test-card", home: "A", away: "B", kickoffAt: kickoffAt,
            dayLabel: "nov. 20.", time: "18:00", kickoffPrecision: kickoffPrecision,
            roundLabel: nil, status: status, publishState: .provisionalPublish,
            homeScore: score?.home, awayScore: score?.away, homeHt: nil, awayHt: nil, homeEt: nil, awayEt: nil,
            homePens: nil, awayPens: nil, minute: minute, odds: nil, markets: 0,
            oddsSource: "–", homePosition: nil, awayPosition: nil, homeLogo: nil,
            awayLogo: nil, competitionLogo: nil, homeElo: nil, awayElo: nil
        )
    }

    // MARK: - Becsült óra (a `main` 150 perces élő-ablakára adaptálva)

    func testEstimatedClockShowsFirstHalfMinuteAfterKickoff() {
        let kickoff = utcDate(2026, 11, 21, 12, 0)
        let card = makeCard(status: "scheduled", kickoffAt: kickoff)

        XCTAssertEqual(card.clock(at: kickoff.addingTimeInterval(10 * 60))?.text, "10'")
        XCTAssertEqual(card.clock(at: kickoff.addingTimeInterval(10 * 60))?.isEstimated, true)
    }

    func testEstimatedClockCoversKickoffHalftimeSecondHalfAndExpiryBoundaries() {
        let kickoff = utcDate(2026, 11, 21, 12, 0)
        let card = makeCard(status: "scheduled", kickoffAt: kickoff)
        let cases: [(seconds: Int, expected: String?)] = [
            (-1, nil),
            (0, "0'"),
            (44 * 60 + 59, "44'"),
            (45 * 60, "HT"),
            (59 * 60 + 59, "HT"),
            (60 * 60, "45'"),
            (104 * 60 + 59, "89'"),
            (105 * 60, "90+"),
            (149 * 60 + 59, "90+"),
            (150 * 60, nil),
        ]

        for testCase in cases {
            XCTAssertEqual(
                card.clock(at: kickoff.addingTimeInterval(TimeInterval(testCase.seconds)))?.text,
                testCase.expected,
                "a kezdés után \(testCase.seconds) másodpercnél hibás a becsült óra"
            )
        }
    }

    func testBackendHalftimeStatusShowsHTThroughoutTheClockWindow() {
        let kickoff = utcDate(2026, 11, 21, 12, 0)
        let card = makeCard(status: "halftime", kickoffAt: kickoff)

        XCTAssertEqual(card.clock(at: kickoff.addingTimeInterval(50 * 60))?.text, "HT")
        XCTAssertEqual(card.clock(at: kickoff.addingTimeInterval(149 * 60))?.text, "HT")
        XCTAssertNil(card.clock(at: kickoff.addingTimeInterval(150 * 60)))
    }

    func testReportedMinuteOverridesEstimatedClockOnlyInsideClockWindow() {
        let kickoff = utcDate(2026, 11, 21, 12, 0)
        let card = makeCard(status: "live", kickoffAt: kickoff, minute: 67)

        XCTAssertEqual(card.clock(at: kickoff.addingTimeInterval(10 * 60)),
                       MatchCardModel.ClockDisplay(text: "67'", isEstimated: false))
        XCTAssertEqual(card.clock(at: kickoff.addingTimeInterval(149 * 60))?.text, "67'")
        XCTAssertNil(card.clock(at: kickoff.addingTimeInterval(150 * 60)))
        XCTAssertNil(card.clock(at: kickoff.addingTimeInterval(-1)))
    }

    func testEstimatedClockOnlyAppliesToOpenMatchesWithExactKickoff() {
        let kickoff = utcDate(2026, 11, 21, 12, 0)
        let now = kickoff.addingTimeInterval(10 * 60)

        for status in ["scheduled", "confirmed", "live"] {
            XCTAssertEqual(makeCard(status: status, kickoffAt: kickoff).clock(at: now)?.text, "10'")
        }
        for status in ["finished", "awarded", "postponed", "canceled", "abandoned"] {
            XCTAssertNil(makeCard(status: status, kickoffAt: kickoff).clock(at: now), status)
        }
        XCTAssertNil(makeCard(status: "scheduled", kickoffAt: kickoff,
                              kickoffPrecision: "date_only").clock(at: now))
    }

    func testEstimatedClockDeterminesSpokenAndVisibleMatchPhase() {
        let now = utcDate(2026, 11, 21, 12, 0)
        let firstHalf = makeCard(status: "scheduled",
                                 kickoffAt: now.addingTimeInterval(-10 * 60))
        XCTAssertEqual(firstHalf.displayStatus(at: now), "live")
        XCTAssertEqual(firstHalf.phaseLabel(at: now), "ÉLŐ")

        let halftime = makeCard(status: "scheduled",
                                kickoffAt: now.addingTimeInterval(-50 * 60))
        XCTAssertEqual(halftime.displayStatus(at: now), "halftime")
        XCTAssertEqual(halftime.phaseLabel(at: now), "FÉLIDŐ")

        let secondHalf = makeCard(status: "scheduled",
                                  kickoffAt: now.addingTimeInterval(-80 * 60))
        XCTAssertEqual(secondHalf.displayStatus(at: now), "live")
        XCTAssertEqual(secondHalf.phaseLabel(at: now), "ÉLŐ")

        let expired = makeCard(status: "scheduled",
                               kickoffAt: now.addingTimeInterval(-151 * 60))
        XCTAssertEqual(expired.displayStatus(at: now), "scheduled")
        XCTAssertNil(expired.phaseLabel(at: now))
    }

    /// A main S130 szabálya változatlan: a tartósan `live` sor nem kap becsült
    /// órát, hanem „EREDMÉNY VÁRHATÓ"-t — a becsült óra nem írja felül.
    func testStaleLiveStillReportsResultPendingNotAnEstimatedClock() {
        let now = utcDate(2026, 11, 21, 12, 0)
        let card = makeCard(status: "live",
                            kickoffAt: now.addingTimeInterval(-151 * 60), score: nil)

        XCTAssertNil(card.clock(at: now))
        XCTAssertTrue(card.isResultPending)
        XCTAssertEqual(card.displayStatus(at: now), "result_pending")
        XCTAssertEqual(card.phaseLabel(at: now), "EREDMÉNY VÁRHATÓ")
    }

    func testLiveCardShowsLivePhaseAndRunningScore() {
        let card = makeCard(status: "live",
                            kickoffAt: Date().addingTimeInterval(-1 * 60 * 60),
                            minute: 34)
        XCTAssertTrue(card.isLive)
        XCTAssertFalse(card.isFinished)
        XCTAssertEqual(card.phaseLabel, "ÉLŐ")
        XCTAssertEqual(card.minuteText, "34'")
        XCTAssertEqual(card.livePhaseText, "1. félidő · 34'")
        XCTAssertEqual(card.displayStatus, "live")
        XCTAssertEqual(card.scoreText, "1 – 0")
    }

    /// S129: ha a forrás nem ad minute-ot, a kártya a kezdésből számol
    /// (45 perc félidő, 15 perc szünet, 45 perc, majd várakozás).
    func testLivePhaseFromKickoffWithoutMinute() {
        func card(startedMinutesAgo: Int) -> MatchCardModel {
            makeCard(status: "live",
                     kickoffAt: Date().addingTimeInterval(Double(-startedMinutesAgo * 60)),
                     minute: nil)
        }
        XCTAssertEqual(card(startedMinutesAgo: 20).livePhaseText, "1. félidő · 20'")
        XCTAssertEqual(card(startedMinutesAgo: 50).livePhaseText, "Félidő · 15' szünet")
        XCTAssertEqual(card(startedMinutesAgo: 80).livePhaseText, "2. félidő · 65'")
        XCTAssertEqual(card(startedMinutesAgo: 110).livePhaseText, "Várakozás az eredményre")
        // A második félidőben a forrás minute-ja felülírja a becslést.
        let withMinute = makeCard(status: "live",
                                  kickoffAt: Date().addingTimeInterval(-80 * 60),
                                  minute: 72)
        XCTAssertEqual(withMinute.livePhaseText, "2. félidő · 72'")
    }

    /// Elavult `live` státusz (a kezdés több mint 150 perccel ezelőtt): a kártya
    /// nem ír „ÉLŐ"-t, hanem azt, hogy az eredmény még várható (S130).
    func testStaleLiveCardShowsResultPending() {
        let card = makeCard(status: "live",
                            kickoffAt: Date().addingTimeInterval(-202 * 60),
                            minute: nil, score: nil)
        XCTAssertFalse(card.isLive)
        XCTAssertTrue(card.isResultPending)
        XCTAssertEqual(card.phaseLabel, "EREDMÉNY VÁRHATÓ")
        XCTAssertEqual(card.livePhaseText, "Várakozás az eredményre")
        XCTAssertNil(card.minuteText)
        XCTAssertEqual(card.displayStatus, "result_pending")
        XCTAssertEqual(card.scoreText, "–")

        // Ha közben megjön az eredmény, már nem „várható".
        let withScore = makeCard(status: "live",
                                 kickoffAt: Date().addingTimeInterval(-202 * 60),
                                 minute: nil, score: (2, 1))
        XCTAssertFalse(withScore.isResultPending)
        XCTAssertEqual(withScore.scoreText, "2 – 1")
    }

    func testFinishedCardShowsFullTimeMarker() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000208","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"A","away":"B","home_score":0,"away_score":0,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertTrue(card.isFinished)
        XCTAssertEqual(card.phaseLabel, "FT")
        XCTAssertEqual(card.scoreText, "0 – 0")
    }
    /// A kezdés-oszlop jelölése nem mindig „FT”: hosszabbításnál, büntetőknél
    /// és megítélt meccsnél a végeredmény természetét kell mutatnia, ugyanabból
    /// a szabályból, mint a pontszám alatti megjegyzésé.
    func testFinishedLabelFollowsTheResultKind() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000401","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"A","away":"B","home_score":2,"away_score":1,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6},
          {"id":"00000000-0000-0000-0000-000000000402","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"C","away":"D","home_score":1,"away_score":1,
           "home_et":2,"away_et":1,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6},
          {"id":"00000000-0000-0000-0000-000000000403","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"finished","home":"E","away":"F","home_score":1,"away_score":1,
           "home_et":2,"away_et":2,"home_pens":4,"away_pens":3,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6},
          {"id":"00000000-0000-0000-0000-000000000404","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"awarded","home":"G","away":"H","home_score":3,"away_score":0,
           "publish_state":"verified_publish","blockers":[],
           "competition_id":"00000000-0000-0000-0000-0000000000c1","competition_name":"NB I",
           "country_code":"HUN","country_name":"Hungary","tier":1,"priority":6}
        ]}
        """)
        let regular = MatchCardModel.from(matches[0])
        XCTAssertEqual(regular.finishLabel, "FT")
        XCTAssertNil(regular.scoreNote)

        let extraTime = MatchCardModel.from(matches[1])
        XCTAssertEqual(extraTime.finishLabel, "ET")
        XCTAssertEqual(extraTime.scoreText, "2 – 1")
        XCTAssertEqual(extraTime.scoreNote, "hosszabbítás után")

        let penalties = MatchCardModel.from(matches[2])
        XCTAssertEqual(penalties.finishLabel, "11-ES")
        XCTAssertEqual(penalties.scoreNote, "büntetők után")

        let awarded = MatchCardModel.from(matches[3])
        XCTAssertEqual(awarded.finishLabel, "MEGÍTÉLT")

        // Nem lezárt meccsnél nincs jelölés.
        let live = makeCard(status: "live",
                            kickoffAt: Date().addingTimeInterval(-30 * 60),
                            minute: 30, score: (1, 0))
        XCTAssertNil(live.finishLabel)
    }

    func testDateOnlyKickoffHidesTheTimeAndShowsANote() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000301","kickoff_at":"2026-11-20T12:00:00Z",
           "kickoff_precision":"date_only",
           "status":"scheduled","home":"Fluminense","away":"Sao Paulo",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertFalse(card.hasExactKickoff)
        XCTAssertEqual(card.timeDisplay, "")
        XCTAssertEqual(card.kickoffNote, "időpont egyeztetés alatt")
    }

    /// 12-06: hat `date_only` sor van valós eredménnyel lezárva; a kártya
    /// nem mutathat „időpont egyeztetés alatt”-ot helyette. Ugyanígy a
    /// `postponed` sornál sem — ott az elhalasztás a lényeg.
    func testDateOnlyNoteIsHiddenForFinishedAndPostponed() throws {
        let matches = try decode("""
        {"date":"2026-12-06","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000801","kickoff_at":"2026-12-06T00:00:00Z",
           "kickoff_precision":"date_only","status":"finished","home":"Nacional","away":"Juventud",
           "home_score":3,"away_score":0,"publish_state":"verified_publish","blockers":[]},
          {"id":"00000000-0000-0000-0000-000000000802","kickoff_at":"2026-12-06T12:00:00Z",
           "kickoff_precision":"date_only","status":"postponed","home":"A","away":"B",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]},
          {"id":"00000000-0000-0000-0000-000000000803","kickoff_at":"2026-12-06T00:00:00Z",
           "kickoff_precision":"date_only","status":"scheduled","home":"C","away":"D",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]}
        ]}
        """)
        let finished = MatchCardModel.from(matches[0])
        XCTAssertEqual(finished.scoreText, "3 – 0")
        XCTAssertNil(finished.kickoffNote)
        XCTAssertNil(MatchCardModel.from(matches[1]).kickoffNote)
        XCTAssertEqual(MatchCardModel.from(matches[2]).kickoffNote,
                       "időpont egyeztetés alatt")
    }

    /// A kártya órája Budapest-napon jár, ezt ki kell mondani — ugyanaz a
    /// felirat, mint a hero és az adatlap „Időpont” sora; `date_only`-nál
    /// nincs óra, ezért nincs felirat sem.
    func testKickoffZoneLabelNamesTheDisplayZone() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000501","kickoff_at":"2026-11-20T17:00:00Z",
           "status":"scheduled","home":"A","away":"B",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]},
          {"id":"00000000-0000-0000-0000-000000000502","kickoff_at":"2026-11-20T00:00:00Z",
           "kickoff_precision":"date_only",
           "status":"scheduled","home":"C","away":"D",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]}
        ]}
        """)
        XCTAssertEqual(MatchCardModel.from(matches[0]).kickoffZoneLabel, "Budapest idő")
        XCTAssertNil(MatchCardModel.from(matches[1]).kickoffZoneLabel)
    }

    func testPlaceholderPairIsFlaggedInTheCardModel() throws {
        let matches = try decode("""
        {"date":"2026-11-28","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000302","kickoff_at":"2026-11-28T00:00:00Z",
           "kickoff_precision":"date_only",
           "status":"scheduled","home":"5th ranked","away":"4th ranked",
           "home_score":null,"away_score":null,"publish_state":"provisional_publish","blockers":[]}
        ]}
        """)
        let card = MatchCardModel.from(matches[0])
        XCTAssertEqual(card.unresolvedPairNote, "pár még eldőltlen")
        XCTAssertFalse(card.hasExactKickoff)
        XCTAssertEqual(card.timeDisplay, "")

        XCTAssertNil(MatchCardModel.unresolvedPairNote(home: "Ferencváros", away: "Újpest"))
    }

    func testNumericRoundLabelBecomesHungarianRound() throws {
        let matches = try decode("""
        {"date":"2026-11-20","timezone":"Europe/Budapest","matches":[
          {"id":"00000000-0000-0000-0000-000000000302","kickoff_at":"2026-11-20T17:00:00Z",
           "round_label":"17",
           "status":"scheduled","home":"A","away":"B",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]},
          {"id":"00000000-0000-0000-0000-000000000303","kickoff_at":"2026-11-20T18:00:00Z",
           "round_label":"final",
           "status":"scheduled","home":"C","away":"D",
           "home_score":null,"away_score":null,"publish_state":"verified_publish","blockers":[]}
        ]}
        """)
        XCTAssertEqual(MatchCardModel.from(matches[0]).roundText, "17. forduló")
        XCTAssertEqual(MatchCardModel.from(matches[1]).roundText, "Döntő")
    }

    /// S152: a „Round 15" és a „15" ugyanazt a fordulót jelenti — a kliens
    /// korábban két külön címkének nézte és ezért elrejtette a fordulót.
    /// A „round of 16" viszont nyolcaddöntő marad.
    func testRoundPrefixIsFoldedOnlyBeforeDigits() {
        XCTAssertEqual(MatchCardModel.foldedRoundLabel("Round 15"), "15")
        XCTAssertEqual(MatchCardModel.foldedRoundLabel("15"), "15")
        XCTAssertEqual(MatchCardModel.roundText(for: "Round 15"), "15. forduló")
        XCTAssertEqual(MatchCardModel.foldedRoundLabel("Forduló 15"), "15")
        XCTAssertEqual(MatchCardModel.foldedRoundLabel("Round of 16"), "round of 16")
        XCTAssertEqual(MatchCardModel.roundText(for: "Round of 16"), "Nyolcaddöntő")
        XCTAssertEqual(MatchCardModel.foldedRoundLabel("Group A / 2"), "group a / 2")
    }

    // MARK: - Hiány- és élő-állapot szabályai

    func testMissingResultMeansFinishedWithoutFinalScore() {
        XCTAssertTrue(MatchCardModel.isMissingResult(status: "finished", finalScore: nil))
        XCTAssertFalse(MatchCardModel.isMissingResult(
            status: "finished", finalScore: MatchScore(home: 1, away: 0)))
        XCTAssertFalse(MatchCardModel.isMissingResult(status: "scheduled", finalScore: nil))
        XCTAssertFalse(MatchCardModel.isMissingResult(status: "live", finalScore: nil))
    }

    func testOpenPastStartsTenMinutesAfterKickoffAndKeepsLiveInItsOwnFilter() {
        let now = utcDate(2026, 11, 21, 12, 0)
        XCTAssertTrue(MatchCardModel.isOpenPast(
            status: "scheduled", kickoffAt: now.addingTimeInterval(-4 * 3600), now: now))
        // A régi 3 órás küszöb helyett már 12 perccel a kezdés után látható.
        XCTAssertTrue(MatchCardModel.isOpenPast(
            status: "scheduled", kickoffAt: now.addingTimeInterval(-12 * 60), now: now))
        XCTAssertFalse(MatchCardModel.isOpenPast(
            status: "scheduled", kickoffAt: now.addingTimeInterval(-2 * 60), now: now))
        // Az élő meccs a liveWindow alatt az „Élő" szűrőben van, nem itt.
        XCTAssertFalse(MatchCardModel.isOpenPast(
            status: "live", kickoffAt: now.addingTimeInterval(-2 * 3600), now: now))
        XCTAssertTrue(MatchCardModel.isOpenPast(
            status: "live", kickoffAt: now.addingTimeInterval(-3 * 3600), now: now))
        XCTAssertFalse(MatchCardModel.isOpenPast(
            status: "finished", kickoffAt: now.addingTimeInterval(-4 * 3600), now: now))
        XCTAssertFalse(MatchCardModel.isOpenPast(
            status: "canceled", kickoffAt: now.addingTimeInterval(-4 * 3600), now: now))
        // S153: a placeholder (00:00 UTC) kezdésű meccs nem „lejárt, nyitott".
        XCTAssertFalse(MatchCardModel.isOpenPast(
            status: "scheduled", kickoffAt: now.addingTimeInterval(-12 * 3600),
            precision: "date_only", now: now))
        XCTAssertEqual(MatchCardModel.openPastThreshold, 10 * 60)
    }

    func testLiveWindowIs150Minutes() {
        let now = utcDate(2026, 11, 21, 12, 0)
        XCTAssertEqual(MatchCardModel.liveWindow, 150 * 60)
        XCTAssertTrue(MatchCardModel.isLiveNow(
            status: "live", kickoffAt: now.addingTimeInterval(-2 * 3600), now: now))
        XCTAssertTrue(MatchCardModel.isLiveNow(
            status: "halftime", kickoffAt: now.addingTimeInterval(-1 * 3600), now: now))
        // 202 perc eltelt (14:45-i meccs 18:07-kor) — már nem élő.
        XCTAssertFalse(MatchCardModel.isLiveNow(
            status: "live", kickoffAt: now.addingTimeInterval(-202 * 60), now: now))
        XCTAssertFalse(MatchCardModel.isLiveNow(
            status: "scheduled", kickoffAt: now.addingTimeInterval(-1 * 3600), now: now))
    }

}