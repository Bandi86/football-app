import SwiftUI
import FootballAppCore

struct MatchDetailContent: View {
    let detail: MatchDetail
    let micro: MatchMicro?
    let markets: MarketsResponseDTO?
    let prediction: ShadowPrediction?
    var analysis: MatchAnalysisResponseDTO? = nil
    var homeMetrics: TeamMetricsResponseDTO? = nil
    var awayMetrics: TeamMetricsResponseDTO? = nil
    let notes: [MatchNoteDTO]
    let history: [HistoryEntryDTO]
    let onAddNote: (String, String) async -> Void
    let logos: LogoStore
    /// `nil` = kitölti a rendelkezésre álló szélességet (jobb panel).
    var contentMaxWidth: CGFloat? = 860
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void
    /// Entitáslinkek: a csapat és a verseny azonosítója a `MatchDetail`-ből jön.
    let onSelectTeam: (UUID, String) -> Void
    let onSelectCompetition: (UUID, String) -> Void
    let onSelectPlayer: (UUID) -> Void

    /// A kezdés egységes megjelenítése: `date_only` esetén nincs hamis óra.
    private var kickoffDisplay: DetailPresentation.KickoffDisplay {
        DetailPresentation.kickoffDisplay(
            precision: detail.kickoffPrecision,
            kickoffAt: detail.kickoffAt
        )
    }

    /// Ugyanaz az elavultsági szabály, mint a napi kártyán: a 6 óránál
    /// régebbi `live` sor nem számít élőnek.
    private var isLive: Bool {
        MatchCardModel.isLiveNow(
            status: detail.status,
            kickoffAt: detail.kickoffAt,
            now: Date()
        )
    }

    /// Lezárt meccsnél a mérkőzés adatai a fontosak — a pre-match csak háttér.
    private var isFinished: Bool {
        detail.status == "finished" || detail.status == "awarded"
    }

    /// A kijelzett/olvasott státusz a hero szabálya szerint.
    private var effectiveStatus: String {
        MatchCardModel.effectiveStatus(
            status: detail.status,
            kickoffAt: detail.kickoffAt,
            now: Date()
        )
    }

    /// A hero eredménye ugyanabból a szabályból jön, mint a kártyáé: a
    /// hosszabbításos meccsnél nem esik vissza a rendes játékidőre, és a
    /// jelzés a megjelenített számhoz tartozik.
    private var scoreDisplay: ScoreDisplay? {
        ScoreDisplay(
            homeFt: detail.homeFt, awayFt: detail.awayFt,
            homeEt: detail.homeEt, awayEt: detail.awayEt,
            homePens: detail.homePens, awayPens: detail.awayPens
        )
    }

    private var scoreText: String { scoreDisplay?.text ?? "–" }

    private var scoreNote: String? { scoreDisplay?.note }

    /// A kompakt kontextus-sáv értéke: lezárt meccsnél az eredmény,
    /// egyébként a pontos kezdés — `date_only`-nál nincs hamis óra.
    private var contextValue: String {
        if DetailPresentation.resultIsFinal(status: detail.status) { return scoreText }
        return kickoffDisplay.isExact ? kickoffDisplay.primary : kickoffDisplay.gridText
    }

    private var hasStats: Bool {
        let counters: [Int?] = [
            detail.homeShots, detail.awayShots, detail.homeShotsOnTarget,
            detail.awayShotsOnTarget, detail.homeCorners, detail.awayCorners,
            detail.homeYellow, detail.awayYellow, detail.homeRed, detail.awayRed,
            detail.homeFouls, detail.awayFouls,
        ]
        return counters.contains { $0 != nil } || detail.homeXg != nil || detail.awayXg != nil
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedSection: Section = .overview

    /// A szekciók közös, tesztelt leírója a Core-ban él; a fül-sor, a
    /// horgonyok és az üres állapotok is innen jönnek.
    private typealias Section = MatchDetailSection

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                sectionNavigation(proxy: proxy)
                MatchDetailContextBar(
                    competition: detail.competitionName,
                    country: detail.countryName,
                    round: MatchCardModel.roundText(for: detail.roundLabel),
                    value: contextValue,
                    status: MatchRowView.statusLabel(for: effectiveStatus),
                    accessibilityPrefix: accessibilityPrefix
                )
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.xl) {
                        ForEach(orderedSections, id: \.self) { section in
                            sectionView(section)
                        }
                    }
                    .padding(AppTheme.Spacing.xl)
                    .frame(maxWidth: contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("\(accessibilityPrefix).scroll")
                .coordinateSpace(name: Self.scrollSpace)
                .onPreferenceChange(SectionTopKey.self) { tops in
                    syncSelectedSection(with: tops)
                }
            }
        }
    }

    private func sectionNavigation(proxy: ScrollViewProxy) -> some View {
        DetailTabStrip(
            items: orderedSections.map { section in
                DetailTabItem(id: section.rawValue,
                              title: section.title,
                              symbol: section.symbol,
                              isEnabled: isAvailable(section))
            },
            selectedID: selectedSection.rawValue,
            containerIdentifier: "\(accessibilityPrefix).sections",
            containerLabel: "Meccsrészletező szekciók",
            identifier: { item in
                guard let section = Section(rawValue: item.id) else {
                    return "\(accessibilityPrefix).section.\(item.id)"
                }
                return section.controlID(prefix: accessibilityPrefix)
            },
            onSelect: { item in
                guard let section = Section(rawValue: item.id) else { return }
                selectedSection = section
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    proxy.scrollTo(section.anchorID(prefix: accessibilityPrefix), anchor: .top)
                }
            }
        )
    }

    /// A fázis a meccs állapotából: lezárt, élő vagy kezdés előtti.
    private var detailPhase: MatchDetailSection.Phase {
        if isFinished { return .finished }
        if isLive { return .live }
        return .upcoming
    }

    /// A fül-sor és a tartalom közös sorrendje (S285).
    private var orderedSections: [Section] { Section.ordered(for: detailPhase) }

    /// Egy szekció tartalma a közös sorrendből. Az áttekintés mindig
    /// elérhető; a többi őszinte üres állapotot kap, ha nincs adata.
    @ViewBuilder
    private func sectionView(_ section: Section) -> some View {
        switch section {
        case .overview:
            detailSection(.overview) { overviewContent }
        case .analysis:
            renderedSection(.analysis) { analysisContent }
        case .prematch:
            renderedSection(.prematch) {
                if isFinished {
                    Text("Pre-match adatok (a meccs előtt)")
                        .font(.appLabel(11))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier("\(accessibilityPrefix).prematch.disclosure")
                }
                if isAvailable(.prematch) {
                    prematchContent
                }
            }
        case .events:
            renderedSection(.events) { eventsContent }
            // A forma-sor a S39 vizuális átalakításban kimaradt
            // a részletezőből, de a kapcsolódó meccsek lánca
            // (és az akadálymentes hivatkozások) ezen múlnak.
            if isFinished,
               !(detail.homeForm ?? []).isEmpty || !(detail.awayForm ?? []).isEmpty {
                FormStrip(
                    homeName: detail.homeName,
                    awayName: detail.awayName,
                    homeForm: detail.homeForm ?? [],
                    awayForm: detail.awayForm ?? [],
                    accessibilityPrefix: accessibilityPrefix,
                    onSelectMatch: onSelectMatch
                )
            }
        case .h2h:
            renderedSection(.h2h) { h2hContent }
        case .stats:
            renderedSection(.stats) { statsContent }
        case .lineups:
            renderedSection(.lineups) { lineupsContent }
        case .shots:
            renderedSection(.shots) { shotsContent }
        case .odds:
            renderedSection(.odds) { oddsContent }
        case .research:
            renderedSection(.research) { researchContent }
        }
    }

    /// A görgetett tartalom koordináta-tere: ehhez képest mérjük a szekciók
    /// felső élét, hogy a fül-sáv kövesse, hol jár a felhasználó.
    private static let scrollSpace = "match.detail.scroll"

    /// A szekciók felső éle a görgető koordináta-terében.
    private struct SectionTopKey: PreferenceKey {
        static var defaultValue: [MatchDetailSection: CGFloat] { [:] }
        static func reduce(value: inout [MatchDetailSection: CGFloat],
                           nextValue: () -> [MatchDetailSection: CGFloat]) {
            value.merge(nextValue(), uniquingKeysWith: { $1 })
        }
    }

    /// A legutóbbi látható szekció a felső él alapján; a fül-sáv ezt jelöli.
    private func syncSelectedSection(with tops: [Section: CGFloat]) {
        let active = Section.active(in: orderedSections, tops: tops)
        if active != selectedSection {
            selectedSection = active
        }
    }

    private func detailSection<Content: View>(
        _ section: Section,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
            content()
        }
        .id(section.anchorID(prefix: accessibilityPrefix))
        .background(
            GeometryReader { geometry in
                Color.clear.preference(
                    key: SectionTopKey.self,
                    value: [section: geometry.frame(in: .named(Self.scrollSpace)).minY]
                )
            }
        )
    }

    /// A szekció mindenképpen megjelenik; ha az adata nincs, az üres állapot
    /// maga mondja el, mi hiányzik. A meglévő tartalom így nem tűnik el.
    @ViewBuilder
    private func renderedSection<Content: View>(_ section: Section,
                                                @ViewBuilder content: () -> Content) -> some View {
        detailSection(section) {
            if isAvailable(section) {
                content()
            } else {
                DetailSectionEmptyState(section: section,
                                        accessibilityPrefix: accessibilityPrefix)
            }
        }
    }

    private func isAvailable(_ section: Section) -> Bool {
        switch section {
        case .overview:
            return true
        case .analysis:
            return analysis != nil
        case .prematch:
            return detail.homePrematch != nil || detail.awayPrematch != nil
        case .events:
            return !(detail.incidents ?? []).isEmpty
                || TimelineEmptyStateRules.shouldShowTimelineEmptyState(
                    status: detail.status,
                    incidents: detail.incidents
                )
        case .h2h:
            return detail.h2hSummary != nil
                || !(detail.headToHead ?? []).isEmpty
                || !(detail.homeForm ?? []).isEmpty
                || !(detail.awayForm ?? []).isEmpty
                || !(detail.homeNext ?? []).isEmpty
                || !(detail.awayNext ?? []).isEmpty
        case .stats:
            return hasStats || !(detail.tableSlice ?? []).isEmpty
                || !(micro?.teamStats.isEmpty ?? true)
                || homeMetrics != nil || awayMetrics != nil
        case .lineups:
            return !(micro?.lineups.isEmpty ?? true) || !(micro?.playerStats.isEmpty ?? true)
        case .shots:
            return !(micro?.shots.isEmpty ?? true)
        case .odds:
            return detail.odds?.hasAnyValue == true || !(markets?.quotes.isEmpty ?? true)
                || prediction != nil
        case .research:
            return detail.insight != nil || !(detail.links ?? []).isEmpty
                || !notes.isEmpty || !history.isEmpty
        }
    }

    @ViewBuilder
    private var overviewContent: some View {
        MatchHeroHeader(
            detail: detail,
            scoreText: scoreText,
            scoreNote: scoreNote,
            isLive: isLive,
            logos: logos,
            accessibilityPrefix: accessibilityPrefix,
            onSelectTeam: onSelectTeam,
            onSelectCompetition: onSelectCompetition
        )

        ReformMatchKpiStrip(detail: detail, analysis: analysis, prediction: prediction)

        if let note = MatchCardModel.unresolvedPairNote(home: detail.homeName,
                                                        away: detail.awayName) {
            Text(note)
                .font(.appLabel(10))
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("\(accessibilityPrefix).unresolved-pair")
        }

        if isFinished, detail.homePrematch != nil, detail.awayPrematch != nil {
            PrematchVsActualBlock(
                home: detail.homePrematch,
                away: detail.awayPrematch,
                detail: detail,
                accessibilityPrefix: accessibilityPrefix
            )
        }

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12)],
                  alignment: .leading, spacing: 12) {
            DetailSectionCard(title: "Bevezető", symbol: "text.alignleft",
                              warning: detail.insight?.previewHu != nil ? "Generált — nem ellenőrzött" : nil,
                              accessibilityID: "\(accessibilityPrefix).block.intro.card") {
                IntroBlock(
                    preview: detail.insight?.previewHu,
                    competition: detail.competitionName,
                    round: detail.roundLabel,
                    kickoff: kickoffDisplay.fullText,
                    status: MatchRowView.statusLabel(for: effectiveStatus),
                    accessibilityPrefix: accessibilityPrefix
                )
            }

            DetailSectionCard(title: "Hiányzók, sérülések", symbol: "cross.case",
                              note: "Forrás-tény",
                              accessibilityID: "\(accessibilityPrefix).block.availability.card") {
                AvailabilityBlock(
                    injuries: detail.insight?.injuries?.items ?? [],
                    homeName: detail.homeName,
                    awayName: detail.awayName,
                    homeLogo: detail.homeLogo,
                    awayLogo: detail.awayLogo,
                    logos: logos,
                    accessibilityPrefix: accessibilityPrefix
                )
            }

            DetailSectionCard(title: "Kulcsjátékosok", symbol: "star",
                              warning: "Forrás szerinti szerep — nem megerősített kezdő",
                              accessibilityID: "\(accessibilityPrefix).block.keyplayers.card") {
                KeyPlayersBlock(
                    micro: micro,
                    incidents: detail.incidents,
                    homeName: detail.homeName,
                    awayName: detail.awayName,
                    homeLogo: detail.homeLogo,
                    awayLogo: detail.awayLogo,
                    logos: logos,
                    accessibilityPrefix: accessibilityPrefix,
                    onSelectPlayer: onSelectPlayer
                )
            }
        }

        VerificationStrip(
            gateState: detail.gateState,
            ruleSetVersion: detail.gateRuleSetVersion,
            evaluatedAt: detail.gateEvaluatedAt,
            blockers: detail.gateBlockers
        )
        .accessibilityIdentifier("\(accessibilityPrefix).verification")
    }

    @ViewBuilder
    private var analysisContent: some View {
        if let analysis {
            ReformAnalysisPanel(analysis: analysis)
                .accessibilityIdentifier("\(accessibilityPrefix).block.analysis")
            ReformContextFactsCard(analysis: analysis)
            if !analysis.form.home.isEmpty || !analysis.form.away.isEmpty {
                DetailSectionCard(title: "Forma", symbol: "circle.grid.3x3",
                                  accessibilityID: "\(accessibilityPrefix).block.form") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(detail.homeName).font(.appText(11, weight: .semibold))
                            Spacer()
                            ReformFormDots(outcomes: analysis.form.home.map(\.outcome))
                        }
                        HStack {
                            Text(detail.awayName).font(.appText(11, weight: .semibold))
                            Spacer()
                            ReformFormDots(outcomes: analysis.form.away.map(\.outcome))
                        }
                    }
                    .accessibilityIdentifier("\(accessibilityPrefix).form")
                }
            }
        }
    }

    @ViewBuilder
    private var prematchContent: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12)],
                  alignment: .leading, spacing: 12) {
            PrematchMetricsBlock(
                home: detail.homePrematch,
                away: detail.awayPrematch,
                homeName: detail.homeName,
                awayName: detail.awayName,
                accessibilityPrefix: accessibilityPrefix
            )
            if detail.insight?.seasonStats != nil {
                SeasonComparisonBlock(
                    stats: detail.insight?.seasonStats,
                    homeName: detail.homeName,
                    awayName: detail.awayName,
                    generatedAt: detail.insight?.capturedAt,
                    accessibilityPrefix: accessibilityPrefix
                )
            }
        }
    }

    @ViewBuilder
    private var h2hContent: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12)],
                  alignment: .leading, spacing: 12) {
            HeadToHeadWidget(
                summary: detail.h2hSummary,
                entries: detail.headToHead ?? [],
                homeName: detail.homeName,
                awayName: detail.awayName,
                accessibilityPrefix: accessibilityPrefix,
                onSelectMatch: onSelectMatch
            )
            if !(detail.homeNext ?? []).isEmpty || !(detail.awayNext ?? []).isEmpty {
                DetailSectionCard(
                    title: "Következő meccsek",
                    symbol: "calendar",
                    accessibilityID: "\(accessibilityPrefix).block.next"
                ) {
                    NextMatchesStrip(
                        homeName: detail.homeName,
                        awayName: detail.awayName,
                        homeNext: detail.homeNext ?? [],
                        awayNext: detail.awayNext ?? [],
                        accessibilityPrefix: accessibilityPrefix,
                        onSelectMatch: onSelectMatch
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var eventsContent: some View {
        if let incidents = detail.incidents, !incidents.isEmpty {
            MatchTimeline(
                homeName: detail.homeName,
                awayName: detail.awayName,
                incidents: incidents
            )
        } else if TimelineEmptyStateRules.shouldShowTimelineEmptyState(
            status: detail.status,
            incidents: detail.incidents
        ) {
            MatchTimelineEmptyState()
        }

    }

    @ViewBuilder
    private var statsContent: some View {
        let teamStats = micro?.teamStats ?? .empty
        VStack(alignment: .leading, spacing: 12) {
            if !teamStats.isEmpty {
                ReformDetailedStatsCard(
                    detail: detail,
                    teamStats: teamStats,
                    accessibilityPrefix: accessibilityPrefix
                )
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12)],
                      alignment: .leading, spacing: 12) {
                if detail.showsLeagueTable, let tableSlice = detail.tableSlice, !tableSlice.isEmpty {
                    DetailSectionCard(
                        title: "Tabella · környezet",
                        symbol: "tablecells",
                        accessibilityID: "\(accessibilityPrefix).block.table"
                    ) {
                        StandingsSlice(
                            homeName: detail.homeName,
                            awayName: detail.awayName,
                            rows: tableSlice,
                            store: logos
                        )
                        .accessibilityIdentifier("\(accessibilityPrefix).table")
                    }
                }
                if hasStats && teamStats.isEmpty {
                    DetailSectionCard(
                        title: "Meccsstatisztika",
                        symbol: "chart.bar.xaxis",
                        note: DetailPresentation.sourceLabel(detail.statsSource),
                        accessibilityID: "\(accessibilityPrefix).block.stats"
                    ) {
                        StatsDuel(
                            homeName: detail.homeName,
                            awayName: detail.awayName,
                            rows: statRows,
                            source: nil
                        )
                        .accessibilityIdentifier("\(accessibilityPrefix).stats")
                    }
                }
                if hasStats || !teamStats.isEmpty {
                    DetailSectionCard(
                        title: "Csapat-radar",
                        symbol: "hexagon",
                        accessibilityID: "\(accessibilityPrefix).block.radar"
                    ) {
                        ReformTeamRadarView(detail: detail, teamStats: teamStats)
                            .accessibilityIdentifier("\(accessibilityPrefix).radar")
                    }
                }
            }
            if homeMetrics != nil || awayMetrics != nil {
                MatchAdvancedMetricsCard(
                    home: homeMetrics,
                    away: awayMetrics,
                    homeName: detail.homeName,
                    awayName: detail.awayName,
                    accessibilityPrefix: accessibilityPrefix
                )
            }
        }
    }

    @ViewBuilder
    private var lineupsContent: some View {
        if let micro, !micro.lineups.isEmpty {
            DetailSectionCard(
                title: "Felállás",
                symbol: "soccerball",
                accessibilityID: "\(accessibilityPrefix).block.lineups"
            ) {
                ReformLineupPitchView(
                    lineups: micro.lineups,
                    homeName: detail.homeName,
                    awayName: detail.awayName,
                    onSelectPlayer: onSelectPlayer
                )
            }
        }
        if let micro, !micro.playerStats.isEmpty {
            PlayerStatsPanel(stats: micro.playerStats)
        }
    }

    @ViewBuilder
    private var shotsContent: some View {
        if let micro, !micro.shots.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12)],
                      alignment: .leading, spacing: 12) {
                DetailSectionCard(title: "Lövéskép", symbol: "scope",
                                  accessibilityID: "\(accessibilityPrefix).block.shots.map") {
                    ReformShotMapView(
                        shots: micro.shots,
                        homeName: detail.homeName,
                        awayName: detail.awayName
                    )
                }
                DetailSectionCard(title: "xG-idővonal", symbol: "chart.xyaxis.line",
                                  accessibilityID: "\(accessibilityPrefix).block.shots.xg") {
                    ReformXgTimelineView(shots: micro.shots)
                }
                DetailSectionCard(title: "Lövés-hőtérkép", symbol: "square.grid.3x3.fill",
                                  accessibilityID: "\(accessibilityPrefix).block.shots.heatmap") {
                    ReformShotZoneHeatmap(shots: micro.shots)
                }
            }
        }
    }

    @ViewBuilder
    private var oddsContent: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12)],
                  alignment: .leading, spacing: 12) {
            if let odds = detail.odds, odds.hasAnyValue {
                OddsMatrix(
                    home: odds.home,
                    draw: odds.draw,
                    away: odds.away,
                    bttsYes: odds.bttsYes,
                    bttsNo: odds.bttsNo,
                    over25: odds.over25,
                    under25: odds.under25,
                    source: detail.oddsSource,
                    capturedAt: detail.oddsCapturedAt,
                    showOneXTwo: false
                )
                .accessibilityIdentifier("\(accessibilityPrefix).odds")
            }
            if detail.status == "finished" || detail.status == "awarded" {
                PredictionValidationBlock(
                    research: detail.insight?.prediction,
                    shadow: prediction,
                    detail: detail,
                    accessibilityPrefix: accessibilityPrefix
                )
            }
            if analysis == nil, let prediction {
                DetailSectionCard(
                    title: "Saját predikció",
                    symbol: "brain",
                    warning: "NEM ELLENŐRZÖTT · SHADOW MODELL",
                    accessibilityID: "\(accessibilityPrefix).block.prediction"
                ) {
                    PredictionCard(prediction: prediction, market: detail.odds)
                }
            }
        }
        if let markets, !markets.quotes.isEmpty {
            MarketOddsList(response: markets)
        }
    }

    @ViewBuilder
    private var researchContent: some View {
        if let insight = detail.insight {
            MatchInsightView(insight: insight, accessibilityPrefix: accessibilityPrefix)
        }
        if let links = detail.links, !links.isEmpty {
            SourceLinkList(links: links)
        }
        NotesPanel(notes: notes, onAdd: onAddNote)
        HistoryPanel(entries: history)
    }


    private var statRows: [(label: String, home: Double?, away: Double?, format: String)] {
        var rows: [(String, Double?, Double?, String)] = [
            ("Kapura lövés", detail.homeShotsOnTarget.map(Double.init), detail.awayShotsOnTarget.map(Double.init), "%d"),
            ("Lövés", detail.homeShots.map(Double.init), detail.awayShots.map(Double.init), "%d"),
            ("Szöglet", detail.homeCorners.map(Double.init), detail.awayCorners.map(Double.init), "%d"),
            ("Szabálytalanság", detail.homeFouls.map(Double.init), detail.awayFouls.map(Double.init), "%d"),
            ("Sárga", detail.homeYellow.map(Double.init), detail.awayYellow.map(Double.init), "%d"),
            ("Piros", detail.homeRed.map(Double.init), detail.awayRed.map(Double.init), "%d"),
        ]
        if detail.homeXg != nil || detail.awayXg != nil {
            rows.append(("xG", detail.homeXg, detail.awayXg, "%.2f"))
        }
        return rows.filter { $0.1 != nil || $0.2 != nil }
    }
}


/// Utolsó öt meccs W/D/L chipjei csapatonként; minden chip az ellenfelet és
/// az eredményt is kimondja az akadálymentes felolvasásban.

/// Egységes, őszinte üres állapot a részletező szekcióihoz. Nem adatot
/// talál ki, és nem rejti el a szekciót — a felhasználó látja, mi hiányzik.
private struct DetailSectionEmptyState: View {
    let section: MatchDetailSection
    let accessibilityPrefix: String

    var body: some View {
        DetailSectionCard(title: section.title,
                          symbol: section.symbol,
                          note: "Nincs adat",
                          accessibilityID: "\(accessibilityPrefix).empty.\(section.rawValue)") {
            Text(section.emptyStateText)
                .font(.appText(11))
                .foregroundStyle(AppTheme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Mindig látható kontextus a görgethető részletező felett: verseny, forduló,
/// eredmény/kezdés és státusz. A hero változatlanul megmarad alatta; ez a sáv
/// csak azt biztosítja, hogy görgetés közben se vesszen el a meccs azonosítója.
private struct MatchDetailContextBar: View {
    let competition: String
    let country: String?
    let round: String?
    let value: String
    let status: String
    let accessibilityPrefix: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(competition)
                        .font(.appLabel(11))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let round, !round.isEmpty {
                        Text("· \(round)")
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.accent)
                            .lineLimit(1)
                    }
                }
                if let country, !country.isEmpty {
                    Text(country.uppercased())
                        .font(.appLabel(8))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Text(value)
                .font(.scoreboard(14))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
            Text(status)
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
        }
        .padding(.horizontal, AppTheme.Spacing.m)
        .padding(.vertical, AppTheme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AccessibilityLabels.matchDetailContextLabel(
            competition: competition, country: country, round: round,
            value: value, status: status
        ))
        .accessibilityIdentifier("\(accessibilityPrefix).context-bar")
    }
}
