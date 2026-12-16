import SwiftUI
import Foundation
import FootballAppCore

/// Napi lista szűrője, darabszámmal.
///
/// A státusz-szűrők mellett külön eset van a lejárt, de még nyitott meccsekre
/// (`openPast`, a szerver `open_past` fogalma), és hiány-szűrők a hiány-panel
/// minden kattintható eleméhez. A hiányzó eredmény (`missingResult`) csak a
/// lezárt, de végeredmény nélküli meccseket jelenti — nem azonos a lejárt,
/// nyitott meccsekkel.
enum MatchFilter: String, CaseIterable, Identifiable {
    case all, upcoming, live, finished, postponed, openPast
    case missingKickoff, missingResult, missingOdds, missingLogo
    case missingCompetitionLogo, withheld

    var id: String { rawValue }

    /// A főoldali szűrősor. A `missingLogo` felesleges (a `missingCompetitionLogo`
    /// már jelzi a hiányzó címereket), a `withheld` pedig üzemeltetési részlet,
    /// nem napi_listázási szűrő — mindkettő kimarad innen (S205).
    /// S317: a napi feed csak ismert kezdesu meccset ad, ezert az „Ido nelkul"
    /// chip megszunt. A missingKickoff eset a regi tesztek/ops nezetek
    /// kompatibilitasara megmarad, de a fooldali savban nem jelenik meg.
    static let homeFilters: [MatchFilter] = [
        .all, .upcoming, .live, .finished, .postponed, .openPast,
        .missingResult, .missingOdds, .missingCompetitionLogo,
    ]

    var title: String {
        switch self {
        case .all: return "Mind"
        case .upcoming: return "Következik"
        case .live: return "Élő"
        case .finished: return "Befejezett"
        case .postponed: return "Elhalasztott"
        case .openPast: return "Lejárt, nyitott"
        case .missingKickoff: return "Idő nélkül"
        case .missingResult: return "Eredmény nélkül"
        case .missingOdds: return "Odds nélkül"
        case .missingLogo: return "Logó nélkül"
        case .missingCompetitionLogo: return "Ligalogó nélkül"
        case .withheld: return "Visszatartva"
        }
    }

    /// A „Következik" tűréshatára a kezdési időnél: a forrás frissítése
    /// késhet néhány percet, de egy lejárt meccset nem szabad következőnek
    /// mutatni csak mert a státusza még mindig `scheduled` (S131).
    static let upcomingGrace: TimeInterval = 5 * 60

    /// Hiány-szűrő: nem státusz alapján dönt, ezért a státusz-alapú
    /// csoportosításból (kártya-szín, "Következik/Élő/Befejezett") kimarad.
    var isGapFilter: Bool {
        switch self {
        case .missingKickoff, .missingResult, .missingOdds, .missingLogo,
             .missingCompetitionLogo, .withheld:
            return true
        default:
            return false
        }
    }

    /// A státusz-/idő-alapú listák (Mind, Következik, Élő, Befejezett,
    /// Elhalasztott, Lejárt) csak ismert kezdésű meccseket mutatnak. A
    /// `date_only` sorok kezdése helyőrző, ezért ezekből kimaradnak — a
    /// dedikált „Idő nélkül" chip (és a hiány-szűrők) alatt maradnak elérhetők.
    var isStatusView: Bool {
        switch self {
        case .all, .upcoming, .live, .finished, .postponed, .openPast:
            return true
        default:
            return false
        }
    }

    func matches(status: String) -> Bool {
        switch self {
        case .all:
            return true
        case .upcoming:
            // S212: az elhalasztott meccs nem „Következik", külön szűrője van.
            return ["scheduled", "confirmed"].contains(status)
        case .live:
            return ["live", "halftime"].contains(status)
        case .finished:
            return ["finished", "awarded"].contains(status)
        case .postponed:
            return status == "postponed"
        case .openPast, .missingKickoff, .missingResult, .missingOdds, .missingLogo,
             .missingCompetitionLogo, .withheld:
            return false
        }
    }

    /// A kártya szintű döntés, a hiány-szűrőket is beleértve.
    func matches(_ match: DayMatch, now: Date = Date()) -> Bool {
        if isStatusView && match.kickoffPrecision == "date_only" {
            return false
        }
        switch self {
        case .upcoming:
            // S131: a státusz önmagában nem elég — a 16:15-ös frissítéskor
            // `scheduled` meccsek a 18:15-ös frissítésig elavultak lehetnek.
            guard matches(status: match.status) else { return false }
            return match.kickoffAt > now.addingTimeInterval(-Self.upcomingGrace)
        case .live:
            // „Élő" csak 150 percig: a backend elavult live státuszt hagyhat maga után.
            return MatchCardModel.isLiveNow(status: match.status,
                                            kickoffAt: match.kickoffAt, now: now)
        case .openPast:
            return MatchCardModel.isOpenPast(status: match.status,
                                             kickoffAt: match.kickoffAt,
                                             precision: match.kickoffPrecision, now: now)
        case .missingKickoff:
            return match.kickoffPrecision == "date_only"
        case .missingResult:
            let finalScore = MatchCardModel.finalScore(
                homeScore: match.homeScore, awayScore: match.awayScore,
                homeEt: match.homeEt, awayEt: match.awayEt)
            return MatchCardModel.isMissingResult(status: match.status, finalScore: finalScore)
        case .missingOdds:
            return !match.hasOdds
        case .missingLogo:
            return (match.homeLogo ?? "").isEmpty || (match.awayLogo ?? "").isEmpty
        case .missingCompetitionLogo:
            return (match.competitionLogo ?? "").isEmpty
        case .withheld:
            return match.publishState == .withheld
        default:
            return matches(status: match.status)
        }
    }

    /// Ugyanaz a döntés a megjelenítési modellen (a csoportosítás ezt használja).
    func matches(_ card: MatchCardModel, now: Date = Date()) -> Bool {
        if isStatusView && card.kickoffPrecision == "date_only" {
            return false
        }
        switch self {
        case .upcoming:
            guard matches(status: card.status) else { return false }
            return card.kickoffAt > now.addingTimeInterval(-Self.upcomingGrace)
        case .live:
            return MatchCardModel.isLiveNow(status: card.status,
                                            kickoffAt: card.kickoffAt, now: now)
        case .openPast:
            return MatchCardModel.isOpenPast(status: card.status,
                                             kickoffAt: card.kickoffAt,
                                             precision: card.kickoffPrecision, now: now)
        case .missingKickoff:
            return card.kickoffPrecision == "date_only"
        case .missingResult:
            return MatchCardModel.isMissingResult(status: card.status,
                                                  finalScore: card.finalScore)
        case .missingOdds:
            return !card.hasOdds
        case .missingLogo:
            return (card.homeLogo ?? "").isEmpty || (card.awayLogo ?? "").isEmpty
        case .missingCompetitionLogo:
            return (card.competitionLogo ?? "").isEmpty
        case .withheld:
            return card.publishState == .withheld
        default:
            return matches(status: card.status)
        }
    }

    static func group(of status: String) -> MatchFilter? {
        [MatchFilter.upcoming, .live, .finished].first { $0.matches(status: status) }
    }
}

/// Liga szerint csoportosított, prioritás szerint rendezett napi lista.
///
/// Billentyűzet: a Tab-sorrendet az app szintje (`HomeView` + `AppFocus`)
/// tartja, ide csak a fókuszált meccs azonosítója érkezik; ↑ / ↓ a kártyák
/// között lép, Return megnyitja a részletezőt, Escape törli a fókuszt.
/// A fókusz vizuális jelzése a kártya körüli borostyán keret.
struct MatchListView: View {
    let leagues: [LeagueGroup]
    let logos: LogoStore
    /// Meccsenkénti modell-összegzés az új /day/{date}/summary végpontról.
    var matchSummaries: [UUID: DayMatchPredictionSummaryDTO] = [:]
    var isCompact: Bool = false
    let focusedMatch: String?
    /// S220: a kijelölt meccs a jobb oldali részletező panelhez. `nil` esetén
    /// a panel üres állapotot mutat (később más tartalom jöhet ide).
    var selectedMatchID: UUID? = nil
    /// A panel bezárása — a kijelölés törlése a gazdában.
    var onClearSelection: () -> Void = {}
    let onSelect: (String) -> Void
    /// A kedvenc versenyek kulcsai (a szekciófejléc csillagához).
    var favorites: Set<String> = []
    /// A kedvenc be-/kikapcsolása; `nil` esetén nincs csillag a fejlécben.
    var onToggleFavorite: ((String) -> Void)? = nil
    /// Az összecsukott verseny-szekciók kulcsai.
    var collapsed: Set<String> = []
    /// A szekció összecsukása/kinyitása; `nil` esetén nincs nyíl a fejlécben.
    var onToggleCollapse: ((String) -> Void)? = nil
    /// A becsült óra időbélyege; 30 mp-enként újraértékeljük a kártyákat.
    @State private var now = Date()
    /// S230: a Home billentyűvel növelt token — a lista tetejére ugrás jele.
    var scrollTopToken: Int = 0

    /// A kártyasor elrendezésének váltópontja a rendelkezésre álló szélességben
    /// (a kártya a 48 pt oldalpaddel ennél keskenyebb). Ez nem a kártya szélessége:
    /// a kártya mindig kitölti a listapanelt, csak a belső elrendezés vált.
    private static let wideLayoutThreshold: CGFloat = 800
    /// Teljes képernyőn bal oldal a meccslista, jobb oldal üres hely a
    /// későbbi tartalomnak; keskeny ablaknál a lista teljes szélességű.
    static let twoColumnThreshold: CGFloat = 1200

    /// S213: a bal oszlop pontosan akkora, amekkora a kártya tartalmához kell;
    /// a maradék a jobb oldali panelé. Pure függvény, ezért pixelre tesztelhető.
    static let listHorizontalPadding: CGFloat = 48
    /// S265: a 48 pt-os oldalkeret + a kártya minimuma 670 pt alatt nem fér el
    /// egy ablakban; ilyenkor a keret 24 pt-ra szűkül, hogy a kártya ne lógjon
    /// ki a listából (640 pt-os ablakban a kártya kilógott).
    static let narrowListHorizontalPadding: CGFloat = 24
    static let columnSpacing: CGFloat = 16
    /// S230: a lista tetejének ScrollView-anchorja („Tetejére" gomb / Home).
    static let topAnchorID = "match.list.top"

    /// Az oldalkeret az ablak szélességéhez: szélesen 48, ha a kártya minimuma
    /// mellett nem fér el, 24 pt.
    static func listPadding(totalWidth: CGFloat) -> CGFloat {
        let wide = MatchItemRow.minimumContentWidth + 2 * listHorizontalPadding
        return totalWidth < wide ? narrowListHorizontalPadding : listHorizontalPadding
    }

    static func columnWidths(
        totalWidth: CGFloat,
        padding: CGFloat = listHorizontalPadding
    ) -> (list: CGFloat, side: CGFloat, twoColumns: Bool) {
        let usable = totalWidth - 2 * padding
        let twoColumns = totalWidth >= twoColumnThreshold
        guard twoColumns else { return (usable, 0, false) }
        // S264: a bal oszlop a rendelkezésre álló hely negyede, de **soha nem
        // keskenyebb a kártya tartalmi minimumánál**. A régi 0,5-es felső korlát
        // 1200–1284 pt között a minimum alá szorította (552 pt), a széles sor
        // kilógott, a kártya a tartalmához nőtt — ezért csúszott el a lista.
        let list = max(MatchItemRow.minimumContentWidth, usable * 0.25)
        return (list, usable - list - columnSpacing, true)
    }

    /// A jobb oldali részletező panel **belső szöveg-szélessége**: a panel
    /// szélessége mínusz a tartalom (`xl` = 24) és a hero (`l` = 18)
    /// vízszintes kerete. A panelben lévő blokkok fix oszlopait ehhez a
    /// számhoz kell mérni — 1200 pt-os ablakban ez 430 pt.
    /// Kétoszlopos elrendezés nélkül 0 (a részletező ilyenkor sheetben nyílik).
    static func sidePanelTextWidth(totalWidth: CGFloat) -> CGFloat {
        let padding = listPadding(totalWidth: totalWidth)
        let columns = columnWidths(totalWidth: totalWidth, padding: padding)
        guard columns.twoColumns else { return 0 }
        return columns.side - 2 * AppTheme.Spacing.xl - 2 * AppTheme.Spacing.l
    }

    private var orderedIDs: [String] {
        leagues.flatMap { league in
            league.matches.sorted { ($0.time, $0.id) < ($1.time, $1.id) }.map(\.id)
        }
    }

    var body: some View {
        if leagues.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.largeTitle)
                    .foregroundStyle(AppTheme.secondaryText)
                Text("Ebben a szűrőben nincs meccs.")
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Nincs meccs a kiválasztott szűrőben.")
            .accessibilityIdentifier("match.list.empty")
        } else {
            GeometryReader { geometry in
                let padding = Self.listPadding(totalWidth: geometry.size.width)
                let columns = Self.columnWidths(totalWidth: geometry.size.width, padding: padding)
                // Két oszlopnál a kártya csak a saját, pointosan mért oszlopában
                // dönt a széles/stacked elrendezésről; egy oszlopnál marad a régi küszöb.
                let isWide = columns.twoColumns
                    ? columns.list >= MatchItemRow.minimumContentWidth
                    : geometry.size.width >= Self.wideLayoutThreshold
                let twoColumns = columns.twoColumns
                ScrollViewReader { proxy in
                    ScrollView {
                        // S230: determinisztikus anchor a lista tetejére.
                        Color.clear.frame(height: 1).id(Self.topAnchorID)
                        HStack(alignment: .top, spacing: twoColumns ? Self.columnSpacing : 0) {
                            LazyVStack(spacing: 10) {
                                ForEach(leagues) { league in
                                    LeagueSectionView(
                                        league: league,
                                        logos: logos,
                                        now: now,
                                        summaries: matchSummaries,
                                        isCompact: isCompact,
                                        isWide: isWide,
                                        focusedMatch: focusedMatch,
                                        onSelect: onSelect,
                                        isFavorite: favorites.contains(league.id),
                                        onToggleFavorite: onToggleFavorite.map { toggle in
                                            { toggle(league.id) }
                                        },
                                        isCollapsed: collapsed.contains(league.id),
                                        onToggleCollapse: onToggleCollapse.map { toggle in
                                            { toggle(league.id) }
                                        }
                                    )
                                }
                            }
                            .frame(width: twoColumns ? columns.list : nil,
                                   alignment: .leading)
                            if twoColumns {
                                // S220: a jobb panel a kijelölt meccs teljes
                                // részletezését mutatja — ugyanaz a tartalom,
                                // mint a sheetben, csak beágyazva.
                                MatchDetailPanel(
                                    matchID: selectedMatchID,
                                    onClose: onClearSelection
                                )
                                .frame(width: columns.side,
                                       height: geometry.size.height - 32)
                                .accessibilityIdentifier("home.sidepanel")
                            }
                        }
                        .padding(.horizontal, padding)
                        .padding(.vertical, 10)
                    }
                    .scrollIndicators(.visible)
                    .onChange(of: focusedMatch) { _, newValue in
                        guard let newValue else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                    // S230: a Home billentyű a gazdától érkező token
                    // ugyanerre az anchorra ugrik.
                    .onChange(of: scrollTopToken) {
                        withAnimation(.easeOut(duration: 0.18)) {
                            proxy.scrollTo(Self.topAnchorID, anchor: .top)
                        }
                    }
                }
                .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) {
                    now = $0
                }
            }
        }
    }
}

private struct LeagueSectionView: View {
    let league: LeagueGroup
    let logos: LogoStore
    let now: Date
    let summaries: [UUID: DayMatchPredictionSummaryDTO]
    let isCompact: Bool
    let isWide: Bool
    let focusedMatch: String?
    let onSelect: (String) -> Void
    let isFavorite: Bool
    let onToggleFavorite: (() -> Void)?
    let isCollapsed: Bool
    let onToggleCollapse: (() -> Void)?

    private var sortedMatches: [MatchCardModel] {
        // Azonos kezdésnél az id dönt, hogy a fókuszsorrend és a kirajzolt
        // sorrend ugyanaz legyen (a Swift rendezés nem stabil).
        league.matches.sorted { ($0.time, $0.id) < ($1.time, $1.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let logo = league.logo {
                    CompetitionLogo(path: logo, store: logos, fallbackFlag: league.countryCode, size: 32)
                } else {
                    Text(league.flag)
                        .font(.system(size: 20))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(league.name)
                        .font(.appText(14, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                    HStack(spacing: 8) {
                        Text(league.subtitle)
                            .font(.appLabel())
                            .tracking(1.2)
                            .foregroundStyle(AppTheme.secondaryText)
                        if let round = league.roundSummary {
                            Text("·")
                                .font(.appLabel())
                                .foregroundStyle(AppTheme.secondaryText.opacity(0.6))
                                .accessibilityHidden(true)
                            Text(round)
                                .font(.appLabel(10))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                }
                Spacer()
                Text("\(league.matches.count) meccs")
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.secondaryText)
                if let onToggleCollapse {
                    Button(action: onToggleCollapse) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 18, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(isCollapsed ? "Kinyitás" : "Összecsukás")
                    .accessibilityLabel(isCollapsed ? "\(league.name) kinyitása" : "\(league.name) összecsukása")
                    .accessibilityIdentifier("league.collapse.\(league.id)")
                }
                if let onToggleFavorite {
                    Button(action: onToggleFavorite) {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isFavorite ? AppTheme.accent : AppTheme.secondaryText)
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain)
                    .help(isFavorite ? "Eltávolítás a kedvencek közül" : "Hozzáadás a kedvencekhez")
                    .accessibilityLabel(isFavorite
                        ? "\(league.name) eltávolítása a kedvencek közül"
                        : "\(league.name) hozzáadása a kedvencekhez")
                    .accessibilityIdentifier("league.favorite.\(league.id)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppTheme.surface)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("league.section.\(league.id)")

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            if !isCollapsed {
                VStack(spacing: 0) {
                    ForEach(Array(sortedMatches.enumerated()), id: \.element.id) { index, match in
                    MatchItemRow(match: match, logos: logos, now: now, isWide: isWide,
                                 focusedMatch: focusedMatch, onSelect: onSelect,
                                 summary: UUID(uuidString: match.id).flatMap { summaries[$0] },
                                 isCompact: isCompact)
                        .id(match.id)
                        if index < sortedMatches.count - 1 {
                            Rectangle().fill(AppTheme.hairline).frame(height: 1).padding(.leading, 14)
                        }
                    }
                }
            }
        }
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 19, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
    }
}

/// A napi lista kártyája: kezdés, két csapatnév, végeredmény és 1X2 odds.
/// Minden más adat (logó, pozíció, ELO, BTTS, 2,5, piacok, forrás, periódusok)
/// a részletes nézetben él.
struct MatchItemRow: View {
    let match: MatchCardModel
    let logos: LogoStore
    let now: Date
    let isWide: Bool
    let focusedMatch: String?
    let onSelect: (String) -> Void
    var summary: DayMatchPredictionSummaryDTO? = nil
    var isCompact: Bool = false
    @State private var hover = false

    /// S213: a kártya tartalmi szélessége pontosan kiszámolható a fix
    /// oszlopokból — nem kell „szélesre" hagyni a bal oszlopot.
    static let kickoffWidth: CGFloat = 76
    static let teamMinWidth: CGFloat = 190
    static let teamMaxWidth: CGFloat = 280
    static let scoreMinWidth: CGFloat = 56
    /// Három 1X2 pill: ~54 pt/pill + 2×6 pt rés + szegély. A kártya legfeljebb
    /// három pillt mutat (`MatchCardModel.listOddsPills`), ennél szélesebb
    /// tartalom nem kerülhet a fix oszlopba (S264).
    static let oddsWidth: CGFloat = 180
    static let cardHorizontalPadding: CGFloat = 14

    /// 76 (idő) + 190 (csapatok) + 56 (eredmény) + 180 (odds)
    /// + 4×10 (HStack rések) + 4 (Spacer) + 2×14 (kártya padding) = 574 pt.
    static let minimumContentWidth: CGFloat =
        kickoffWidth + teamMinWidth + scoreMinWidth + oddsWidth
        + 4 * 10 + 4 + 2 * cardHorizontalPadding

    private var clock: MatchCardModel.ClockDisplay? { match.clock(at: now) }

    var body: some View {
        // Valódi Button: az .onTapGesture + .isButton traint kombináció
        // macOS-en az AXPress-re nem reagált (a kártya látszólag kattintható
        // volt, de a részletező nem nyílt meg). A Button a VoiceOver és az
        // XCUITest számára is egyértelmű nyomható célt ad.
        Button {
            onSelect(match.id)
        } label: {
            Group {
                if isWide {
                    wideLayout
                } else {
                    stackedLayout
                }
            }
            .padding(.horizontal, isCompact ? 10 : 14)
            .padding(.vertical, isCompact ? 5 : 10)
            // Az egér fölé vitelén a sor finoman kiemelkedik: enyhe borostyán
            // tónus, hajszál szegély és mikro-skálázás. A billentyűfókusz saját,
            // vastagabb borostyán kerete ettől függetlenül látszik.
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(hover ? AppTheme.accent.opacity(0.08) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(hover ? AppTheme.accent.opacity(0.24) : Color.clear, lineWidth: 1)
            )
            .scaleEffect(hover ? 1.003 : 1)
            .animation(.easeOut(duration: 0.16), value: hover)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            AccessibilityLabels.matchCardLabel(
                home: match.home,
                away: match.away,
                time: match.time,
                status: match.displayStatus(at: now),
                homeScore: match.finalScore?.home,
                awayScore: match.finalScore?.away,
                publishState: match.publishState,
                dayLabel: match.dayLabel.isEmpty ? nil : match.dayLabel,
                kickoffNote: match.kickoffNote,
                round: match.roundText,
                odds: match.oddsAccessibilityText,
                clockText: clock?.text,
                clockIsEstimated: clock?.isEstimated ?? false
            )
        )
        .accessibilityAddTraits(focusedMatch == match.id ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier("match.card.\(match.id)")
        .overlay {
            if focusedMatch == match.id {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AppTheme.accent, lineWidth: 2)
                    .padding(3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Elrendezések

    /// Széles: kezdés | csapatok | eredmény | 1X2 egy sorban; a csapatoszlop
    /// viszi a maradék helyet, így az eredmény és az odds jobbra igazodik.
    private var wideLayout: some View {
        HStack(alignment: .center, spacing: 10) {
            kickoffColumn
            teamsColumn
                .frame(minWidth: Self.teamMinWidth, maxWidth: Self.teamMaxWidth,
                       alignment: .leading)
            Spacer(minLength: 4)
            scoreColumn
            oddsBlock
        }
    }

    /// Szűk: az odds a csapatok és az eredmény alá tördelve.
    private var stackedLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                kickoffColumn
                teamsColumn
                    .frame(maxWidth: .infinity, alignment: .leading)
                scoreColumn
            }
            if match.hasOdds || (!isCompact && modelSummaryLine != nil) || valueSignal != nil {
                oddsBlock
                    .padding(.leading, Self.kickoffWidth + 16)
            }
        }
    }

    // MARK: - Kártyaelemek

    /// S214: minden kártyán látszik az állapot — elhalasztott, élő, lezárt,
    /// következik vagy eredmény várható. A dátum és a részletes fázis továbbra
    /// is csak a VoiceOver AX-címkében van, hogy a sor kompakt maradjon.
    private var statusBadge: (text: String, color: Color) {
        if match.status == "postponed" {
            return ("ELHALASZTOTT", AppTheme.accent)
        }
        if clock != nil || match.isLive {
            return ("ÉLŐ", AppTheme.liveGreen)
        }
        if match.isFinished {
            return ("LEZÁRT", AppTheme.secondaryText)
        }
        if match.kickoffAt < now {
            return ("VÁRHATÓ", AppTheme.accent)
        }
        return ("KÖVETKEZIK", AppTheme.secondaryText)
    }

    private var kickoffColumn: some View {
        let badge = statusBadge
        return VStack(alignment: .leading, spacing: 2) {
            Text(badge.text)
                // A hosszabb állapotszöveg (ELHALASZTOTT) kisebb betűvel fér
                // el a fix 76 pt-es kezdés-oszlopban — ne vágja le.
                .font(.system(size: badge.text.count > 10 ? 7.5 : 9, weight: .bold))
                .tracking(badge.text.count > 10 ? 0 : 0.3)
                .foregroundStyle(badge.color)
                .lineLimit(1)
                .accessibilityIdentifier("match.status.\(match.id)")
            if match.status == "postponed" {
                // Elhalasztott meccsnél az eredeti időpont félrevezető lenne.
                Text(" ")
                    .font(.system(size: 12))
            } else if match.isFinished {
                // A lezárt meccsnél a kezdési idő és az FT egyaránt látszik
                // (S209) — a dátum viszont továbbra is csak az AX-címkében.
                VStack(alignment: .leading, spacing: 0) {
                    if !match.timeDisplay.isEmpty {
                        Text(match.timeDisplay)
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                        if let zone = match.kickoffZoneLabel {
                            zoneCaption(zone)
                        }
                    }
                    // A jelölés a végeredmény természetét követi
                    // (FT / H.U. / BÜNTETŐK / MEGÍTÉLT) — ugyanaz a szabály,
                    // mint a pontszám alatti megjegyzésé.
                    if let finish = match.finishLabel {
                        Text(finish)
                            // A hosszabb jelölés (BÜNTETŐK, MEGÍTÉLT) kisebb
                            // betűvel fér el a fix 76 pt-es oszlopban.
                            .font(.system(size: finish.count > 4 ? 9.5 : 12, weight: .bold))
                            .lineLimit(1)
                            .foregroundStyle(AppTheme.primaryText)
                            .accessibilityIdentifier("match.ft.\(match.id)")
                    }
                }
            } else if let clock {
                HStack(spacing: 4) {
                    if clock.isEstimated { LiveDot() }
                    Text(clock.text)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(AppTheme.liveGreen)
                        .accessibilityIdentifier("match.clock.\(match.id)")
                }
            } else if !match.timeDisplay.isEmpty {
                // S231: a pontos kezdesi ido az elso informacio a napi
                // listaban; a datum korabban teljesen kiszoritotta.
                Text(match.timeDisplay)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("match.kickoff.\(match.id)")
                if let zone = match.kickoffZoneLabel {
                    zoneCaption(zone)
                }
            } else if let note = match.kickoffNote {
                Text(note)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(2)
            } else if !match.dayLabel.isEmpty {
                Text(match.dayLabel)
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
        }
        .frame(width: Self.kickoffWidth, alignment: .leading)
    }

    /// A kezdési idő időzóna-felirata („Budapest idő”): a kártya órája a
    /// Budapest-nap naptárában jár, ezt ki kell mondani — ugyanúgy, ahogy a
    /// hero és az adatlap teszi. A 76 pt-os oszlopban kicsi, zsugorodó betű.
    private func zoneCaption(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(AppTheme.tertiaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityIdentifier("match.zone.\(match.id)")
    }

    /// Két csapatnév a címerrel. A forduló kizárólag a liga fejlécében jelenik
    /// meg — a kártyán duplikált lenne (S208).
    private var teamsColumn: some View {
        VStack(alignment: .leading, spacing: 2) {
            teamLine(match.home, logo: match.homeLogo, weight: .semibold)
            teamLine(match.away, logo: match.awayLogo, weight: .medium)
            if let note = match.unresolvedPairNote {
                Text(note)
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("match.unresolved-pair.\(match.id)")
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func teamLine(_ name: String, logo: String?, weight: Font.Weight) -> some View {
        HStack(spacing: 8) {
            CrestLogo(name: name, path: logo, store: logos, size: isCompact ? 18 : 22)
            Text(name)
                .font(.appText(isCompact ? 13 : 14, weight: weight))
                .foregroundStyle(AppTheme.primaryText.opacity(weight == .semibold ? 1 : 0.9))
        }
    }

    private var scoreColumn: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(match.scoreText)
                .font(.scoreboard(isCompact ? 17 : 19, weight: .bold))
                .foregroundStyle(match.finalScore == nil ? AppTheme.secondaryText : AppTheme.primaryText)
                .lineLimit(1)
            if let note = match.scoreNote {
                Text(note)
                    .font(.appLabel(8))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("match.score-note.\(match.id)")
            }
        }
        .frame(minWidth: 56, alignment: .trailing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(match.scoreDisplay?.accessibilityText ?? match.scoreText)
    }

    /// Egyetlen piac-csoport: 1X2, illetve 1X2 híján a BTTS/2,5 pár
    /// (`MatchCardModel.listOddsPills`). A csoport szélessége a 180 pt-os
    /// oszlop alatt marad, ezért fix mérettel rajzoljuk — így a sor nem tud
    /// a kártyájánál szélesebbre nőni (S264).
    private var modelSummaryLine: String? {
        guard let summary, let home = summary.home, let draw = summary.draw, let away = summary.away else {
            return nil
        }
        return "Modell \(AnalysisDisplay.percent(home)) · \(AnalysisDisplay.percent(draw)) · \(AnalysisDisplay.percent(away))"
    }

    private var valueSignal: DayValueSignal? {
        guard let summary else { return nil }
        let odds = match.odds
        let quotes = DayQuoteSet(home: odds?.home, draw: odds?.draw, away: odds?.away,
                                 bttsYes: odds?.bttsYes, bttsNo: odds?.bttsNo,
                                 over25: odds?.over25, under25: odds?.under25)
        return DayValueSignalBuilder.bestSignal(model: summary, quotes: quotes)
    }

    @ViewBuilder
    private var oddsBlock: some View {
        let pills = match.listOddsPills
        if !pills.isEmpty || (!isCompact && modelSummaryLine != nil) || valueSignal != nil {
            VStack(alignment: .trailing, spacing: 3) {
                if !pills.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(pills) { pill in
                            oddsPill(pill)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                if !isCompact, let line = modelSummaryLine {
                    Text(line)
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .help("Modell-valószínűség (1X2), nem ellenőrzött")
                        .accessibilityLabel("Modell-valószínűség: \(line.replacingOccurrences(of: "Modell ", with: ""))")
                        .accessibilityIdentifier("match.model.\(match.id)")
                }
                if let signal = valueSignal {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8, weight: .bold))
                        Text("\(AnalysisDisplay.outcomeTitle(signal.outcome, market: signal.market)) \(AnalysisDisplay.signedPercent(signal.edge))")
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                    }
                    .foregroundStyle(AppTheme.valueGold)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppTheme.valueGold.opacity(0.12), in: Capsule())
                    .help("Modell–piac eltérés: \(AnalysisDisplay.marketTitle(signal.market)) \(AnalysisDisplay.outcomeTitle(signal.outcome, market: signal.market)), várható érték \(AnalysisDisplay.signedPercent(signal.expectedValue))")
                    .accessibilityLabel("Értékjelölt: \(AnalysisDisplay.marketTitle(signal.market)) \(AnalysisDisplay.outcomeTitle(signal.outcome, market: signal.market)), modell-előny \(AnalysisDisplay.signedPercent(signal.edge))")
                    .accessibilityIdentifier("match.value.\(match.id)")
                }
            }
        }
    }

    private func oddsPill(_ pill: OddsPill) -> some View {
        HStack(spacing: 4) {
            Text(pill.label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(pill.isWinner ? AppTheme.accent : AppTheme.secondaryText)
            Text(pill.value)
                .font(.system(size: 12, weight: pill.isWinner ? .bold : .medium).monospacedDigit())
                .foregroundStyle(pill.isWinner ? AppTheme.accent : AppTheme.primaryText.opacity(0.85))
        }
        // S264: 7 pt oldalpaddel a három 1X2 pill belefér a 180 pt-os
        // odds-oszlopba (174 pt), így a kártya nem nő a tartalmához.
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            pill.isWinner ? AppTheme.accent.opacity(0.16) : AppTheme.surface,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(pill.isWinner ? AppTheme.accent.opacity(0.5) : Color.clear)
        )
    }
}

struct LiveDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = false

    var body: some View {
        Circle()
            .fill(AppTheme.liveGreen)
            .frame(width: 6, height: 6)
            .opacity(on ? 1 : 0.3)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    on = true
                }
            }
    }
}
