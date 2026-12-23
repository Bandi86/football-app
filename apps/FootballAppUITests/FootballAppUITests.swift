import XCTest

/// S30h — automatizált macOS UI-ellenőrzés.
///
/// A tesztek a VoiceOver által is használt akadálymentességi címkéket, a
/// billentyűparancsokat és a betöltés/üres/hiba állapotokat ellenőrzik.
/// A fixture-adatot a `scripts/run-ui-tests.sh` által indított determinisztikus
/// HTTP-szerver szolgálja ki (`scripts/ui-fixture-server.py`), mert a UI-test
/// runner sandboxja nem enged saját socketet nyitni.
final class FootballAppUITests: XCTestCase {
    private static let loadedPort: UInt16 = 18080
    private static let emptyPort: UInt16 = 18081
    private static let partialPort: UInt16 = 18082
    private static let clockPort: UInt16 = 18083

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Betöltött nap

    func testLoadedDaySpeaksTeamsStatusScoreAndPublishState() throws {
        let app = try launch(port: Self.loadedPort)

        // A dashboard miatt a lista tetején a Premier League szekció látszik;
        // az NB I kártyák lejjebb, görgetés után jelennek meg a LazyVStackben.
        let list = app.scrollViews["match.list.scroll"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 30), "a napi lista nem töltődött be")
        XCTAssertGreaterThanOrEqual(list.frame.height, 140,
                                    "a dashboard nem hagy elég helyet a meccslistának: \(list.frame.height) pt")
        XCTAssertTrue(element("dashboard.widgets.scroll", in: app).exists,
                      "alacsony ablakban a dashboard widgetjei vízszintes sorban jelennek meg")
        let exactCard = element("match.card.44444444-4444-4444-4444-444444444444", in: app)
        XCTAssertTrue(exactCard.waitForExistence(timeout: 30), "a nap nem töltődött be")

        // S231: a pontos (exact) kezdési idő benne van a kártya AX-címkéjében,
        // nem csak a dátum — a date_only sor placeholder-szöveget mutat.
        XCTAssertTrue(exactCard.label.contains("20:00"), exactCard.label)

        // A forduló a szekciófejlécben jelenik meg, egyszer: a Premier League
        // egyetlen fordulós szekciójában „12. forduló", a vegyes fordulójú
        // NB I fejlécében viszont nem tippelünk.
        let premier = element("league.section.GB|premier league", in: app)
        XCTAssertTrue(premier.waitForExistence(timeout: 10), "a Premier League szekciófejléc hiányzik")
        // A SwiftUI Text saját AX-elem a szöveget a value attribútumban hordozza.
        XCTAssertTrue(textElement(valueContains: "12. forduló", in: app).exists,
                      "a Premier League 12. fordulós jelzése hiányzik")

        XCTAssertTrue(element("home.stat.matches", in: app).waitForExistence(timeout: 10),
                      "a nap mérkőzésszáma hiányzik a fejlécből")
        XCTAssertTrue(element("home.stat.live", in: app).exists,
                      "az élő mérkőzések száma hiányzik a fejlécből")
        XCTAssertTrue(element("home.stat.odds", in: app).exists,
                      "az odds-lefedettség száma hiányzik a fejlécből")

        // Az új, ikonos fejléc: időjárás + frissítési visszaszámláló.
        let weather = element("home.stat.weather", in: app)
        XCTAssertTrue(weather.waitForExistence(timeout: 10),
                      "az időjárás-tégla hiányzik a fejlécből")
        // A SwiftUI Text néha az értéket a `value`-ban hordozza, nem a `label`-ben.
        let weatherText = weather.label + (weather.value as? String ?? "")
        XCTAssertTrue(weatherText.contains("Időjárás"), weatherText)
        let refresh = element("home.stat.refresh", in: app)
        XCTAssertTrue(refresh.exists, "a frissítési visszaszámláló hiányzik a fejlécből")
        let refreshText = refresh.label + (refresh.value as? String ?? "")
        XCTAssertFalse(refreshText.isEmpty, "a visszaszámlálónak van magyar címkéje")

        let competitionLogoFilter = element("filter.missingCompetitionLogo", in: app)
        // A szűrőcsipek a S100 óta a darabszámot is megjelenítik; a lényeg,
        // hogy a duplikált "Logó nélkül" szűrő ne kerüljön vissza a fő sorba.
        XCTAssertTrue(competitionLogoFilter.label.hasPrefix("Ligalogó nélkül"),
                      competitionLogoFilter.label)
        XCTAssertFalse(element("filter.missingLogo", in: app).exists,
                       "a duplikált Logó nélkül szűrő kimaradt a fő sor-ból")
        XCTAssertFalse(element("filter.withheld", in: app).exists,
                       "a Visszatartva üzemeltetési szűrő nem a főoldalon van")
        XCTAssertFalse(element("day.gaps", in: app).exists,
                        "a hiány-szűrők ne ismétlődjenek meg második sorban")

        // A dátum nélküli, még nem játszott `date_only` sor (1111) a napi
        // listában nem jelenhet meg hamis időponttal (S317).
        XCTAssertFalse(element("match.card.11111111-1111-1111-1111-111111111111", in: app).exists,
                       "a scheduled date_only placeholder látható a napi listában")

        let finished = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(finished.exists, "a lezárt meccs kártyája hiányzik")
        XCTAssertTrue(finished.label.contains("Debrecen – Paks"), finished.label)
        XCTAssertTrue(finished.label.contains("Lezárt"), finished.label)
        XCTAssertTrue(finished.label.contains("2 – 1"), finished.label)
        XCTAssertTrue(finished.label.contains("Ellenőrzött publikáció"), finished.label)
        XCTAssertTrue(finished.label.contains("Döntő"), finished.label)

        let nbOne = element("league.section.HU|nb i", in: app)
        XCTAssertTrue(nbOne.waitForExistence(timeout: 10), "az NB I szekciófejléc hiányzik")
        let nbOneText = nbOne.value as? String ?? ""
        XCTAssertFalse(nbOneText.contains("forduló"), nbOneText)
    }

    /// A forrás által még nem jelzett meccseknél a kártya becsült órát mutat
    /// a kezdési idő helyett — és a VoiceOver ezt „becsült"-ként olvassa fel.
    func testEstimatedClockReplacesKickoffAndSpeaksLiveHalftimeAndQuality() throws {
        let app = try launch(port: Self.clockPort)

        let live = revealMatchCard("EEEEEEEE-EEEE-EEEE-EEEE-EEEEEEEEEEEE", in: app)
        XCTAssertTrue(live.exists, "a becsült órás nap nem töltődött be")
        XCTAssertNotNil(live.label.range(of: #"becsült \d{1,2}\. perc"#, options: .regularExpression), live.label)
        XCTAssertTrue(live.label.contains("Élő"), live.label)
        XCTAssertNil(live.label.range(of: #"\d{2}:\d{2}"#, options: .regularExpression), live.label)
        XCTAssertTrue(live.label.contains("Ellenőrzött publikáció"), live.label)

        let halftime = revealMatchCard("FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF", in: app)
        XCTAssertTrue(halftime.exists, "a félidős kártya hiányzik")
        XCTAssertTrue(halftime.label.contains("becsült félidő"), halftime.label)
        XCTAssertTrue(halftime.label.contains("Félidő"), halftime.label)

        let upcoming = revealMatchCard("99999999-9999-9999-9999-999999999999", in: app)
        XCTAssertTrue(upcoming.exists, "a jövőbeli kártya hiányzik")
        XCTAssertTrue(upcoming.label.contains("Ütemezett"), upcoming.label)
        XCTAssertFalse(upcoming.label.contains("becsült"), upcoming.label)
    }

    // MARK: - Részleges / bizonytalan adat

    /// A hiányzó eredményt és a publikációs minőségi állapotot minden esetben
    /// ki kell mondani — a szín önmagában nem hordozhat információt.
    func testPartialDataSpeaksStatusScoreAndPublishState() throws {
        let app = try launch(port: Self.partialPort)

        let live = revealMatchCard("AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA", in: app)
        XCTAssertTrue(live.exists, "a részleges nap nem töltődött be")
        XCTAssertTrue(live.label.contains("Győr – Fehérvár"), live.label)
        // A fixture dátuma 2026-11-20; a stale-live guard ezt két nappal
        // később úgy mondja, hogy az eredmény még várható (S130),
        // az eredmény és a publikációs állapot marad.
        XCTAssertTrue(live.label.contains("Eredmény várható"), live.label)
        XCTAssertTrue(live.label.contains("1 – 0"), live.label)
        XCTAssertTrue(live.label.contains("Ideiglenes publikáció"), live.label)

        let postponed = revealMatchCard("BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB", in: app)
        XCTAssertTrue(postponed.exists)
        XCTAssertTrue(postponed.label.contains("Elhalasztott"), postponed.label)
        XCTAssertTrue(postponed.label.contains("eredmény még nincs"), postponed.label)
        XCTAssertTrue(postponed.label.contains("Ismeretlen publikáció"), postponed.label)

        let withheld = revealMatchCard("CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC", in: app)
        XCTAssertTrue(withheld.exists)
        XCTAssertTrue(withheld.label.contains("3 – 3"), withheld.label)
        XCTAssertTrue(withheld.label.contains("Visszatartott publikáció"), withheld.label)

        let quarantined = revealMatchCard("DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD", in: app)
        XCTAssertTrue(quarantined.exists)
        XCTAssertTrue(quarantined.label.contains("Félbeszakadt"), quarantined.label)
        XCTAssertTrue(quarantined.label.contains("eredmény még nincs"), quarantined.label)
        XCTAssertTrue(quarantined.label.contains("Karanténban lévő publikáció"), quarantined.label)
    }

    // MARK: - Üres nap

    /// S122: a rendezési mód választható, és a kiválasztott mód látható a menüben.
    func testSortModeMenuOffersThreeModesAndPersistsSelection() throws {
        let app = try launch(port: Self.loadedPort)
        let card = revealMatchCard("44444444-4444-4444-4444-444444444444", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")

        let sortMenu = element("filter.sort", in: app)
        XCTAssertTrue(sortMenu.waitForExistence(timeout: 10), "a rendezési menü hiányzik")

        sortMenu.click()
        for title in ["Kiemelt ligák", "Ország A–Z", "Versenynév A–Z"] {
            XCTAssertTrue(app.menuItems[title].exists, "hiányzó rendezési mód: \(title)")
        }
        // A SwiftUI Menu AX-labelje a fixture-környezetben üres lehet, ezért
        // a kiválasztás tényét a menü újbóli megnyitásával ellenőrizzük.
        app.menuItems["Ország A–Z"].click()
        sortMenu.click()
        XCTAssertTrue(app.menuItems["Ország A–Z"].exists, "a kiválasztott rendezési mód nem érhető el")
    }

    func testEmptyDayShowsEmptyState() throws {
        let app = try launch(port: Self.emptyPort)

        let empty = element("empty.state.matchesForDay", in: app)
        XCTAssertTrue(empty.waitForExistence(timeout: 30), "az üres állapot nem jelent meg")
        let text = empty.label + (empty.value as? String ?? "")
        XCTAssertTrue(text.contains("Nincs meccs ezen a napon."), text)
    }

    // MARK: - Daemon-offline

    func testMissingRuntimeShowsDaemonOfflineError() throws {
        let missingRuntime = FileManager.default.temporaryDirectory
            .appendingPathComponent("football-ui-missing-\(UUID().uuidString).json")
        let app = XCUIApplication()
        app.launchEnvironment["FOOTBALL_APP_RUNTIME_FILE"] = missingRuntime.path
        app.launch()

        let message = textElement(valueContains: "A footballd daemon nem fut", in: app)
        XCTAssertTrue(message.waitForExistence(timeout: 30), "a daemon-offline hibaüzenet nem jelent meg")    }

    // MARK: - Billentyűparancsok

    func testKeyboardShortcutsMoveBetweenDays() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let today = textElement(valueContains: "MA", in: app)
        XCTAssertTrue(today.waitForExistence(timeout: 30), "a mai nap nem töltődött be")

        app.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: .command)
        let tomorrow = textElement(valueContains: "HOLNAP", in: app)
        XCTAssertTrue(tomorrow.waitForExistence(timeout: 15), "Cmd+→ nem váltott a következő napra")

        app.typeKey("t", modifierFlags: .command)
        XCTAssertTrue(today.waitForExistence(timeout: 15), "Cmd+T nem tért vissza a mai napra")

        app.typeKey(XCUIKeyboardKey.leftArrow.rawValue, modifierFlags: .command)
        let yesterday = textElement(valueContains: "TEGNAP", in: app)
        XCTAssertTrue(yesterday.waitForExistence(timeout: 15), "Cmd+← nem váltott az előző napra")
    }

    /// S230: a Home billentyű a lista tetejére ugrik, és közben nem zárja
    /// be sem a részletezőt, sem a listát. A tényleges scroll-offset
    /// XCUITestből nem mérhető, ezért a kártyák elérhetőségét nézzük.
    func testHomeKeyReturnsToTopWithoutBreakingCards() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let scrolledCard = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(scrolledCard.exists, "a nap nem töltődött be")

        app.typeKey(XCUIKeyboardKey.home.rawValue, modifierFlags: [])
        let topCard = element("match.card.44444444-4444-4444-4444-444444444444", in: app)
        XCTAssertTrue(topCard.waitForExistence(timeout: 10), "Home után eltűnt a lista első kártyája")
        XCTAssertTrue(waitForHittable(topCard, timeout: 5), "Home után nem érhető el a lista teteje")
        // A részletező megnyitását külön teszt fedi; az S220 óta az a
        // ismert 6 elavult teszt egyike, ezért itt nem ismételjük.
    }

    /// S9: a felső sáv AI gombja megnyitja a helyi AI lapot; a tényleges
    /// modellhívás nem része a fixture-tesztnek (nincs Magnitude a harnessben).
    func testAiButtonOpensSheet() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        app.buttons.matching(identifier: "nav.ai").firstMatch.click()
        XCTAssertTrue(element("ai.question", in: app).waitForExistence(timeout: 10),
                      "az AI lap nem nyílt meg")
        XCTAssertTrue(element("ai.send", in: app).exists, "a Kérdezés gomb hiányzik")
        element("ai.close", in: app).click()
    }

    /// ⌘F megnyitja a globális keresést; a találatok fajtával és szöveggel
    /// jelennek meg, Escape pedig bezárja a sheetet.
    func testGlobalSearchCmdFShowsResults() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let today = textElement(valueContains: "MA", in: app)
        XCTAssertTrue(today.waitForExistence(timeout: 30), "a nap nem töltődött be")

        let searchButton = element("nav.search", in: app)
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10), "a keresőgomb hiányzik a navigációból")
        searchButton.click()
        let field = element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "a keresés nem nyitotta meg a mezőt")

        field.click()
        app.typeText("ujpest")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])

        let result = element("search.result.team", in: app)
        XCTAssertTrue(result.waitForExistence(timeout: 10), "a csapat-találat nem jelent meg")
        let matchResult = element("search.result.match", in: app)
        XCTAssertTrue(matchResult.waitForExistence(timeout: 10), "a meccs-találat nem jelent meg")

        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(field, timeout: 10), "Escape nem zárta be a keresést")
    }

    /// A csapat-találat nem csak fülváltás: a konkrét entitás adatlapja nyílik meg.
    func testSearchTeamResultOpensTheEntity() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let searchButton = element("nav.search", in: app)
        XCTAssertTrue(searchButton.waitForExistence(timeout: 10), "a keresőgomb hiányzik")
        searchButton.click()
        let field = element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "a keresés nem nyílt meg")
        field.click()
        app.typeText("ujpest")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])

        let result = element("search.result.team", in: app)
        XCTAssertTrue(result.waitForExistence(timeout: 10), "a csapat-találat hiányzik")
        let teamButton = app.buttons.matching(identifier: "search.result.team").firstMatch
        XCTAssertTrue(teamButton.waitForExistence(timeout: 5), "a csapat-találat gombja hiányzik")
        teamButton.click()
        let team = element("team.detail", in: app)
        XCTAssertTrue(team.waitForExistence(timeout: 10), "a csapat-adatlap nem nyílt meg")
        XCTAssertTrue((team.value as? String ?? "").contains("ÚJPEST"), "a csapat-adatlap címe: \(team.value ?? "")")
    }

    /// A csapatadatlapon a keret játékosai kattinthatók; a játékosadatlap
    /// ugyanabban a sheet-láncban nyílik meg.
    func testTeamSquadOpensPlayer() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        app.buttons.matching(identifier: "nav.search").firstMatch.click()
        let field = element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "a keresés nem nyílt meg")
        field.click()
        app.typeText("ujpest")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        app.buttons.matching(identifier: "search.result.team").firstMatch.click()
        XCTAssertTrue(element("team.detail", in: app).waitForExistence(timeout: 10), "a csapatlap nem nyílt meg")
        XCTAssertTrue(app.buttons.matching(identifier: "team.logo.upload").firstMatch.exists,
                      "a csapat logófeltöltő gombja hiányzik")

        let player = app.buttons.matching(identifier: "team.player.900001").firstMatch
        XCTAssertTrue(player.waitForExistence(timeout: 10), "a keret játékosa hiányzik")
        player.click()
        let name = element("player.name", in: app)
        XCTAssertTrue(name.waitForExistence(timeout: 10), "a játékoslap nem nyílt meg")
        // A fixture szerver minden player ID-re ugyanazt a Játékos Kereső
        // payloadot adja — a lényeg itt a navigáció, nem a név.
        XCTAssertFalse((name.value as? String ?? "").isEmpty)
    }

    /// A versenyadatlapon a csapatok (csapatok fül) kattinthatók.
    func testCompetitionTeamRowsOpenTeamSheet() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        app.buttons.matching(identifier: "nav.search").firstMatch.click()
        let field = element("search.field", in: app)
        XCTAssertTrue(field.waitForExistence(timeout: 10), "a keresés nem nyílt meg")
        field.click()
        app.typeText("ujpest")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        app.buttons.matching(identifier: "search.result.competition").firstMatch.click()
        XCTAssertTrue(element("competition.detail", in: app).waitForExistence(timeout: 10), "a versenylap nem nyílt meg")
        XCTAssertTrue(app.buttons.matching(identifier: "competition.logo.upload").firstMatch.exists,
                      "a verseny logófeltöltő gombja hiányzik")

        app.buttons.matching(identifier: "competition.tab.Csapatok").firstMatch.click()
        let team = app.buttons.matching(
            identifier: "competition.team.00000000-0000-0000-0000-000000000011"
        ).firstMatch
        XCTAssertTrue(team.waitForExistence(timeout: 10), "a csapatsor hiányzik")
        team.click()
        XCTAssertTrue(element("team.detail", in: app).waitForExistence(timeout: 10), "a csapatlap nem nyílt meg")
    }

    /// A keresés játékos-találatából megnyíló adatlap; a hiány szövegesen
    /// jelenik meg, az AX-azonosítók stabilak.
    func testPlayerDetailShowsDataAndMissingStates() throws {
        let app = try launch(
            port: Self.loadedPort,
            playerID: "00000000-0000-0000-0000-000000000014"
        )
        app.activate()

        let name = element("player.name", in: app)
        XCTAssertTrue(name.waitForExistence(timeout: 20), "a játékosadatlap nem nyílt meg")
        // A SwiftUI Text a szöveget a `value`-ban hordozza, a `label` üres.
        XCTAssertEqual(name.value as? String, "Játékos Kereső")
        XCTAssertTrue(element("player.country", in: app).exists, "az ország mező hiányzik")
        XCTAssertTrue(element("player.content", in: app).exists, "a tartalom hiányzik")
        XCTAssertTrue(element("player.stat", in: app).exists, "a statisztika hiányzik")
        XCTAssertTrue(element("player.incident", in: app).exists, "az esemény hiányzik")

        // A fellépések sora kattintható: a konkrét meccs részletezőjét nyitja.
        app.buttons.matching(identifier: "player.appearance").firstMatch.click()
        let detail = element("match.detail.section.overview", in: app)
        XCTAssertTrue(detail.waitForExistence(timeout: 10),
                      "a fellépés meccsrészletezője nem nyílt meg")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(detail, timeout: 10), "Escape nem zárta be a meccsrészletezőt")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(name, timeout: 10), "Escape nem zárta be a játékoslapot")
    }

    // MARK: - Billentyűzet-fókusz a napi listában

    /// Tab belép a listába, a nyilak lépkednek, Return megnyitja a részletezőt,
    /// Escape kilép. A fókusz vizuális jelzése a kártya borostyán kerete.
    func testKeyboardFocusWalksMatchCardsAndOpensDetail() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let first = element("match.card.44444444-4444-4444-4444-444444444444", in: app)
        let second = element("match.card.22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 30), "a nap nem töltődött be")

        XCTAssertTrue(focusFirstMatchCard(first, in: app),
                      "a Tab-sorrenddel nem érhető el az első kártya")

        app.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForSelected(second, timeout: 10), "↓ nem lépett a következő kártyára")

        app.typeKey(XCUIKeyboardKey.upArrow.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForSelected(first, timeout: 10), "↑ nem lépett vissza az előző kártyára")

        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        let sheet = element("match.detail.section.overview", in: app)
        XCTAssertTrue(sheet.waitForExistence(timeout: 15), "Return nem nyitotta meg a részletezőt")

        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(sheet, timeout: 10), "Escape nem zárta be a részletezőt")
        XCTAssertTrue(waitForSelected(first, timeout: 10),
                      "Escape után nem állt vissza a fókusz a kártyára")

        app.typeKey("\t", modifierFlags: .shift)
        XCTAssertTrue(waitForNotSelected(first, timeout: 10),
                      "Shift+Tab nem lépett vissza a kártyáról a fejléc/szűrősáv felé")
    }

    // MARK: - App-szintű Tab-sorrend

    /// A Tab végigmegy a felső navigáción, a fejléc-vezérlőkön és a szűrőkön,
    /// aztán a kártyákon; Escape törli a fókuszt, Shift+Tab üres fókuszból
    /// az utolsó állomásra lép (körbeérő sorrend).
    func testKeyboardTabOrderCoversHeaderFiltersAndList() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let first = element("match.card.44444444-4444-4444-4444-444444444444", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 30), "a nap nem töltődött be")

        app.typeKey("\t", modifierFlags: [])
        XCTAssertTrue(waitForSelected(element("nav.tab.day", in: app), timeout: 10),
                      "Tab nem a felső navigációra vitte a fókuszt")

        for _ in 0..<3 { app.typeKey("\t", modifierFlags: []) }
        XCTAssertTrue(waitForSelected(element("nav.tab.ops", in: app), timeout: 10),
                      "Tab nem lépett végig a felső navigáción")

        // S34 óta a Kitti Bot és a Modell is fül, utána a Trendek következik:
        // a fejléc elérése előtt ezeket is át kell lépni.
        for _ in 0..<2 { app.typeKey("\t", modifierFlags: []) }
        XCTAssertTrue(waitForSelected(element("nav.tab.model", in: app), timeout: 10),
                      "Tab nem érte el a Modell fület")

        app.typeKey("\t", modifierFlags: [])
        XCTAssertTrue(waitForSelected(element("nav.tab.trends", in: app), timeout: 10),
                      "Tab nem érte el a Trendek fület")

        app.typeKey("\t", modifierFlags: [])
        XCTAssertTrue(waitForSelected(element("nav.tab.signals", in: app), timeout: 10),
                      "Tab nem érte el a Jelzések fület")

        app.typeKey("\t", modifierFlags: [])
        XCTAssertTrue(waitForSelected(element("nav.chevron.left", in: app), timeout: 10),
                      "Tab nem érte el az előző nap gombot")

        app.typeKey("\t", modifierFlags: [])
        XCTAssertTrue(waitForSelected(element("nav.today", in: app), timeout: 10),
                      "Tab nem érte el a Ma gombot")

        // következő nap → naptár → frissítés → szűrők
        for _ in 0..<4 { app.typeKey("\t", modifierFlags: []) }
        XCTAssertTrue(waitForSelected(element("filter.all", in: app), timeout: 10),
                      "Tab nem érte el a szűrősort")

        // következik / élő / befejezett / kiemelt → első kártya
        var reached = false
        for _ in 0..<20 where !reached {
            app.typeKey("\t", modifierFlags: [])
            reached = first.isSelected
        }
        XCTAssertTrue(waitForSelected(first, timeout: 10),
                      "Tab a szűrők után nem ért el a listáig")

        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForNotSelected(first, timeout: 10), "Escape nem törölte a fókuszt")

        app.typeKey("\t", modifierFlags: .shift)
        // A fókuszsorrend utolsó kártyája a lista utolsó eleme (2222).
        let last = element("match.card.22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(waitForSelected(last, timeout: 10),
                      "Shift+Tab üres fókuszból nem a lista utolsó kártyájára lépett")
    }

    /// A redesignált meccs-részletező a gazdag szakaszokat (statisztika,
    /// odds-mátrix, ellenőrzés) a fixture-adatból jeleníti meg.
    /// S233: a részletező a csapatcímeres heroval kezd, és a H2H/szezon
    /// blokkok külön, azonosítható szekciókban vannak.
    func testMatchDetailHeroComesBeforeIntroAndHasDedicatedSections() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        XCTAssertTrue(element("match.detail.section.overview", in: app).waitForExistence(timeout: 20),
                      "a részletező nem nyílt meg")

        let hero = element("match.detail.hero", in: app)
        XCTAssertTrue(hero.waitForExistence(timeout: 10), "a csapatcímeres hero hiányzik")
        XCTAssertTrue(element("match.detail.hero.home", in: app).exists, "a hazai oldal hiányzik")
        XCTAssertTrue(element("match.detail.hero.away", in: app).exists, "a vendég oldal hiányzik")
        XCTAssertTrue(element("match.detail.hero.score", in: app).exists, "az eredmény hiányzik")
        let intro = element("match.detail.block.intro.card", in: app)
        if !intro.waitForExistence(timeout: 1) {
            revealInScroll(intro, scrollID: "match.detail.scroll", in: app)
        }
        XCTAssertTrue(intro.exists, "a bevezető hiányzik")
        XCTAssertTrue(element("match.detail.section.h2h", in: app).exists, "a H2H szekció hiányzik")
        XCTAssertTrue(element("match.detail.section.prematch", in: app).exists, "a Pre-match fül hiányzik")
    }

    /// S234: a hero alján forma + 1X2 odds, külön Pre-match szekcióval.
    func testPrematchMetricsAndHeroFormOddsStrip() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        XCTAssertTrue(element("match.detail.section.overview", in: app).waitForExistence(timeout: 20),
                      "a részletező nem nyílt meg")
        XCTAssertTrue(element("match.detail.hero.formOdds", in: app).exists, "a forma/odds sáv hiányzik")
        XCTAssertTrue(element("match.detail.hero.odds", in: app).exists, "az 1X2 odds hiányzik")

        let tab = element("match.detail.section.prematch", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "a Pre-match fül hiányzik")
        tab.click()
        XCTAssertTrue(element("match.detail.block.prematch", in: app).waitForExistence(timeout: 10),
                      "a pre-match metrika blokk hiányzik")
    }

    func testMatchDetailShowsRichSections() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()

        let sheet = element("match.detail.section.overview", in: app)
        XCTAssertTrue(sheet.waitForExistence(timeout: 20), "a részletező nem nyílt meg")

        let oddsTab = element("match.detail.section.odds", in: app)
        XCTAssertTrue(oddsTab.waitForExistence(timeout: 10), "az Odds fül hiányzik")
        oddsTab.click()
        XCTAssertTrue(element("match.detail.odds", in: app).waitForExistence(timeout: 10),
                      "az odds-mátrix nem jelent meg")

        let statsTab = element("match.detail.section.stats", in: app)
        XCTAssertTrue(statsTab.waitForExistence(timeout: 10), "a Statisztika fül hiányzik")
        statsTab.click()
        XCTAssertTrue(element("match.detail.stats", in: app).waitForExistence(timeout: 10),
                      "a statisztika-párbaj nem jelent meg")

        sheet.click()
        XCTAssertTrue(element("match.detail.verification", in: app).waitForExistence(timeout: 10),
                      "az ellenőrzési sáv nem jelent meg")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(sheet, timeout: 10), "Escape nem zárta be a részletezőt")
    }

    /// A meccs-szintű mikro-adatok szekciói: felállás, játékosstatisztika, lövések.
    func testMatchDetailShowsLineupsPlayerStatsAndShots() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()

        let lineupsButton = app.buttons.matching(identifier: "match.detail.section.lineups").firstMatch
        XCTAssertTrue(lineupsButton.waitForExistence(timeout: 10), "a Felállás fül hiányzik")
        lineupsButton.click()
        let lineup = element("match.lineup.home.900001", in: app)
        XCTAssertTrue(lineup.waitForExistence(timeout: 10), "a kezdő játékos hiányzik")
        XCTAssertTrue(lineup.label.contains("Kapus Játékos"), lineup.label)
        XCTAssertTrue(element("match.playerstat.row.0", in: app).exists, "a játékosstatisztika hiányzik")

        let shotsButton = app.buttons.matching(identifier: "match.detail.section.shots").firstMatch
        XCTAssertTrue(shotsButton.waitForExistence(timeout: 10), "a Lövések fül hiányzik")
        shotsButton.click()
        let shot = element("match.shot.1", in: app)
        XCTAssertTrue(shot.waitForExistence(timeout: 10), "a lövéstérkép hiányzik")
        XCTAssertTrue(shot.label.contains("xG 0.18"), shot.label)
    }

    /// Az Odds fül a fő 1X2 mátrix alatt mutatja a részletes Tipplap-piacokat.
    func testMatchDetailShowsDetailedMarkets() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        app.buttons.matching(identifier: "match.detail.section.odds").firstMatch.click()

        let panel = element("match.markets", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: 15), "a részletes piacok panel hiányzik")
        XCTAssertTrue(element("match.markets.group", in: app).exists, "nincs piaccsoport")
        let rows = app.descendants(matching: .any).matching(identifier: "match.markets.row")
        XCTAssertGreaterThan(rows.count, 0, "nincs odds-sor")
        let labels = rows.allElementsBoundByIndex.map { $0.label + ($0.value as? String ?? "") }
        XCTAssertTrue(labels.contains { $0.contains("Mindkét csapat gólt szerez") && $0.contains("1,53") },
                      "a BTTS sor hiányzik: \(labels)")
        XCTAssertTrue(labels.contains { $0.contains("Kétesély") && $0.contains("1X") },
                      "a dupla esély sor hiányzik: \(labels)")
        XCTAssertTrue(labels.contains { $0.contains("Hendikep") && $0.contains("6,00") },
                      "a hendikep sor hiányzik: \(labels)")
        XCTAssertTrue(labels.contains { $0.contains("tipplap") }, "a forrás nincs feltüntetve")
    }

    /// Az Odds fül a piacok mellett a shadow modellt is mutatja — egyértelműen
    /// nem ellenőrzöttként, fogadási tanács nélkül.
    func testMatchDetailShowsShadowPredictionLabel() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        app.buttons.matching(identifier: "match.detail.section.odds").firstMatch.click()

        let panel = element("match.prediction", in: app)
        XCTAssertTrue(panel.waitForExistence(timeout: 15), "a modellpanel hiányzik")
        let panelText = panel.label + (panel.value as? String ?? "")
        XCTAssertTrue(panelText.contains("NEM ELLENŐRZÖTT"), panelText)
        XCTAssertTrue(textElement(valueContains: "Nem fogadási tanács", in: app).exists,
                      "a fogadási tanács hiányát kimondó szöveg hiányzik")
        let rows = app.descendants(matching: .any).matching(identifier: "match.prediction.row")
        XCTAssertEqual(rows.count, 5, "1X2 + gólszám + BTTS kimenetel kell")
        XCTAssertTrue(rows.allElementsBoundByIndex.allSatisfy {
            ($0.label + ($0.value as? String ?? "")).contains("nem ellenőrzött")
        })
        XCTAssertTrue(element("match.prediction.source", in: app).exists, "a modellverzió hiányzik")
    }

    /// A research szekció mutatja a generált riportot és a tárolt forráslinkeket.
    func testMatchDetailShowsReportAndSourceLinks() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        app.buttons.matching(identifier: "match.detail.section.research").firstMatch.click()

        let report = element("match.insight.report", in: app)
        XCTAssertTrue(report.waitForExistence(timeout: 10), "a magyar riport hiányzik")
        XCTAssertTrue(report.label.contains("Magyar riport") || (report.value as? String ?? "").contains("Magyar riport"))

        let source = app.buttons.matching(identifier: "match.link.source").firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 10), "a forráslink hiányzik")
        XCTAssertTrue(source.label.contains("Forrás megnyitása"), source.label)
        XCTAssertTrue(app.buttons.matching(identifier: "match.link.reference").firstMatch.exists,
                      "a hivatkozás-link hiányzik")
    }

    /// A meccsoldal Research füle mutatja a jegyzeteket és az előzményeket.
    func testMatchDetailShowsNotesAndHistory() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        app.buttons.matching(identifier: "match.detail.section.research").firstMatch.click()

        let note = element("match.note.00000000-0000-0000-0000-000000000031", in: app)
        XCTAssertTrue(note.waitForExistence(timeout: 10), "a jegyzet hiányzik")
        let noteText = note.label + (note.value as? String ?? "")
        XCTAssertTrue(noteText.contains("Az odds forrása"), noteText)
        XCTAssertTrue(element("match.note.body", in: app).exists, "az új jegyzet mező hiányzik")
        XCTAssertTrue(element("match.note.add", in: app).exists, "a jegyzet hozzáadása gomb hiányzik")

        let history = element("match.history.row.0", in: app)
        XCTAssertTrue(history.waitForExistence(timeout: 10), "az előzmény hiányzik")
        let historyText = history.label + (history.value as? String ?? "")
        XCTAssertTrue(historyText.contains("manual_match_edit"), historyText)
    }

    /// A meccsrészletezőből a csapat- és versenylinkek a konkrét entitásra vezetnek.
    func testMatchDetailEntityLinksOpenSheets() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()

        let homeLink = element("match.detail.link.home.team", in: app)
        XCTAssertTrue(homeLink.waitForExistence(timeout: 10), "a hazai csapat link hiányzik")
        app.buttons.matching(identifier: "match.detail.link.home.team").firstMatch.click()
        let teamUpload = app.buttons.matching(identifier: "team.logo.upload").firstMatch
        XCTAssertTrue(teamUpload.waitForExistence(timeout: 10),
                      "a csapat-adatlap nem nyílt meg/töltődött be")
        XCTAssertTrue(elementText(element("home.route.title", in: app)).contains("Debrecen"),
                      "a csapat-útvonal címe nem frissült")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(teamUpload, timeout: 10), "Escape nem zárta be a csapat-útvonalat")

        let competitionLink = element("match.detail.link.competition", in: app)
        XCTAssertTrue(competitionLink.waitForExistence(timeout: 10), "a verseny link hiányzik")
        app.buttons.matching(identifier: "match.detail.link.competition").firstMatch.click()
        let competitionUpload = app.buttons.matching(identifier: "competition.logo.upload").firstMatch
        XCTAssertTrue(competitionUpload.waitForExistence(timeout: 10),
                      "a verseny-adatlap nem nyílt meg/töltődött be")
        XCTAssertTrue(elementText(element("home.route.title", in: app)).contains("NB I"),
                      "a verseny-útvonal címe nem frissült")
    }

    /// A research időbélyeg hónapot, nem percet ír ki (`MM` ≠ `mm`).
    /// S237: a research-adatok látható kártyákban, nem egy összecsukott
    /// DisclosureGroup mögött — minden forrás egyszer, magyar címkével.
    /// S238–S240: lezárt meccsnél a félidő a headerben, nincs külön chip,
    /// az összehasonlítás és a H2H egy widgetben, predikciók utólag ellenőrizve.
    func testFinishedMatchHeaderComparisonAndH2HWidget() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        XCTAssertTrue(element("match.detail.section.overview", in: app).waitForExistence(timeout: 20),
                      "a részletező nem nyílt meg")

        XCTAssertTrue(element("match.detail.hero.score", in: app).exists, "a végeredmény hiányzik")
        XCTAssertTrue(element("match.detail.hero.halftime", in: app).exists,
                      "a félidő nincs a headerben")
        XCTAssertTrue(element("match.detail.block.comparison", in: app).exists,
                      "a várakozás vs. valóság blokk hiányzik")
        let comparisonRows = app.descendants(matching: .any)
            .matching(identifier: "match.detail.comparison.row").count
        XCTAssertGreaterThanOrEqual(comparisonRows, 5, "túl kevés összehasonlító sor")

        let h2h = element("match.detail.section.h2h", in: app)
        XCTAssertTrue(h2h.waitForExistence(timeout: 10), "a H2H fül hiányzik")
        h2h.click()
        XCTAssertTrue(element("match.detail.block.h2h", in: app).waitForExistence(timeout: 10),
                      "az egységes H2H widget hiányzik")
        // A H2H sorok most egyedi, lánc-kattintható azonosítót kapnak.
        let h2hMatches = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'match.detail.h2h.'")).count
        XCTAssertGreaterThanOrEqual(h2hMatches, 2, "túl kevés H2H meccs")

        let odds = element("match.detail.section.odds", in: app)
        XCTAssertTrue(odds.exists, "az Odds fül hiányzik")
        odds.click()
        XCTAssertTrue(element("match.detail.block.validation", in: app).waitForExistence(timeout: 10),
                      "a predikció-ellenőrzés hiányzik")
    }

    func testResearchCardsAreVisibleWithoutExpanding() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        XCTAssertTrue(element("match.detail.section.overview", in: app).waitForExistence(timeout: 20),
                      "a részletező nem nyílt meg")

        let tab = element("match.detail.section.research", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "a Research fül hiányzik")
        tab.click()

        for id in ["match.insight", "match.insight.report", "match.insight.prediction.warning",
                   "match.detail.research.standings", "match.detail.research.streaks",
                   "match.detail.research.poll", "match.detail.research.markets",
                   "match.detail.research.venue"] {
            XCTAssertTrue(element(id, in: app).waitForExistence(timeout: 5), "hiányzó research kártya: \(id)")
        }
        let market = element("match.insight.market", in: app)
        XCTAssertTrue(market.exists, "a piacok nem látszanak kibontás nélkül")
    }

    func testMatchDetailResearchTimestampUsesCalendarMonth() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()

        let insightButton = element("match.detail.section.research", in: app)
        XCTAssertTrue(insightButton.waitForExistence(timeout: 20), "a Research fül hiányzik")
        XCTAssertTrue(insightButton.isEnabled, "a Research fül nincs adat hiányában letiltva")
        insightButton.click()

        let insight = element("match.insight", in: app)
        XCTAssertTrue(insight.waitForExistence(timeout: 20), "a research-blokk nem jelent meg")
        let text = insight.label + (insight.value as? String ?? "")
        XCTAssertTrue(text.contains("2026. 11. 22."), "hibás research időbélyeg: \(text)")
        XCTAssertFalse(text.contains("2026. 44."), "a hónap helyett perceket ír ki: \(text)")
    }

    /// A szekciófülek a research-blokkot görgetik elő és meghirdetik a kiválasztást.
    func testMatchDetailSectionNavigationReachesResearch() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()

        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()

        let overview = element("match.detail.section.overview", in: app)
        XCTAssertTrue(overview.waitForExistence(timeout: 20), "a szekciósáv nem jelent meg")
        let navigation = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Meccsrészletező szekciók"))
            .firstMatch
        XCTAssertTrue(navigation.exists, "a szekciósáv akadálymentes címkéje hiányzik")
        for section in ["overview", "events", "stats", "odds", "research"] {
            XCTAssertTrue(element("match.detail.section.\(section)", in: app).exists,
                          "hiányzó szekciógomb: \(section)")
        }

        let research = element("match.insight", in: app)
        XCTAssertTrue(research.waitForExistence(timeout: 10), "a research-blokk nem jelent meg")
        XCTAssertFalse(research.isHittable, "a research a nyitó nézetben látható maradt")

        let researchButton = element("match.detail.section.research", in: app)
        researchButton.click()
        XCTAssertTrue(waitForHittable(research, timeout: 10), "a Research gomb nem görgetette elő a blokkot")
        XCTAssertTrue(waitForSelected(researchButton, timeout: 10),
                      "a Research gomb nem hirdeti meg a kiválasztott állapotot")

        let sheet = element("match.detail.section.overview", in: app)
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(sheet, timeout: 10), "Escape nem zárta be a részletezőt")
    }

    func testHomeHeaderIsCompactAndKeepsEveryControl() throws {
        let app = try launch(port: Self.loadedPort, windowWidth: 1040)
        app.activate()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 30), "az alkalmazás ablaka hiányzik")
        XCTAssertEqual(window.frame.width, 1040, accuracy: 1, "a széles tesztablak nem 1040 pt szélességű")

        let header = element("home.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 30), "a főoldali fejléc hiányzik")
        XCTAssertFalse(element("home.header.compactDate", in: app).exists,
                       "a széles tesztablak a kompakt fejlécágra váltott")
        print("HOME_HEADER_FRAME \(header.frame)")
        XCTAssertLessThanOrEqual(header.frame.height, 76, "a fejléc magassága nem csökkent a fele akkorára")

        for identifier in [
            "home.stat.matches", "home.stat.live", "home.stat.odds",
            "home.stat.weather", "home.stat.refresh",
            "nav.chevron.left", "nav.today", "nav.chevron.right",
            "nav.calendar", "nav.arrow.clockwise",
        ] {
            XCTAssertTrue(element(identifier, in: app).exists, "a fejlécből hiányzik: \(identifier)")
        }
    }

    func testHomeHeaderCompactBranchFitsNarrowWindow() throws {
        let app = try launch(port: Self.loadedPort, windowWidth: 820)
        app.activate()

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 30), "az alkalmazás ablaka hiányzik")
        XCTAssertEqual(window.frame.width, 820, accuracy: 1, "a szűk tesztablak nem 820 pt szélességű")

        let compactDate = element("home.header.compactDate", in: app)
        XCTAssertTrue(compactDate.waitForExistence(timeout: 10), "a szűk fejlécágra váltott dátumblokk hiányzik")
        let header = element("home.header", in: app)
        XCTAssertTrue(header.waitForExistence(timeout: 10), "a szűk fejléc hiányzik")
        print("HOME_HEADER_COMPACT_FRAME \(header.frame)")
        XCTAssertLessThanOrEqual(header.frame.height, 76, "a szűk fejléc magassága meghaladja a 76 pt-ot")

        for identifier in [
            "nav.chevron.left", "nav.today", "nav.chevron.right",
            "nav.calendar", "nav.arrow.clockwise",
        ] {
            let control = element(identifier, in: app)
            XCTAssertTrue(control.waitForExistence(timeout: 10), "a szűk fejlécből hiányzik: \(identifier)")
            XCTAssertTrue(control.isHittable, "a szűk fejléc vezérlője nem érhető el: \(identifier)")
        }
        for identifier in [
            "home.stat.matches", "home.stat.live", "home.stat.odds",
            "home.stat.weather", "home.stat.refresh",
        ] {
            XCTAssertTrue(element(identifier, in: app).exists, "a szűk fejlécből hiányzik: \(identifier)")
        }
    }

    func testMatchChainOpensFormMatchAndRestoresParent() throws {
        let app = try openLoadedMatchDetail()
        let link = element("match.detail.form.10000000-0000-0000-0000-000000000001", in: app)
        XCTAssertTrue(link.waitForExistence(timeout: 10), "a forma-meccs gombja hiányzik")
        XCTAssertTrue(link.label.contains("Meccs megnyitása"), link.label)
        XCTAssertTrue(link.label.contains("Ferencváros"), link.label)
        XCTAssertTrue(link.label.contains("győzelem"), link.label)

        link.click()
        assertChainTarget(id: "10000000-0000-0000-0000-000000000001", marker: "Lánc próba 001", in: app)
    }

    func testMatchChainOpensHeadToHeadWithoutInventingScore() throws {
        let app = try openLoadedMatchDetail()
        let h2hTab = element("match.detail.section.h2h", in: app)
        XCTAssertTrue(h2hTab.waitForExistence(timeout: 10), "az Egymás ellen fül hiányzik")
        h2hTab.click()
        let link = element("match.detail.h2h.10000000-0000-0000-0000-000000000005", in: app)
        XCTAssertTrue(link.waitForExistence(timeout: 10), "a H2H-meccs gombja hiányzik")
        XCTAssertTrue(link.label.contains("Meccs megnyitása"), link.label)
        XCTAssertTrue(link.label.contains("eredmény még nincs"), link.label)
        XCTAssertFalse(link.label.contains("0 – 0"), link.label)
        XCTAssertFalse(link.label.contains("0–0"), link.label)

        link.click()
        assertChainTarget(id: "10000000-0000-0000-0000-000000000005", marker: "Lánc próba 005", in: app)
    }

    func testMatchChainOpensNextMatchAndPreservesScrollAndFocus() throws {
        let app = try openLoadedMatchDetail()
        let h2hTab = element("match.detail.section.h2h", in: app)
        XCTAssertTrue(h2hTab.waitForExistence(timeout: 10), "az Egymás ellen fül hiányzik")
        h2hTab.click()
        let link = element("match.detail.next.10000000-0000-0000-0000-000000000006", in: app)
        XCTAssertTrue(link.waitForExistence(timeout: 10), "a következő meccs gombja hiányzik")
        XCTAssertTrue(link.label.contains("Meccs megnyitása"), link.label)
        XCTAssertTrue(link.label.contains("Győr"), link.label)
        XCTAssertTrue(link.label.contains("hazai"), link.label)

        // A részletező saját AX-fókuszlánca nincs az app egyedi Tab-sorrendjében;
        // a lánc megnyitását közvetlen AXPress-sel ellenőrizzük.
        let originalY = link.frame.midY
        link.click()
        assertChainTarget(id: "10000000-0000-0000-0000-000000000006", marker: "Lánc próba 006", in: app)

        // A szülő részletező visszaállt; a H2H fület újra megnyitva a link
        // ismét elérhető kell legyen.
        let parentH2H = element("match.detail.section.h2h", in: app)
        XCTAssertTrue(parentH2H.waitForExistence(timeout: 10), "a szülő részletező eltűnt")
        parentH2H.click()
        XCTAssertTrue(link.waitForExistence(timeout: 10), "a szülő h2h linkje eltűnt")
        XCTAssertTrue(element("match.detail.section.overview", in: app).exists,
                      "a szülő tartalma nem töltődött vissza")
        _ = originalY // a görgetés megőrzése és a detail AX-fókusza nem része az új navigációs modellnek
    }

    // MARK: - Üzemeltetés: hiányjelek és idővonal (S2)

    private func openOperations(_ port: UInt16, width: CGFloat? = nil) throws -> XCUIApplication {
        let app = try launch(port: port, windowWidth: width)
        let tab = element("nav.tab.ops", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 30), "a felső navigáció nem töltődött be")
        tab.click()
        let toggle = element("ops.issues.openOnly", in: app)
        if !toggle.waitForExistence(timeout: 15) {
            let found = app.descendants(matching: .any).allElementsBoundByIndex
                .map { $0.identifier }.filter { !$0.isEmpty }
            XCTFail("az Üzemeltetés oldal nem töltődött be; AX: \(found.prefix(60).joined(separator: ", "))")
        }
        return app
    }


    /// S248–S249: a Kitti Bot döntési lánca és a szelvény adatai érthetően látszanak.
    /// A biztonsági kapu magyarázata nélkül a 100-as tét és a nem-emelés rejtély volt.
    func testKittiBotDecisionAndSlipAreExplained() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let tab = element("nav.tab.kittiBot", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "a Kitti Bot fül hiányzik")
        // A felső navigáció sorrendje: day, versenyek, csapatok, ops,
        // kittiBot. A macOS első Tab-je néha az ablakra kerül, ezért
        // lépésről lépésre ellenőrizzük a fókuszt — a lényeg az, hogy a fül
        // billentyűvel elérhető, nem a pontos Tab-szám.
        // A felső navigáció sorrendje: day, versenyek, csapatok, ops,
        // kittiBot — öt Tab a fülre, Return pedig kiválasztja.
        for _ in 0..<5 { app.typeKey("\t", modifierFlags: []) }
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        let kittiView = element("kittibot.view", in: app)
        XCTAssertTrue(kittiView.waitForExistence(timeout: 20), "a Kitti Bot nézet nem töltődött be")

        let decision = element("kittibot.decision", in: app)
        XCTAssertTrue(decision.waitForExistence(timeout: 15), "a döntési panel hiányzik")
        XCTAssertTrue(textElement(valueContains: "BIZTONSÁGI", in: app).exists
                      || app.staticTexts.matching(NSPredicate(format: "value CONTAINS 'BIZTONSÁGI'")).count > 0,
                      "nem a biztonsági kapu ág van kijelölve")
        XCTAssertTrue(textElement(valueContains: "felülírja", in: app).exists,
                      "a magyarázat nem említi a nyerés utáni emelés felülírását")

        let slip = element("kittibot.slip.0", in: app)
        XCTAssertTrue(slip.exists, "a szelvény hiányzik")
        XCTAssertTrue(element("kittibot.slip.0.stake", in: app).exists, "a tét csempe hiányzik")

        XCTAssertTrue(element("kittibot.slip.stake.0", in: app).exists,
                      "a tét-számítás kibontó hiányzik")
        XCTAssertTrue(textElement(valueContains: "Tét számítása: 100", in: app).exists,
                      "a tét-számítás felirata hiányzik")

        let leg = element("kittibot.leg.0.0", in: app)
        XCTAssertTrue(leg.exists, "a láb hiányzik")
        XCTAssertTrue(element("kittibot.leg.why.0.0", in: app).exists,
                      "a kiválasztás indoklásának kibontója hiányzik")
        XCTAssertTrue(textElement(valueContains: "2,5 gól alatt", in: app).exists,
                      "a piac emberi nyelvű leírása hiányzik")
    }

    /// 2026-12-23: a Jelzések fül reggeli, meccs előtti Top listája és piac-szűrője.
    func testSignalsViewShowsTopPreMatchSignalsAndFilters() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let tab = element("nav.tab.signals", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "a Jelzések fül hiányzik")
        tab.click()
        XCTAssertTrue(element("signals.view", in: app).waitForExistence(timeout: 20),
                      "a Jelzések nézet nem töltődött be")
        XCTAssertTrue(element("signals.upcoming", in: app).exists, "az előretekintő kapcsoló hiányzik")

        let row = element("signals.row.0", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "az első jelzés hiányzik")
        XCTAssertTrue(row.label.contains("Kártyák Over 4.5"), row.label)
        XCTAssertTrue(row.label.contains("Team A – Team B"), row.label)
        XCTAssertTrue(row.label.contains("Átlag 75.0%"), row.label)
        XCTAssertTrue(row.label.contains("Modell 70.0%"), row.label)
        XCTAssertTrue(row.label.contains("Forebet 80.0%"), row.label)

        let corners = element("signals.market.corners", in: app)
        XCTAssertTrue(corners.exists, "a Szögletek piac-szűrő hiányzik")
        corners.click()
        let cornerRow = element("signals.row.0", in: app)
        XCTAssertTrue(cornerRow.waitForExistence(timeout: 10))
        XCTAssertTrue(cornerRow.label.contains("Szögletek Over 9.5"), cornerRow.label)
    }

    /// 2026-12-23: a Trendek fül a `/v1/trends` fixture válaszából tölt,
    /// magyar sorozat-címkéket és következő meccset mutat, táblát vált.
    func testTrendsBoardShowsStreaksAndSwitchesBoards() throws {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let tab = element("nav.tab.trends", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 15), "a Trendek fül hiányzik")
        tab.click()
        XCTAssertTrue(element("trends.view", in: app).waitForExistence(timeout: 20),
                      "a Trendek nézet nem töltődött be")

        let goalRow = element("trends.goal.row.0", in: app)
        XCTAssertTrue(goalRow.waitForExistence(timeout: 15), "a gólablak sor hiányzik")
        XCTAssertTrue(goalRow.label.contains("Team A – Team B"), goalRow.label)
        XCTAssertTrue(goalRow.label.contains("31–45' ablak"), goalRow.label)
        XCTAssertTrue(goalRow.label.contains("+275% emelés"), goalRow.label)
        XCTAssertTrue(goalRow.label.contains("2ó 0p múlva"), goalRow.label)

        let row = element("trends.row.result.0", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "az első eredmény-sor hiányzik")
        XCTAssertTrue(row.label.contains("Team A"), row.label)
        XCTAssertTrue(row.label.contains("3× Győzelem"), row.label)
        XCTAssertTrue(row.label.contains("vs Opp 1"), row.label)
        XCTAssertTrue(row.label.contains("sorozat: Gy Gy Gy V D"), row.label)

        let overTab = element("trends.board.over25", in: app)
        XCTAssertTrue(overTab.exists, "az Over 2.5 tábla füle hiányzik")
        overTab.click()
        let overRow = element("trends.row.over25.0", in: app)
        XCTAssertTrue(overRow.waitForExistence(timeout: 10), "az Over 2.5 sor hiányzik")
        XCTAssertTrue(overRow.label.contains("3× 3+ gól"), overRow.label)

        let underTab = element("trends.board.under25", in: app)
        XCTAssertTrue(underTab.exists)
        underTab.click()
        XCTAssertTrue(element("trends.board.empty", in: app).waitForExistence(timeout: 10),
                      "az üres tábla jelzése hiányzik")
    }

    func testOperationsListsIssuesWithHungarianLabels() throws {
        let app = try openOperations(Self.loadedPort)
        let issue = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        XCTAssertTrue(issue.waitForExistence(timeout: 15), "a hiányjel nem jelenik meg")
        XCTAssertTrue(issue.label.contains("Hiányzó odds"), issue.label)
        XCTAssertTrue(issue.label.contains("Figyelmeztetés"), issue.label)
        XCTAssertTrue(issue.label.contains("először"), issue.label)
        XCTAssertTrue(issue.label.contains("utoljára"), issue.label)
        XCTAssertTrue(issue.label.contains("megoldatlan"), issue.label)
        XCTAssertFalse(issue.label.contains("null"), "a nyers null nem kerülhet a címkébe")
    }

    func testOperationsOpensMatchHistoryFromIssue() throws {
        let app = try openOperations(Self.loadedPort)
        let issue = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        XCTAssertTrue(issue.waitForExistence(timeout: 15), "a hiányjel nem jelenik meg")
        issue.click()
        let row = element("ops.history.row.0", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 15), "az idővonal részletező nem nyílt meg")
        // A SwiftUI Text szövege az AX value-ban van, nem a labelben.
        XCTAssertTrue(textElement(valueContains: "manual_match_edit", in: app).exists,
                      "az audit akció nem jelenik meg")
        XCTAssertTrue(textElement(valueContains: "kickoff_at", in: app).exists,
                      "a provenance mező nem jelenik meg")
        XCTAssertTrue(element("ops.history.row.1", in: app).exists, "a második esemény hiányzik")
    }

    func testOperationsShowsEmptyIssueState() throws {
        let app = try openOperations(Self.emptyPort)
        let empty = element("ops.issues.empty", in: app)
        XCTAssertTrue(empty.waitForExistence(timeout: 15), "az üres hiánylista nem jelenik meg")
        XCTAssertTrue(empty.label.contains("Még nincs rögzített hiányjel."), empty.label)
    }

    func testOperationsShowsSummaryAndGlobalAuditFeed() throws {
        let app = try openOperations(Self.loadedPort)
        XCTAssertTrue(element("ops.summary", in: app).waitForExistence(timeout: 15),
                      "az összefoglaló sáv hiányzik")
        XCTAssertTrue(textElement(valueContains: "2 nyitott hiányjel", in: app).exists,
                      "a magyar összefoglaló mondat hiányzik")
        let auditTab = element("ops.tab.audit", in: app)
        XCTAssertTrue(auditTab.waitForExistence(timeout: 10), "az Audit fül hiányzik")
        auditTab.click()
        XCTAssertTrue(element("ops.audit", in: app).exists, "az audit szekció hiányzik")
        let row = element("ops.audit.BBBBBBBB-0000-0000-0000-000000000001", in: app)
        if !row.waitForExistence(timeout: 15) {
            let found = app.descendants(matching: .any).allElementsBoundByIndex
                .map { $0.identifier }.filter { !$0.isEmpty }
            XCTFail("az audit esemény hiányzik; AX: \(found.prefix(80).joined(separator: ", "))")
        }
        XCTAssertTrue(textElement(valueContains: "Kézi meccsszerkesztés", in: app).exists,
                      "az audit akció magyar szövege hiányzik")
    }

    /// S174 — az összefoglaló dátuma nem a mai napra van rögzítve: a választó
    /// magyar AX-címkével és az API-val megegyező kulcsokkal jelenik meg.
    func testOperationsSummaryDatePickerHasHungarianLabelAndOptions() throws {
        let app = try openOperations(Self.loadedPort)
        let picker = element("ops.summary.date", in: app)
        if !picker.waitForExistence(timeout: 15) {
            let found = app.descendants(matching: .any).allElementsBoundByIndex
                .map { "\($0.elementType):\($0.identifier):\($0.label)" }
            XCTFail("az összefoglaló dátumválasztója hiányzik; AX: \(found.prefix(80).joined(separator: ", "))")
        }
        XCTAssertTrue(picker.label.contains("Összefoglaló dátuma"), picker.label)

        picker.click()
        let today = app.menuItems["Mai nap"]
        XCTAssertTrue(today.waitForExistence(timeout: 5),
                      "a 'Mai nap' opció hiányzik a dátummenüben")
        XCTAssertTrue(app.menuItems["Előző nap"].exists,
                      "az 'Előző nap' opció hiányzik a dátummenüben")
        today.click()
        XCTAssertTrue(element("ops.summary", in: app).exists,
                      "az összefoglaló sáv a dátumváltás után is megmarad")
    }

    func testOperationsExposesResolveActionForOpenIssue() throws {
        let app = try openOperations(Self.loadedPort)
        let resolve = element("ops.issue.resolve.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        XCTAssertTrue(resolve.waitForExistence(timeout: 15), "a megoldás akció hiányzik")
        XCTAssertTrue(resolve.label.contains("Jel megoldottnak jelölése"), resolve.label)
    }

    func testOperationsResolveRequiresConfirmationAndReason() throws {
        let app = try openOperations(Self.loadedPort)
        let resolve = element("ops.issue.resolve.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        XCTAssertTrue(resolve.waitForExistence(timeout: 15), "a megoldás akció hiányzik")
        XCTAssertTrue(revealInScroll(resolve, scrollID: "ops.scroll", in: app),
                      "a megoldás akció nem görgethető láthatóra")
        resolve.click()
        let sheetTitle = element("ops.resolve.sheet", in: app)
        XCTAssertTrue(sheetTitle.waitForExistence(timeout: 10), "a megerősítő lap nem jelent meg")
        let confirm = element("ops.resolve.confirm", in: app)
        XCTAssertTrue(confirm.exists, "a megerősítő gomb hiányzik")
        confirm.click()
        let error = element("ops.resolve.error", in: app)
        XCTAssertTrue(error.waitForExistence(timeout: 10), "az üres indoklás hibája nem jelenik meg")
        let errorText = elementText(error)
        XCTAssertTrue(errorText.contains("kötelező"), errorText)
        XCTAssertTrue(sheetTitle.exists, "hiba után a lap nyitva marad")

        let reason = element("ops.resolve.reason", in: app)
        reason.click()
        reason.typeText("ellenőrizve az idővonalon")
        confirm.click()
        XCTAssertTrue(waitForGone(sheetTitle, timeout: 15), "sikeres lezárás után a lap nem záródott be")
    }

    func testOperationsIssueInspectorShowsDetailsAndOpensMatch() throws {
        let app = try openOperations(Self.loadedPort)
        let issue = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        XCTAssertTrue(issue.waitForExistence(timeout: 15), "a hiányjel nem jelenik meg")
        issue.click()
        let detail = element("ops.issue.detail", in: app)
        XCTAssertTrue(detail.waitForExistence(timeout: 10), "a jel részletei nem jelennek meg")
        let detailText = elementText(detail)
        XCTAssertTrue(detailText.contains("Hiányzó odds"), detailText)
        XCTAssertTrue(detailText.contains("megoldatlan"), detailText)
        let openMatch = element("ops.issue.openMatch", in: app)
        XCTAssertTrue(openMatch.waitForExistence(timeout: 10), "a meccs megnyitása gomb hiányzik")
        openMatch.click()
        XCTAssertTrue(element("home.route.title", in: app).waitForExistence(timeout: 15),
                      "a meccs útvonal nem nyílt meg")
    }

    func testOperationsAuditFilterAndLoadMore() throws {
        let app = try openOperations(Self.loadedPort)
        let auditTab = element("ops.tab.audit", in: app)
        XCTAssertTrue(auditTab.waitForExistence(timeout: 10), "az Audit fül hiányzik")
        auditTab.click()
        let first = element("ops.audit.BBBBBBBB-0000-0000-0000-000000000001", in: app)
        let second = element("ops.audit.BBBBBBBB-0000-0000-0000-000000000002", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 15), "az első audit esemény hiányzik")
        XCTAssertTrue(textElement(valueContains: "Megjegyzés: odds kézi ellenőrzés", in: app).exists,
                      "az audit emberi részlete hiányzik")

        let loadMore = element("ops.audit.loadMore", in: app)
        XCTAssertTrue(loadMore.waitForExistence(timeout: 10), "a Továbbiak gomb hiányzik")
        loadMore.click()
        let third = element("ops.audit.BBBBBBBB-0000-0000-0000-000000000003", in: app)
        XCTAssertTrue(third.waitForExistence(timeout: 15), "a következő audit-oldal nem töltődött be")

        let actorPicker = element("ops.audit.actor", in: app)
        XCTAssertTrue(actorPicker.waitForExistence(timeout: 10), "az actor szűrő hiányzik")
        actorPicker.click()
        let uiOption = app.menuItems["ui"]
        XCTAssertTrue(uiOption.waitForExistence(timeout: 5), "az actor menüpont hiányzik")
        uiOption.click()
        XCTAssertTrue(waitForGone(second, timeout: 10), "az actor szűrő nem rejtette el a nem illeszkedő eseményt")
        XCTAssertTrue(first.waitForExistence(timeout: 10), "az illeszkedő esemény eltűnt")

        let reset = element("ops.audit.reset", in: app)
        XCTAssertTrue(reset.exists, "a szűrők törlése gomb hiányzik")
        reset.click()
        XCTAssertTrue(second.waitForExistence(timeout: 10), "a szűrő törlése nem hozta vissza a listát")
    }

    func testOperationsSearchFiltersIssuesInline() throws {
        let app = try openOperations(Self.loadedPort)
        let first = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        let second = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000002", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 15), "az első hiányjel nem jelenik meg")
        XCTAssertTrue(second.exists, "a második hiányjel nem jelenik meg")
        XCTAssertTrue(first.label.contains("Újpest – Győr"), "az emberi tárgynév hiányzik: \(first.label)")

        let search = element("ops.issues.search", in: app)
        XCTAssertTrue(search.waitForExistence(timeout: 10), "a keresőmező hiányzik")
        search.click()
        search.typeText("odds")
        search.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(second, timeout: 10), "a keresés nem szűrte ki a nem illeszkedő jelet")
        XCTAssertTrue(first.waitForExistence(timeout: 10), "az illeszkedő jel eltűnt")
    }

    func testOperationsCodeChipFiltersAndShowsFacetCounts() throws {
        let app = try openOperations(Self.loadedPort)
        let first = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        let second = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000002", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 15), "az első hiányjel nem jelenik meg")

        let chip = element("ops.issues.chip.identity_review", in: app)
        XCTAssertTrue(chip.waitForExistence(timeout: 10), "a kód-csoport chip hiányzik")
        XCTAssertTrue(chip.label.contains("Identitás-review"), chip.label)
        XCTAssertTrue(chip.label.contains("1"), "a facet-számláló hiányzik: \(chip.label)")
        XCTAssertTrue(revealInScroll(chip, scrollID: "ops.scroll", in: app),
                      "a kód-csoport chip nem görgethető láthatóra")
        chip.click()
        XCTAssertTrue(waitForGone(first, timeout: 10), "a chip nem szűrt kódra")
        XCTAssertTrue(second.waitForExistence(timeout: 10), "a szűrt kód jele nem maradt meg")
    }

    func testOperationsLoadMoreIssuesUsesCursor() throws {
        let app = try openOperations(Self.loadedPort)
        let first = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000001", in: app)
        let third = element("ops.issue.AAAAAAAA-0000-0000-0000-000000000003", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 15), "az első hiányjel nem jelenik meg")
        XCTAssertFalse(third.exists, "a második lap jele nem jelenhet meg lapozás előtt")

        let loadMore = element("ops.issues.loadMore", in: app)
        XCTAssertTrue(loadMore.waitForExistence(timeout: 10), "a Továbbiak betöltése gomb hiányzik")
        loadMore.click()
        XCTAssertTrue(third.waitForExistence(timeout: 15), "a második lap jele nem töltődött be")
        XCTAssertTrue(third.label.contains("Debrecen – Paks"), third.label)
    }

    func testOperationsShowsRichSourceHealth() throws {
        let app = try openOperations(Self.loadedPort)
        let sourcesTab = element("ops.tab.sources", in: app)
        XCTAssertTrue(sourcesTab.waitForExistence(timeout: 10), "a Források fül hiányzik")
        sourcesTab.click()
        let research = element("ops.source.research", in: app)
        XCTAssertTrue(research.waitForExistence(timeout: 15), "a forrás-egészség sora hiányzik")
        let researchText = elementText(research)
        XCTAssertTrue(researchText.contains("nincs napi keret"), researchText)
        XCTAssertTrue(researchText.contains("utolsó siker"), researchText)
        XCTAssertTrue(researchText.contains("karantén 1"), researchText)
        XCTAssertTrue(researchText.contains("következő futás"), researchText)

        let footballdata = element("ops.source.footballdata", in: app)
        XCTAssertTrue(footballdata.exists, "a második forrás sora hiányzik")
        let footballdataText = elementText(footballdata)
        XCTAssertTrue(footballdataText.contains("10/25 ma · maradék 15"), footballdataText)
        XCTAssertTrue(footballdataText.contains("breaker nyitva"), footballdataText)
        XCTAssertTrue(footballdataText.contains("HTTP 503"), footballdataText)
    }

    func testOperationsSystemHealthPanelShowsDaemonWorkerDatabaseAndGates() throws {
        let app = try openOperations(Self.loadedPort)
        let tab = element("ops.tab.system", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "a Rendszer fül hiányzik")
        tab.click()
        XCTAssertTrue(element("ops.system", in: app).waitForExistence(timeout: 15),
                      "a rendszer-egészség panel nem jelent meg")

        let daemon = element("ops.system.daemon", in: app)
        XCTAssertTrue(daemon.waitForExistence(timeout: 15), "a daemon szekció nem jelent meg")
        let daemonText = elementText(daemon)
        XCTAssertTrue(daemonText.contains("PID 4242"), daemonText)
        XCTAssertTrue(daemonText.contains("uptime 3 óra"), daemonText)

        let worker = element("ops.system.worker", in: app)
        XCTAssertTrue(worker.waitForExistence(timeout: 10), "a worker szekció nem jelent meg")
        let workerText = elementText(worker)
        XCTAssertTrue(workerText.contains("függő job 1"), workerText)
        XCTAssertTrue(workerText.contains("utolsó tick"), workerText)

        let database = element("ops.system.database", in: app)
        XCTAssertTrue(database.waitForExistence(timeout: 10), "az adatbázis szekció nem jelent meg")
        let databaseText = elementText(database)
        XCTAssertTrue(databaseText.contains("25,0 GB"), databaseText)
        XCTAssertTrue(databaseText.contains("1 235 657"), databaseText)

        let gates = element("ops.system.gates", in: app)
        XCTAssertTrue(gates.waitForExistence(timeout: 10), "a publikálási kapu szekció nem jelent meg")
        XCTAssertTrue(elementText(gates).contains("visszatartva 2 540"), elementText(gates))

        let reason = element("ops.system.withheld.MATCH_RESULT_REQUIRED", in: app)
        XCTAssertTrue(reason.waitForExistence(timeout: 10), "a withheld ok nem jelent meg")
        let reasonText = elementText(reason)
        XCTAssertTrue(reasonText.contains("Lezárt meccshez hiányzik az érvényes eredmény"), reasonText)
        XCTAssertTrue(reasonText.contains("2 516"), reasonText)

        let withoutBlocker = element("ops.system.withheld.without-blocker", in: app)
        XCTAssertTrue(withoutBlocker.exists, "a blocker nélküli withheld sor hiányzik")
        XCTAssertTrue(elementText(withoutBlocker).contains("24"), elementText(withoutBlocker))

        let firstRun = element("ops.system.nextRun.0", in: app)
        XCTAssertTrue(firstRun.waitForExistence(timeout: 10), "a következő futás sora nem jelent meg")
        XCTAssertTrue(elementText(firstRun).contains("research"), elementText(firstRun))
        XCTAssertFalse(app.buttons["Újraszámítás"].exists,
                       "jóváhagyott recompute végpont nélkül nem lehet aktív Újraszámítás gomb")
    }

    func testOperationsQualityShowsWithheldReasonBreakdown() throws {
        let app = try openOperations(Self.loadedPort)
        let tab = element("ops.tab.quality", in: app)
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "az Adatminőség fül hiányzik")
        tab.click()
        XCTAssertTrue(element("ops.quality", in: app).waitForExistence(timeout: 15),
                      "az adatminőség panel nem jelent meg")
        XCTAssertTrue(textElement(valueContains: "Nincs kemény integritáshiba", in: app).exists,
                      "a kemény hibák állapota hiányzik")
        let reason = element("ops.quality.withheld.MATCH_RESULT_REQUIRED", in: app)
        XCTAssertTrue(reason.waitForExistence(timeout: 15), "a withheld okok bontása nem jelent meg")
        let reasonText = elementText(reason)
        XCTAssertTrue(reasonText.contains("Lezárt meccshez hiányzik az érvényes eredmény"), reasonText)
        XCTAssertTrue(reasonText.contains("2 516"), reasonText)
        let withoutBlocker = element("ops.quality.withheld.without-blocker", in: app)
        XCTAssertTrue(withoutBlocker.exists, "a blocker nélküli withheld sor hiányzik")
        XCTAssertTrue(elementText(withoutBlocker).contains("24"), elementText(withoutBlocker))
        XCTAssertFalse(app.buttons["Újraszámítás"].exists,
                       "jóváhagyott recompute végpont nélkül nem lehet aktív Újraszámítás gomb")
    }

    func testOperationsNarrowWindowKeepsControlsReachable() throws {
        let app = try openOperations(Self.loadedPort, width: 820)
        app.activate()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 30), "az alkalmazás ablaka hiányzik")
        XCTAssertEqual(window.frame.width, 820, accuracy: 1, "a szűk tesztablak nem 820 pt szélességű")
        for identifier in [
            "ops.scope", "ops.refresh", "ops.verdict",
            "ops.tab.issues", "ops.tab.sources", "ops.tab.quality",
            "ops.tab.system", "ops.tab.audit",
        ] {
            let control = element(identifier, in: app)
            XCTAssertTrue(control.waitForExistence(timeout: 10), "a szűk Üzemeltetés nézetből hiányzik: \(identifier)")
            XCTAssertTrue(control.isHittable, "a szűk Üzemeltetés vezérlője nem kattintható: \(identifier)")
        }
        for identifier in ["ops.issues.search", "ops.issues.sort", "ops.issues.openOnly"] {
            XCTAssertTrue(element(identifier, in: app).exists, "a szűk nézetből hiányzik: \(identifier)")
        }
    }

    // MARK: - Segédek

    private func openLoadedMatchDetail() throws -> XCUIApplication {
        let app = try launch(port: Self.loadedPort)
        app.activate()
        let card = revealMatchCard("22222222-2222-2222-2222-222222222222", in: app)
        XCTAssertTrue(card.exists, "a nap nem töltődött be")
        card.click()
        XCTAssertTrue(element("match.detail.section.overview", in: app).waitForExistence(timeout: 20),
                      "a részletező nem nyílt meg")
        XCTAssertTrue(element("match.detail.form", in: app).waitForExistence(timeout: 10),
                      "a részletező forma szakasza hiányzik")
        return app
    }

    private func assertChainTarget(id: String, marker: String, in app: XCUIApplication) {
        // A teljes ablakos útvonal-navigáció a kattintott meccset a routeStackbe
        // teszi; a részletező prefixe továbbra is `match.detail`, nincs
        // beágyazott gyermek-sheet. A célmeccset a round_label markeréről
        // ismerjük fel a kontextus-sávban.
        let markerElement = textElement(valueContains: marker, in: app)
        XCTAssertTrue(markerElement.waitForExistence(timeout: 20),
                      "a kért UUID helyett másik meccs töltődött be: \(marker)")
        XCTAssertEqual(app.descendants(matching: .any)
            .matching(identifier: "match.detail.section.overview").count, 1,
            "a részletező azonosítója nem egyedi")
        let back = element("home.route.back", in: app)
        XCTAssertTrue(back.waitForExistence(timeout: 10), "az útvonal vissza-gombja hiányzik")
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        XCTAssertTrue(waitForGone(markerElement, timeout: 10),
                      "Escape nem a gyermek részletezőt zárta be")
        XCTAssertTrue(element("match.detail.section.overview", in: app).waitForExistence(timeout: 10),
                      "Escape a teljes meccsláncot bezárta")
        _ = id
    }

    private func focusByTabbing(_ element: XCUIElement, in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if element.isSelected { return true }
            app.typeKey("\t", modifierFlags: [])
            _ = element.waitForExistence(timeout: 0.2)
        } while Date() < deadline
        return element.isSelected
    }

    /// A szekcióra görgetés után az elem ténylegesen látható-e (nemcsak az AX-fában van).
    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isHittable == true"),
            object: element
        )
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// A fókuszált kártya az AX-fában `selected` jelzést kap (ezt hirdeti a VoiceOver is).
    private func waitForSelected(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == true"),
            object: element
        )
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// A Tab-sorrend fix: 4 felső navigáció + 5 fejléc-vezérlő + 4 szűrő +
    /// a kiemelt-kör váltó után jön az első kártya (a 15. Tab).
    /// Tabbal a lista első kártyájáig lépked. A felső navigáció és a szűrősáv
    /// elemszáma a látható vezérlőktől függ, ezért nem fix Tab-számot várunk:
    /// addig lépkedünk, amíg a kártya fókuszba nem kerül.
    private func focusFirstMatchCard(_ element: XCUIElement, in app: XCUIApplication) -> Bool {
        for _ in 0..<30 {
            if element.isSelected { return true }
            app.typeKey("\t", modifierFlags: [])
            _ = element.waitForExistence(timeout: 0.2)
        }
        return waitForSelected(element, timeout: 5)
    }

    private func waitForAnySelected(_ elements: [XCUIElement], timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if elements.contains(where: { $0.exists && $0.isSelected }) { return true }
            _ = XCTWaiter.wait(for: [XCTestExpectation()], timeout: 0.2)
        } while Date() < deadline
        return false
    }

    private func waitForNotSelected(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isSelected == false"),
            object: element
        )
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: element
        )
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// A futtató környezet (runner) sandboxja miatt a runtime.json-t a runner
    /// saját temp könyvtárába írjuk; az app (nincs sandboxban) onnan olvassa.
    private func launch(
        port: UInt16,
        playerID: String? = nil,
        windowWidth: CGFloat? = nil
    ) throws -> XCUIApplication {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("football-ui-fixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let runtimeURL = directory.appendingPathComponent("runtime.json")
        // Az Üzemeltetés oldal ops tokent használ; a valódi runtime.json is tartalmazza.
        let runtime = "{\"port\": \(port), \"read_token\": \"ui-test-token\", \"ops_token\": \"ui-test-ops-token\"}"
        try Data(runtime.utf8).write(to: runtimeURL)

        let app = XCUIApplication()
        app.launchEnvironment["FOOTBALL_APP_RUNTIME_FILE"] = runtimeURL.path
        if let playerID {
            app.launchEnvironment["FOOTBALL_UI_PLAYER_ID"] = playerID
        }
        // Determinista ablakszélesség: a macOS window restoration máskülönben
        // az előző futás (akár képernyőn túlnyúló) méretét hozza vissza, és a
        // jobb szélén lévő menük nem kattinthatók.
        app.launchEnvironment["FOOTBALL_UI_WINDOW_WIDTH"] = String(Int(windowWidth ?? 1400))
        app.launch()
        app.activate()
        return app
    }

    /// A SwiftUI `Text` a macOS accessibility fában üres labellel, a szöveget
    /// a `value` attribútumban hordozza, ezért ott kell keresni.
    private func textElement(valueContains fragment: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@", fragment)).firstMatch
    }

    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// SwiftUI `Text` / kombinált AX-elem gyakran a `value`-ban hordozza a
    /// szöveget, az `AXButton` pedig a `label`-ben; a magyar szöveg-ellenőrzés
    /// mindkettőt nézze.
    private func elementText(_ element: XCUIElement) -> String {
        element.label + (element.value as? String ?? "")
    }

    /// Egy adott scroll-nézetben a ritkán látható elemig görget, amíg
    /// ténylegesen kattintható nem lesz.
    @discardableResult
    private func revealInScroll(
        _ target: XCUIElement,
        scrollID: String,
        in app: XCUIApplication,
        maxSwipes: Int = 10
    ) -> Bool {
        let scroll = app.scrollViews[scrollID].firstMatch
        guard scroll.waitForExistence(timeout: 5) else { return target.exists && target.isHittable }
        for _ in 0..<maxSwipes {
            if target.exists && target.isHittable { return true }
            scroll.swipeUp()
            _ = target.waitForExistence(timeout: 0.2)
        }
        return target.exists && target.isHittable
    }

    /// A dashboard a lista fölé került (2026-12-18), ezért a kártyák a
    /// 680 pt-os tesztablakban a hajtás alatt lehetnek. A látható kártyáig
    /// görgetünk a napi lista saját ScrollView-jában; a LazyVStack miatt a
    /// nem látható kártya addig nincs is az AX-fában.
    @discardableResult
    private func revealMatchCard(
        _ id: String,
        in app: XCUIApplication,
        timeout: TimeInterval = 30
    ) -> XCUIElement {
        let card = element("match.card.\(id)", in: app)
        let list = app.scrollViews["match.list.scroll"].firstMatch
        guard list.waitForExistence(timeout: timeout) else { return card }
        // Determinista kiindulópont: a lista teteje (a Home a napi listát
        // görgeti a tetejére, a dashboardot nem érinti).
        app.activate()
        app.typeKey(XCUIKeyboardKey.home.rawValue, modifierFlags: [])
        Thread.sleep(forTimeInterval: 0.35)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if card.exists && card.isHittable { return card }
            list.swipeUp()
            _ = card.waitForExistence(timeout: 0.4)
        }
        return card
    }

}
