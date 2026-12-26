import SwiftUI
import FootballAppCore

struct MatchDetailContent: View {
    let detail: MatchDetail
    let micro: MatchMicro?
    let markets: MarketsResponseDTO?
    let prediction: ShadowPrediction?
    /// Napi nézetből megnyitva ez tartalmazhat frissebb élő eredményt, mint
    /// a lassabban frissülő részletező végpont.
    var dayMatch: DayMatch? = nil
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

    private var scoreText: String {
        if let final = scoreDisplay { return final.text }
        if isLive, let home = dayMatch?.homeScore, let away = dayMatch?.awayScore {
            return "\(home) – \(away)"
        }
        return "–"
    }

    private var scoreNote: String? { scoreDisplay?.note }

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
            sectionNavigation
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
                    sectionView(selectedSection)
                        .id(selectedSection)
                        .transition(reduceMotion ? .identity : .opacity)
                }
                .padding(.horizontal, AppTheme.Spacing.xl)
                .padding(.top, AppTheme.Spacing.m)
                .padding(.bottom, AppTheme.Spacing.xl)
                .frame(maxWidth: contentMaxWidth ?? 1360, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("\(accessibilityPrefix).scroll")
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selectedSection)
        }
        .onChange(of: orderedSections) { _, sections in
            if !sections.contains(selectedSection) {
                selectedSection = .overview
            }
        }
    }

    private var sectionNavigation: some View {
        DetailTabStrip(
            items: orderedSections.map { section in
                DetailTabItem(id: section.rawValue,
                              title: section.title,
                              symbol: section.symbol,
                              isEnabled: true)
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
            }
        )
    }

    /// A fázis a meccs állapotából: lezárt, élő vagy kezdés előtti.
    private var detailPhase: MatchDetailSection.Phase {
        if isFinished { return .finished }
        if isLive { return .live }
        return .upcoming
    }

    /// A fül-sor fázissorrendje az adatot tartalmazó részekre szűkítve.
    private var orderedSections: [Section] {
        let available = Set(Section.allCases.filter { isAvailable($0) })
        return Section.ordered(for: detailPhase, available: available)
    }

    /// Egy szekció tartalma a közös, fázis és adat szerint szűrt sorrendből.
    /// Az áttekintés mindig elérhető; az üres állapot adatfrissítési versenyre
    /// és a már elindult meccs hiányzó timeline-jára marad.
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
        case .referee:
            renderedSection(.referee) { refereeContent }
        case .penalties:
            renderedSection(.penalties) { penaltiesContent }
        case .corners:
            renderedSection(.corners) { cornersContent }
        case .research:
            renderedSection(.research) { researchContent }
        }
    }

    private func detailSection<Content: View>(
        _ section: Section,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            if section != .overview {
                sectionHeading(section)
            }
            content()
        }
        .id(section.anchorID(prefix: accessibilityPrefix))
    }

    /// Az elérhető szekció saját tartalmat vagy pontos hiányállapotot mutat;
    /// a rendesen adat nélküli részek nincsenek kitéve üres fülként.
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

    /// Minden szekció saját nagy címet kap a görgetett tartalomban, hogy a
    /// blokkok ne folyjanak össze (a fül-sáv csak navigál, nem cím).
    private func sectionHeading(_ section: Section) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Image(systemName: section.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 18)
            Text(section.title)
                .font(.appText(17, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
            Spacer(minLength: 0)
        }
        .padding(.top, AppTheme.Spacing.s)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(.isHeader)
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
        case .referee:
            return detail.referee != nil || detail.homeYellow != nil || detail.awayYellow != nil
                || detail.homeRed != nil || detail.awayRed != nil || detail.homeFouls != nil || detail.awayFouls != nil
        case .penalties:
            return (detail.incidents ?? []).contains(where: isPenaltyIncident)
                || (detail.homePens != nil && detail.awayPens != nil)
        case .corners:
            return detail.homeCorners != nil || detail.awayCorners != nil
                || detail.homePrematch?.cornersForAvg != nil || detail.awayPrematch?.cornersForAvg != nil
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
        .padding(12)
        .frame(maxWidth: 1120)
        .appCard(elevated: true, accent: isLive)
        .frame(maxWidth: .infinity)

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
        VStack(alignment: .leading, spacing: 12) {
            if analysis != nil || detail.insight?.forebet != nil {
                MatchPreKickoffForecastCard(
                    analysis: analysis,
                    forebet: detail.insight?.forebet,
                    kickoffAt: detail.kickoffAt,
                    accessibilityPrefix: accessibilityPrefix
                )
            }
            if let analysis {
                ReformContextFactsCard(analysis: analysis)
            }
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
            if let forebet = detail.insight?.forebet {
                ForebetInsightView(
                    insight: forebet,
                    homeName: detail.homeName,
                    awayName: detail.awayName,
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
            if detail.showsLeagueTable, let tableSlice = detail.tableSlice, !tableSlice.isEmpty {
                DetailSectionCard(
                    title: "Tabella · \(detail.competitionName) \(detail.seasonLabel)",
                    symbol: "tablecells",
                    note: "Lejátszott mérkőzések alapján",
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12)],
                      alignment: .leading, spacing: 12) {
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
    private var refereeContent: some View {
        DetailSectionCard(
            title: detail.referee ?? "Játékvezetői adatok",
            symbol: "person.badge.shield.checkmark",
            note: detail.referee == nil ? "Név nincs rögzítve" : "A mérkőzéshez rendelt játékvezető",
            accessibilityID: "\(accessibilityPrefix).referee.profile"
        ) {
            let rows = statRows.filter { ["Sárga", "Piros", "Szabálytalanság"].contains($0.label) }
            if rows.isEmpty {
                Text("A játékvezető neve elérhető, a meccshez rögzített lap- és szabálytalanságadat még nem.")
                    .font(.appText(11)).foregroundStyle(AppTheme.secondaryText)
            } else {
                StatsDuel(homeName: detail.homeName, awayName: detail.awayName,
                          rows: rows, source: DetailPresentation.sourceLabel(detail.statsSource))
            }
        }
    }

    @ViewBuilder
    private var penaltiesContent: some View {
        let penaltyEvents = (detail.incidents ?? []).filter {
            isPenaltyIncident($0)
        }
        if !penaltyEvents.isEmpty {
            DetailSectionCard(
                title: "Büntetőesemények",
                symbol: "scope",
                note: "A meccs közben rögzített büntetők és a párbaj eseményei",
                accessibilityID: "\(accessibilityPrefix).penalties.events"
            ) {
                MatchTimeline(homeName: detail.homeName, awayName: detail.awayName, incidents: penaltyEvents)
            }
        }
        if let home = detail.homePens, let away = detail.awayPens {
            DetailSectionCard(
                title: "Tizenegyespárbaj",
                symbol: "target",
                note: "Párbajeredmény; nem a meccsen megítélt büntetők száma",
                accessibilityID: "\(accessibilityPrefix).penalties.shootout"
            ) {
                StatsDuel(homeName: detail.homeName, awayName: detail.awayName,
                          rows: [("Értékesített", Double(home), Double(away), "%d")], source: nil)
            }
        }
    }

    @ViewBuilder
    private var cornersContent: some View {
        if detail.homeCorners != nil || detail.awayCorners != nil {
            DetailSectionCard(
                title: "Meccs szögletei",
                symbol: "flag",
                note: DetailPresentation.sourceLabel(detail.statsSource),
                accessibilityID: "\(accessibilityPrefix).corners.match"
            ) {
                StatsDuel(homeName: detail.homeName, awayName: detail.awayName,
                          rows: [("Szöglet", detail.homeCorners.map(Double.init), detail.awayCorners.map(Double.init), "%d")],
                          source: nil)
            }
        }
        if detail.homePrematch?.cornersForAvg != nil || detail.awayPrematch?.cornersForAvg != nil {
            DetailSectionCard(
                title: "Szögletátlag a meccs előtt",
                symbol: "chart.bar.xaxis",
                note: "Csapatonkénti átlag · mintaszám külön megadva",
                accessibilityID: "\(accessibilityPrefix).corners.prematch"
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    prematchCornerRow(name: detail.homeName, stats: detail.homePrematch)
                    prematchCornerRow(name: detail.awayName, stats: detail.awayPrematch)
                }
            }
        }
    }

    private func prematchCornerRow(name: String, stats: PrematchStats?) -> some View {
        HStack {
            Text(name).font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText)
            Spacer()
            Text(stats?.cornersForAvg.map { String(format: "%.1f", $0) } ?? "–")
                .font(.scoreboard(12, weight: .semibold)).foregroundStyle(AppTheme.accent)
            Text(stats.map { $0.cornersMatches > 0 ? "\($0.cornersMatches) meccs" : "Minta nincs megadva" } ?? "Minta nincs megadva")
                .font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private func isPenaltyIncident(_ incident: MatchIncident) -> Bool {
        switch incident.kind {
        case .missedPenalty, .penaltyShootout:
            return true
        case .goal:
            let detail = incident.detail?.localizedLowercase ?? ""
            return detail.contains("penalty") || detail.contains("büntető")
        default:
            return false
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

/// A saját modell és a Forebet ugyanarra a meccsre rögzített előzetesét
/// egymás mellé teszi. A két forrás külön kártya és külön időbélyeg marad.
private struct MatchPreKickoffForecastCard: View {
    let analysis: MatchAnalysisResponseDTO?
    let forebet: ForebetInsight?
    let kickoffAt: Date
    let accessibilityPrefix: String

    private var forebetOneXTwo: ForebetMarket? {
        forebet?.markets.first { $0.market.lowercased() == "1x2" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Előzetes előrejelzések", systemImage: "chart.xyaxis.line")
                .font(.appText(13, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 10)],
                      alignment: .leading, spacing: 10) {
                if let analysis, let probabilities = analysis.model1x2 {
                    forecastCard(
                        title: "Saját modell",
                        stamp: "\(analysis.model?.modelVersion ?? "Modell") · \(analysis.model?.quality ?? "minőség nincs megadva") · rögzítve \(analysis.model?.asOf.formatted(date: .abbreviated, time: .shortened) ?? "–")",
                        entries: [
                            ("Hazai", AnalysisDisplay.percent(probabilities.home), probabilities.home),
                            ("Döntetlen", AnalysisDisplay.percent(probabilities.draw), probabilities.draw),
                            ("Vendég", AnalysisDisplay.percent(probabilities.away), probabilities.away),
                        ],
                        warning: analysis.model.map { $0.asOf > kickoffAt ? "A modell rögzítése a kezdés után történt." : nil } ?? nil,
                        id: "\(accessibilityPrefix).forecast.model"
                    )
                }
                if let forebet, let market = forebetOneXTwo {
                    let split = market.probSplit ?? []
                    let entries: [(String, String, Double)] = split.count >= 3
                        ? [("Hazai", Self.percent(split[0]), split[0] / 100),
                           ("Döntetlen", Self.percent(split[1]), split[1] / 100),
                           ("Vendég", Self.percent(split[2]), split[2] / 100)]
                        : []
                    forecastCard(
                        title: "Forebet · 1X2",
                        stamp: ForebetPresentation.sourceStamp(capturedAt: forebet.predictionCapturedAt ?? forebet.capturedAt),
                        entries: entries,
                        note: market.pick.map { "Tipp: \($0)" },
                        warning: forebet.predictionCapturedAfterKickoff == true
                            ? "A jóslat a kezdés után rögzült; nem meccs előtti snapshot."
                            : nil,
                        id: "\(accessibilityPrefix).forecast.forebet"
                    )
                }
            }
        }
        .padding(12)
        .appCard(elevated: true)
        .accessibilityIdentifier("\(accessibilityPrefix).forecast.comparison")
        .accessibilityLabel("Előzetes előrejelzések: saját modell és Forebet, külön forrásjelöléssel")
    }

    private func forecastCard(
        title: String,
        stamp: String,
        entries: [(String, String, Double)],
        note: String? = nil,
        warning: String? = nil,
        id: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.appText(11, weight: .semibold)).foregroundStyle(AppTheme.primaryText)
            Text(stamp).font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText).lineLimit(2)
            if entries.isEmpty {
                Text(note ?? "Ehhez a forráshoz nincs teljes 1X2 valószínűség.")
                    .font(.appText(10)).foregroundStyle(AppTheme.secondaryText)
            } else {
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                    HStack(spacing: 7) {
                        Text(entry.0).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 64, alignment: .leading)
                        ProgressView(value: min(max(entry.2, 0), 1))
                            .tint(AppTheme.accent)
                        Text(entry.1).font(.appLabel(9).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            }
            if let note {
                Text(note).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
            }
            if let warning {
                Text(warning).font(.appLabel(9)).foregroundStyle(AppTheme.warning)
            }
        }
        .padding(10)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
        .accessibilityIdentifier(id)
    }

    private static func percent(_ value: Double) -> String {
        "\(Int(value.rounded()))%"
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
        DetailSectionCard(title: "Nincs adat",
                          symbol: section.symbol,
                          accessibilityID: "\(accessibilityPrefix).empty.\(section.rawValue)") {
            Text(section.emptyStateText)
                .font(.appText(11))
                .foregroundStyle(AppTheme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

