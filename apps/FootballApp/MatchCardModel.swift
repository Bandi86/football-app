import Foundation
import FootballAppCore

struct MatchOdds {
    let home: Double?
    let draw: Double?
    let away: Double?
    let bttsYes: Double?
    let bttsNo: Double?
    let over25: Double?
    let under25: Double?

    /// Bármely piac értéke odds adatnak számít — az 1X2 hiányozhat, miközben
    /// BTTS/OU rendelkezésre áll (pl. tipplap-forrású NB I meccsek).
    var hasAnyValue: Bool {
        [home, draw, away, bttsYes, bttsNo, over25, under25].contains { $0 != nil }
    }
}

enum Outcome {
    case home, draw, away
}

/// A kártyán megjelenő végeredmény.
struct MatchScore: Equatable {
    let home: Int
    let away: Int

    var text: String { "\(home) – \(away)" }
}

/// Egy 1X2-es odds-pill a kártyán (a nyertes kimenetel kiemelhető).
struct OddsPill: Identifiable, Equatable {
    let label: String
    let value: String
    let isWinner: Bool

    var id: String { label }
}

/// A kártya display-modellje: valós API-adatból és mintaadatból is építhető.
struct MatchCardModel: Identifiable {
    let id: String
    let home: String
    let away: String
    /// A kezdés abszolút ideje (a hiány-szűrő „lejárt, nincs eredmény" döntéséhez).
    let kickoffAt: Date
    /// A kezdés napja magyar rövid formában (pl. „nov. 20.").
    let dayLabel: String
    let time: String
    /// „exact" vagy „date_only" — utóbbinál a kezdés ideje still placeholder.
    let kickoffPrecision: String
    /// A forduló nyers címkéje az API-ból (pl. „17", „1/8", „final").
    let roundLabel: String?
    let status: String
    let publishState: PublishState
    let homeScore: Int?
    let awayScore: Int?
    let homeHt: Int?
    let awayHt: Int?
    let homeEt: Int?
    let awayEt: Int?
    let homePens: Int?
    let awayPens: Int?
    let minute: Int?
    let odds: MatchOdds?
    let markets: Int
    let oddsSource: String
    let homePosition: Int?
    let awayPosition: Int?
    let homeLogo: String?
    let awayLogo: String?
    /// A verseny logója (a „ligalogó nélkül" hiány-szűrőhöz kell a kártyán is).
    let competitionLogo: String?
    let homeElo: Int?
    let awayElo: Int?

    var winner1x2: Outcome? {
        guard status == "finished", let home = homeScore, let away = awayScore else { return nil }
        if home > away { return .home }
        if home < away { return .away }
        return .draw
    }

    var bttsYesWon: Bool? {
        guard status == "finished", let home = homeScore, let away = awayScore else { return nil }
        return home > 0 && away > 0
    }

    var over25Won: Bool? {
        guard status == "finished", let home = homeScore, let away = awayScore else { return nil }
        return home + away >= 3
    }

    /// A kártyán látható végeredmény a domain `final_score` logikája szerint:
    /// hosszabbításnál a 120' állása, különben a rendes játékidő állása.
    /// Tizenegyesek nem számítanak bele, és hiányzó állásnál nincs eredmény.
    var finalScore: MatchScore? {
        Self.finalScore(homeScore: homeScore, awayScore: awayScore,
                        homeEt: homeEt, awayEt: awayEt)
    }

    /// A `finalScore` közös magja: a `DayMatch`-alapú szűrő is ezt használja,
    /// hogy a hiányzó eredmény döntése ne duplikálódjon két helyen.
    static func finalScore(homeScore: Int?, awayScore: Int?,
                           homeEt: Int?, awayEt: Int?) -> MatchScore? {
        if let home = homeEt, let away = awayEt {
            return MatchScore(home: home, away: away)
        }
        if let home = homeScore, let away = awayScore {
            return MatchScore(home: home, away: away)
        }
        return nil
    }

    // MARK: - Hiány- és élő-állapot szabályai

    /// „Lejárt, de nyitott": ennyi idő után számít a kezdés lejártnak.
    /// A „Következik" 5 perces tűrésénél kissé nagyobb a forráskésés miatt,
    /// de régen 3 óra volt — az alatt a kezdésük utáni meccsek egyik
    /// státusz-szűrőben sem jelentek meg (S131). Nevesített konstans, mert a
    /// szűrő és a hiány-panel ugyanezt a határt használja.
    static let openPastThreshold: TimeInterval = 10 * 60

    /// Az `open_past` döntéshez tartozó nyitott státuszok.
    static let openStatuses: Set<String> = ["scheduled", "confirmed", "live", "halftime"]

    /// Az „élő" felső időkorlátja: 105 perc játék (45 + 15 + 45), legfeljebb
    /// 30 perc hosszabbítással + 15 perc tartalék = 150 perc. Ennél régebbi
    /// `live` státusz nem élő meccs, hanem elavult — eredmény várható.
    static let liveWindow: TimeInterval = 150 * 60

    /// Hiányzó eredmény: lezárt (`finished`) meccs, amelynek nincs végeredménye.
    /// Ez nem azonos a lejárt, de nyitott meccsekkel.
    static func isMissingResult(status: String, finalScore: MatchScore?) -> Bool {
        status == "finished" && finalScore == nil
    }

    /// Lejárt, de nyitott: a kezdés már elmúlt, a meccs státusza még nyitott.
    /// Az élő/félidős meccsek addig az „Élő" szűrőben vannak (legfeljebb
    /// `liveWindow` ideig), csak utána kerülnek át ide — így nem szerepelnek
    /// kétszer, és nem tűnnek el egyik szűrőből sem.
    static func isOpenPast(status: String, kickoffAt: Date,
                           precision: String? = "exact", now: Date) -> Bool {
        // S153: a `date_only` meccsek kezdési ideje placeholder (00:00 UTC),
        // nem lehet belőle „lejárt, nyitott" következtetést vonni.
        guard openStatuses.contains(status), precision != "date_only" else { return false }
        let threshold = ["live", "halftime"].contains(status) ? liveWindow : openPastThreshold
        return kickoffAt < now.addingTimeInterval(-threshold)
    }

    /// Ténylegesen élő: élő/félidős státusz, és a kezdés óta legfeljebb 6 óra
    /// telt el. Az ennél régebbi „élő" sor a backend elavult státusza.
    static func isLiveNow(status: String, kickoffAt: Date, now: Date) -> Bool {
        guard ["live", "halftime"].contains(status) else { return false }
        return now.timeIntervalSince(kickoffAt) <= liveWindow
    }

    /// A kártya eredmény-oszlopa: hiányzó eredménynél „–", soha nem 0–0.
    /// Hosszabbításnál a 120. perc állása látszik, „hosszabbítás után” jelzéssel.
    var scoreDisplay: ScoreDisplay? {
        ScoreDisplay(
            homeFt: homeScore, awayFt: awayScore,
            homeEt: homeEt, awayEt: awayEt,
            homePens: homePens, awayPens: awayPens
        )
    }

    var scoreText: String { scoreDisplay?.text ?? "–" }

    /// A szám melletti jelzés (`nil` rendes játékidőnél).
    var scoreNote: String? { scoreDisplay?.note }

    /// Ténylegesen élő: a státusz élő/félidős, és a kezdés óta legfeljebb
    /// `liveWindow` telt el. Az ennél régebbi „élő" sor a backend elavult
    /// státusza, ilyenkor a kártya a szokásos kezdés/állapot kijelzést mutatja.
    var isLive: Bool { Self.isLiveNow(status: status, kickoffAt: kickoffAt, now: Date()) }

    var isFinished: Bool { ["finished", "awarded"].contains(status) }

    /// A meccsnek régen vége kellett volna lenni, de a forrás még mindig
    /// `live`/`halftime`-t mond és nincs eredmény — ilyenkor nem „ÉLŐ"-t
    /// mutatunk, hanem azt, hogy az eredmény még várható (S130).
    var isResultPending: Bool { isResultPending(at: Date()) }

    func isResultPending(at now: Date) -> Bool {
        guard ["live", "halftime"].contains(status),
              !Self.isLiveNow(status: status, kickoffAt: kickoffAt, now: now),
              hasExactKickoff, finalScore == nil else { return false }
        return now.timeIntervalSince(kickoffAt) > Self.liveWindow
    }

    /// A kártyán megjelenített játékidő. A forrás által jelzett perc, ha van;
    /// különben a kezdésből becsült (45 + 15 + 45 + ráadás). A becsült óra
    /// jelezi, ha a forrás még nem érzékelte a kezdést vagy a félidőt.
    struct ClockDisplay: Equatable {
        let text: String
        let isEstimated: Bool
    }

    /// Csak a `liveWindow` (150 perc) alatt mutatunk órát — az ennél régebbi
    /// élő sor elavult, ott „EREDMÉNY VÁRHATÓ" jelenik meg, nem becsült óra.
    func clock(at now: Date) -> ClockDisplay? {
        let elapsed = now.timeIntervalSince(kickoffAt)
        guard elapsed >= 0, elapsed < Self.liveWindow else { return nil }
        if status == "halftime", hasExactKickoff {
            return ClockDisplay(text: "HT", isEstimated: true)
        }
        if status == "live", let minute {
            return ClockDisplay(text: "\(minute)'", isEstimated: false)
        }
        guard hasExactKickoff, Self.openStatuses.contains(status) else { return nil }
        if elapsed < 45 * 60 {
            return ClockDisplay(text: "\(Int(elapsed / 60))'", isEstimated: true)
        }
        if elapsed < 60 * 60 {
            return ClockDisplay(text: "HT", isEstimated: true)
        }
        if elapsed < 105 * 60 {
            return ClockDisplay(text: "\(Int(elapsed / 60) - 15)'", isEstimated: true)
        }
        return ClockDisplay(text: "90+", isEstimated: true)
    }

    /// A kezdés alatti kis állapotjelzés („ÉLŐ" / „FÉLIDŐ" / „FT" /
    /// „EREDMÉNY VÁRHATÓ"); elavult élő státusznál nem írunk „ÉLŐ"-t.
    var phaseLabel: String? { phaseLabel(at: Date()) }

    func phaseLabel(at now: Date) -> String? {
        if isResultPending(at: now) { return "EREDMÉNY VÁRHATÓ" }
        if let clock = clock(at: now) {
            return clock.text == "HT" ? "FÉLIDŐ" : "ÉLŐ"
        }
        if Self.isLiveNow(status: status, kickoffAt: kickoffAt, now: now) { return "ÉLŐ" }
        if isFinished { return finishLabel }
        return nil
    }

    /// A kezdés-oszlop jelölése a végeredmény természete szerint (`nil`, ha a
    /// meccs nem lezárt). Ugyanaz a `ScoreDisplay` dönti el, mint a kijelzett
    /// számot: hosszabbításnál „H.U.”, büntetőknél „BÜNTETŐK”, megítélt
    /// meccsnél „MEGÍTÉLT”, egyébként „FT”.
    var finishLabel: String? {
        ScoreDisplay.finishLabel(
            status: status,
            display: scoreDisplay,
            decidedBy: ManualEditRules.decidedBy(
                status: status,
                homeFt: homeScore, awayFt: awayScore,
                homeEt: homeEt, awayEt: awayEt,
                homePens: homePens, awayPens: awayPens
            )
        )
    }

    /// Az élő minutaszám; csak ténylegesen élő meccsnél jelenik meg.
    var minuteText: String? { isLive ? minute.map { "\($0)'" } : nil }

    /// Élő meccs fázisa és játékideje, a kezdésből számolva (45 + 15 + 45,
    /// majd várakozás az eredményre). Ha a forrás adott minute-ot, azt használjuk.
    /// A `phaseLabel` ("ÉLŐ") változatlan marad — ez csak a részletesebb jelzés.
    var livePhaseText: String? {
        if isResultPending { return "Várakozás az eredményre" }
        guard isLive else { return nil }
        // A research pontos játékideje, ha rendelkezésre áll.
        if let m = minute {
            if m <= 45 { return "1. félidő · \(m)'" }
            if m <= 90 { return "2. félidő · \(m)'" }
            return "Hosszabbítás · \(m)'"
        }
        guard hasExactKickoff else { return nil }
        let elapsedMin = max(0, Int(Date().timeIntervalSince(kickoffAt) / 60))
        if elapsedMin < 45 { return "1. félidő · \(elapsedMin)'" }
        if elapsedMin < 60 { return "Félidő · 15' szünet" }
        if elapsedMin < 105 { return "2. félidő · \(elapsedMin - 15)'" }
        return "Várakozás az eredményre"
    }

    /// A kijelzett állapot: az aktív óra alatt „Élő"/„Félidő" (a címke is ezt
    /// olvassa fel), elavult `live`/`halftime` státusznál pedig a main szabálya
    /// él — „EREDMÉNY VÁRHATÓ", nem „Élő".
    var displayStatus: String { displayStatus(at: Date()) }

    /// Ranking-/TBD-helyettesítőnél a pár még nem dőlt el; ezt külön jelezzük,
    /// ne csapatnévként olvastassuk fel a kártyán.
    static func unresolvedPairNote(home: String, away: String) -> String? {
        PlaceholderTeamRule.note(home: home, away: away)
    }

    var unresolvedPairNote: String? {
        Self.unresolvedPairNote(home: home, away: away)
    }

    func displayStatus(at now: Date) -> String {
        if let clock = clock(at: now) {
            return clock.text == "HT" ? "halftime" : "live"
        }
        return Self.effectiveStatus(status: status, kickoffAt: kickoffAt, now: now)
    }

    /// A nyers státusz kijelzési értéke: a lejárt `live`/`halftime` sor
    /// `result_pending`, minden más változatlan. A kártya, a hero és az
    /// adatlap közösen használja, hogy ne legyen három külön szabály.
    static func effectiveStatus(status: String, kickoffAt: Date, now: Date) -> String {
        if ["live", "halftime"].contains(status),
           !isLiveNow(status: status, kickoffAt: kickoffAt, now: now) {
            return "result_pending"
        }
        return status
    }

    /// Csak pontos kezdésnél mutatunk időt; a `date_only` sorok placeholder
    /// időt kaptak az ingesttől, azt nem szabad valódi kezdésként kijelezni.
    var hasExactKickoff: Bool { kickoffPrecision != "date_only" }

    var timeDisplay: String { hasExactKickoff ? time : "" }

    /// A kezdés-oszlop második sora, ha nincs pontos idő.
    ///
    /// Lezárult meccsnél (van végeredmény) és elhalasztottnál nem szabad
    /// „időpont egyeztetés alatt”-ot mutatni: az eredmény, illetve az
    /// elhalasztás ténye a lényeges, a placeholder idő félrevezető.
    var kickoffNote: String? {
        guard !hasExactKickoff, !isFinished, status != "postponed" else { return nil }
        return "időpont egyeztetés alatt"
    }

    /// A kártya órájának időzóna-felirata („Budapest idő”) — ugyanaz a
    /// megnevezés, mint a hero és az adatlap „Időpont” sora. `date_only`
    /// kezdésnél nincs óra, ezért nincs felirat sem.
    var kickoffZoneLabel: String? { hasExactKickoff ? DayBoundary.kickoffZoneLabel : nil }

    /// A nyers fordulócímke egységesített kulcsa: ékezet- és kis/nagybetű-
    /// független, trimmelt alak. `nil`, ha nincs használható címke.
    static func foldedRoundLabel(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let folded = raw.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                 locale: Locale(identifier: "hu_HU"))
            .trimmingCharacters(in: .whitespaces)
        // S152: a research egyes forrásai „Round 15"-öt, mások „15"-öt írnak.
        // Csak akkor vonjuk le az előtagot, ha utána kizárólag szám áll —
        // így a „round of 16" (nyolcaddöntő) változatlan marad.
        for prefix in ["round ", "forduló ", "fordulo "] {
            if folded.hasPrefix(prefix) {
                let rest = String(folded.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty && rest.allSatisfy({ $0.isNumber }) { return rest }
            }
        }
        return folded
    }

    /// Tisztán női-markert tartalmazó címke-e (pl. „női", „women", „(W)"):
    /// ez nem forduló, a forduló-feliratoknál hiányzónak számít.
    static func isWomensOnlyLabel(_ foldedLabel: String) -> Bool {
        let compact = foldedLabel.filter { $0.isLetter || $0.isNumber }
        return ["noi", "women", "w"].contains(compact)
    }

    /// Forduló-felirat: a numerikus címkéből „17. forduló", a kupa-kódokból
    /// magyar elnevezés, minden másból a nyers címke. A csoportszintű
    /// összesítés (`LeagueGroup.roundSummary`) is ezt a mappinget használja.
    static func roundText(for rawLabel: String?) -> String? {
        guard let raw = rawLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let folded = foldedRoundLabel(raw),
              !isWomensOnlyLabel(folded) else { return nil }
        if folded.allSatisfy({ $0.isNumber }) { return "\(folded). forduló" }
        switch folded {
        case "final": return "Döntő"
        case "1/2", "semi final", "semi-finals", "elődöntő": return "Elődöntő"
        case "1/4", "quarter final", "quarter-final", "negyeddöntő": return "Negyeddöntő"
        case "1/8", "round of 16", "nyolcaddöntő": return "Nyolcaddöntő"
        case "1/16", "round of 32": return "Tizenhatoddöntő"
        case "1st round", "round 1", "1. forduló": return "1. forduló"
        default:
            if folded.hasPrefix("group stage") { return "Csoportkör" }
            return raw
        }
    }

    /// A kártya forduló-felirata a nyers címkéből.
    var roundText: String? { Self.roundText(for: roundLabel) }

    /// Bármely elérhető piac odds adatnak számít. Az NB I tipplap-os
    /// meccseinél nincs 1X2 (home/draw/away null), de van BTTS és over/under
    /// — ezeket korábban tévesen „odds nélkül”-ként kezelte a kliens.
    var hasOdds: Bool { odds?.hasAnyValue ?? false }

    /// Van-e 1X2 piac — ez a napi kártya elsődleges odds-sora.
    var hasMainOdds: Bool {
        odds.map { $0.home != nil || $0.draw != nil || $0.away != nil } ?? false
    }

    /// Csak a ténylegesen elérhető piacok pilljei. Tipplap-forrásnál nincs
    /// 1X2, de van BTTS/OU — korábban ez „1: –, X: –, 2: –”ként jelent meg,
    /// ami odds hiányának tűnt. A piacok sorrendje stabil: 1X2, BTTS, 2,5.
    var oddsPills: [OddsPill] {
        guard let odds else { return [] }
        var pills: [OddsPill] = []
        if hasMainOdds {
            pills.append(contentsOf: [
                OddsPill(label: "1", value: Self.oddsText(odds.home), isWinner: winner1x2 == .home),
                OddsPill(label: "X", value: Self.oddsText(odds.draw), isWinner: winner1x2 == .draw),
                OddsPill(label: "2", value: Self.oddsText(odds.away), isWinner: winner1x2 == .away),
            ])
        }
        if odds.bttsYes != nil || odds.bttsNo != nil {
            pills.append(OddsPill(label: "BTTS I", value: Self.oddsText(odds.bttsYes), isWinner: false))
            pills.append(OddsPill(label: "BTTS N", value: Self.oddsText(odds.bttsNo), isWinner: false))
        }
        if odds.over25 != nil || odds.under25 != nil {
            pills.append(OddsPill(label: "2,5+", value: Self.oddsText(odds.over25), isWinner: false))
            pills.append(OddsPill(label: "2,5-", value: Self.oddsText(odds.under25), isWinner: false))
        }
        return pills
    }

    /// A napi lista kártyájára kerülő pillék: egyetlen, önmagában is értelmes
    /// piac-csoport. 1X2 meccsnél a három 1X2 pill, 1X2 híján (tipplap-forrás)
    /// a BTTS pár, majd a 2,5 pár. Piacot nem bontunk meg: a fél 1X2 („1, X"
    /// 2 nélkül) vagy a fél BTTS/2,5 pár hiányzó oddsnak látszana. A
    /// legszélesebb megengedett csoport (BTTS pár) ~165 pt, ami belefér a
    /// 180 pt-os odds-oszlopba (S264). A teljes készlet a részletes nézeté és
    /// a VoiceOver-címkéé (`oddsAccessibilityText`).
    var listOddsPills: [OddsPill] { Array(oddsPills.prefix(hasMainOdds ? 3 : 2)) }

    var oddsAccessibilityText: String? {
        guard hasOdds else { return nil }
        return oddsPills.map { "\($0.label): \($0.value)" }.joined(separator: ", ")
    }

    private static func oddsText(_ value: Double?) -> String {
        value.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? "–"
    }

    // MARK: - Kezdés formázása

    /// Magyar rövid dátum (pl. „nov. 20.”) a **DayBoundary** naptárában: a
    /// kártya dátuma ugyanahhoz a Budapest-naphoz tartozik, mint a lista
    /// csoportfejléce — nem budapesti gépen sem csúszik el a nap.
    static func dayLabel(for kickoffAt: Date, timeZone: TimeZone = DayBoundary.timeZone) -> String {
        DayBoundary.shortDayLabel(for: kickoffAt, timeZone: timeZone)
    }

    /// Kezdési idő „HH:mm" formában, ugyanabban a naptárban, mint a
    /// `dayLabel` — a nap és az óra ne mondhasson ellent egymásnak.
    static func timeLabel(for kickoffAt: Date, timeZone: TimeZone = DayBoundary.timeZone) -> String {
        DayBoundary.clockLabel(for: kickoffAt, timeZone: timeZone)
    }

    static func from(_ match: DayMatch) -> MatchCardModel {
        MatchCardModel(
            id: match.id.uuidString,
            home: match.home,
            away: match.away,
            kickoffAt: match.kickoffAt,
            dayLabel: dayLabel(for: match.kickoffAt),
            time: timeLabel(for: match.kickoffAt),
            kickoffPrecision: match.kickoffPrecision ?? "exact",
            roundLabel: match.roundLabel,
            status: match.status,
            publishState: match.publishState,
            homeScore: match.homeScore,
            awayScore: match.awayScore,
            homeHt: match.homeHt,
            awayHt: match.awayHt,
            homeEt: match.homeEt,
            awayEt: match.awayEt,
            homePens: match.homePens,
            awayPens: match.awayPens,
            minute: match.minute,
            odds: match.odds.map {
                MatchOdds(home: $0.home, draw: $0.draw, away: $0.away,
                          bttsYes: $0.bttsYes, bttsNo: $0.bttsNo,
                          over25: $0.over25, under25: $0.under25)
            },
            markets: match.marketCount ?? 0,
            oddsSource: match.oddsSource ?? "–",
            homePosition: match.homePosition,
            awayPosition: match.awayPosition,
            homeLogo: match.homeLogo,
            awayLogo: match.awayLogo,
            competitionLogo: match.competitionLogo,
            homeElo: match.homeElo.map { Int($0.rounded()) },
            awayElo: match.awayElo.map { Int($0.rounded()) }
        )
    }

    static func from(_ match: SampleMatch) -> MatchCardModel {
        MatchCardModel(
            id: match.id, home: match.home, away: match.away, kickoffAt: Date(),
            dayLabel: "", time: match.time,
            kickoffPrecision: "exact", roundLabel: nil,
            status: match.status, publishState: .unknown, homeScore: match.homeScore, awayScore: match.awayScore,
            homeHt: match.homeHt, awayHt: match.awayHt, homeEt: match.homeEt, awayEt: match.awayEt,
            homePens: match.homePens, awayPens: match.awayPens, minute: match.minute,
            odds: match.odds, markets: match.markets, oddsSource: SampleData.oddsSource,
            homePosition: SampleData.position(of: match.home),
            awayPosition: SampleData.position(of: match.away),
            homeLogo: nil,
            awayLogo: nil,
            competitionLogo: nil,
            homeElo: nil,
            awayElo: nil
        )
    }
}