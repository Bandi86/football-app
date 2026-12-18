import SwiftUI
import FootballAppCore

/// FM27-inspirált főoldali dashboard (100% széles): KPI-k, gyorsszűrők,
/// widgetek (nap fókusza, értékjelöltek, adatlefedettség, piacmélység,
/// Elo-különbségek, ligák a napon). Minden widget a valós napi adatból dolgozik.
struct ReformHomeDashboard: View {
    let overview: DayOverview
    let matches: [DayMatch]
    let summaries: [UUID: DayMatchPredictionSummaryDTO]
    let onSelectCompetition: (UUID, String) -> Void
    let onSelectMatch: (UUID) -> Void
    @Binding var valueOnly: Bool
    @Binding var compactMode: Bool
    /// Alacsony ablakban (pl. a 680 pt-os alapméretben) a 2×3-as rács
    /// 400 pt-ja majdnem teljesen elnyelné a meccslistát (32 pt maradt).
    /// Ilyenkor egy vízszintesen görgethető sorba rendezzük a widgeteket,
    /// hogy a lista legalább ~200 pt magas maradjon.
    var compactHeight: Bool = false

    private var valueSignals: [DayValueMatchSignal] {
        DayValueSignalBuilder.topSignals(matches: matches, summaries: summaries, limit: 3)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            topBar
            widgetGrid
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            kpi("Meccs", value: overview.total, tint: AppTheme.primaryText, id: "total")
            kpi("Élő", value: overview.live, tint: AppTheme.liveGreen, id: "live")
            kpi("Következik", value: overview.upcoming, tint: AppTheme.accent, id: "upcoming")
            kpi("Lezárt", value: overview.finished, tint: AppTheme.secondaryText, id: "finished")
            kpi("Oddsos", value: overview.withOdds, tint: AppTheme.info, id: "odds")
            kpi("Modell", value: overview.withModel, tint: AppTheme.accent, id: "model")
            kpi("Érték", value: overview.valueCandidates, tint: AppTheme.valueGold, id: "value")
            Spacer(minLength: 4)
            Button { valueOnly.toggle() } label: {
                Text("Értékjelölt")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(valueOnly ? AppTheme.valueGold : AppTheme.secondaryText)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(valueOnly ? AppTheme.valueGold.opacity(0.14) : AppTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(valueOnly ? AppTheme.valueGold.opacity(0.5) : AppTheme.hairline))
            }
            .buttonStyle(.plain)
            .help("Csak a legalább 3%-os modell-eltéréssel rendelkező meccsek")
            .accessibilityIdentifier("day.valueOnly")
            .accessibilityLabel("Értékjelölt szűrő")
            HStack(spacing: 0) {
                densityButton("Kártyás", active: !compactMode, id: "cards") { compactMode = false }
                densityButton("Kompakt", active: compactMode, id: "compact") { compactMode = true }
            }
            .background(AppTheme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(AppTheme.hairline))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Nézet sűrűsége")
        }
    }

    @ViewBuilder
    private var widgetGrid: some View {
        if compactHeight {
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 10) {
                    liveAndNextWidget.frame(width: 300)
                    valueWidget.frame(width: 300)
                    coverageWidget.frame(width: 300)
                    marketDepthWidget.frame(width: 300)
                    eloWidget.frame(width: 300)
                    competitionsWidget.frame(width: 300)
                }
            }
            .accessibilityIdentifier("dashboard.widgets.scroll")
        } else {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                alignment: .leading,
                spacing: 10
            ) {
                liveAndNextWidget
                valueWidget
                coverageWidget
                marketDepthWidget
                eloWidget
                competitionsWidget
            }
        }
    }

    private var liveAndNextWidget: some View {
        let items = overview.insights.filter { $0.kind == .liveNow || $0.kind == .nextKickoff || $0.kind == .eloGap }
        return widgetCard(title: "Nap fókusza", symbol: "sparkles") {
            if items.isEmpty {
                emptyText("Ma nincs kiemelt fókuszpont.")
            } else {
                ForEach(items) { insight in
                    Button { onSelectMatch(insight.matchId) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: insight.kind.symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 14)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(insight.title).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
                                Text(insight.detail).font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.insight.\(insight.kind.rawValue)")
                }
            }
        }
    }

    private var valueWidget: some View {
        let signals = valueSignals
        return widgetCard(title: "Értékjelöltek", symbol: "bolt.fill") {
            if signals.isEmpty {
                emptyText("Nincs legalább 3%-os modell–piac eltérés a napon.")
            } else {
                ForEach(signals) { item in
                    Button { onSelectMatch(item.matchId) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(item.homeName) – \(item.awayName)")
                                    .font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText).lineLimit(1)
                                Text("\(AnalysisDisplay.outcomeTitle(item.signal.outcome, market: item.signal.market)) · \(AnalysisDisplay.marketTitle(item.signal.market))")
                                    .font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            ReformEdgeChip(edge: item.signal.edge, expectedValue: item.signal.expectedValue)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.value.\(item.matchId.uuidString)")
                }
            }
        }
    }

    private var coverageWidget: some View {
        let total = max(overview.total, 1)
        let oddsShare = Double(overview.withOdds) / Double(total)
        let modelShare = Double(overview.withModel) / Double(total)
        return widgetCard(title: "Adatlefedettség", symbol: "chart.bar.fill") {
            progressRow("Piaci odds", share: oddsShare, detail: "\(overview.withOdds) / \(overview.total)", tint: AppTheme.info)
            progressRow("Modell", share: modelShare, detail: "\(overview.withModel) / \(overview.total)", tint: AppTheme.accent)
            progressRow("Értékjelölt", share: Double(overview.valueCandidates) / Double(total), detail: "\(overview.valueCandidates) / \(overview.total)", tint: AppTheme.valueGold)
        }
    }

    private var marketDepthWidget: some View {
        let top = matches.compactMap { match -> (DayMatch, Int)? in
            guard let count = match.marketCount, count > 0 else { return nil }
            return (match, count)
        }.sorted { ($0.1, $0.0.id.uuidString) > ($1.1, $1.0.id.uuidString) }.prefix(3)
        return widgetCard(title: "Piacmélység", symbol: "chart.bar.doc.horizontal") {
            if top.isEmpty {
                emptyText("Ehhez a naphoz nincs részletes piacadat.")
            } else {
                ForEach(Array(top), id: \.0.id) { match, count in
                    Button { onSelectMatch(match.id) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(match.home) – \(match.away)")
                                    .font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText).lineLimit(1)
                                Text(match.competitionName ?? "—")
                                    .font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text("\(count) piac")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(AppTheme.info)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.marketDepth.\(match.id.uuidString)")
                }
            }
        }
    }

    private var eloWidget: some View {
        let top = matches.compactMap { match -> (DayMatch, Double)? in
            guard let h = match.homeElo, let a = match.awayElo else { return nil }
            return (match, abs(h - a))
        }.sorted { ($0.1, $0.0.id.uuidString) > ($1.1, $1.0.id.uuidString) }.prefix(3)
        return widgetCard(title: "Legnagyobb Elo-különbség", symbol: "chart.line.uptrend.xyaxis") {
            if top.isEmpty {
                emptyText("Ehhez a naphoz nincs Elo-adat.")
            } else {
                ForEach(Array(top), id: \.0.id) { match, gap in
                    Button { onSelectMatch(match.id) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(match.home) – \(match.away)")
                                    .font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText).lineLimit(1)
                                if let h = match.homeElo, let a = match.awayElo {
                                    Text("\(Int(h.rounded())) vs \(Int(a.rounded()))")
                                        .font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                            Text("\(Int(gap.rounded()))")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                .foregroundStyle(AppTheme.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.elo.\(match.id.uuidString)")
                }
            }
        }
    }

    private var competitionsWidget: some View {
        var counts: [UUID: (String, Int)] = [:]
        for match in matches {
            guard let id = match.competitionId else { continue }
            let name = match.competitionName ?? "Verseny"
            counts[id, default: (name, 0)].1 += 1
        }
        let top = counts.sorted { $0.value.1 > $1.value.1 || ($0.value.1 == $1.value.1 && $0.value.0 < $1.value.0) }.prefix(4)
        return widgetCard(title: "Ligák a napon", symbol: "trophy") {
            if top.isEmpty {
                emptyText("Nincs verseny ehhez a naphoz.")
            } else {
                ForEach(Array(top), id: \.key) { id, info in
                    Button { onSelectCompetition(id, info.0) } label: {
                        HStack(spacing: 8) {
                            Text(info.0)
                                .font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("\(info.1) meccs")
                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dashboard.competition.\(id.uuidString)")
                }
            }
        }
    }

    private func widgetCard<Content: View>(title: String, symbol: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(AppTheme.accent)
                Text(title).sectionLabel()
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, minHeight: 172, maxHeight: 172, alignment: .topLeading)
        .appCard()
    }

    private func progressRow(_ label: String, share: Double, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.appText(10, weight: .medium)).foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text(detail).font(.system(size: 9.5, weight: .medium).monospacedDigit()).foregroundStyle(AppTheme.secondaryText)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.surfaceElevated)
                    Capsule().fill(tint).frame(width: max(2, geo.size.width * CGFloat(min(1, max(0, share)))))
                }
            }
            .frame(height: 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(detail)")
    }

    private func emptyText(_ text: String) -> some View {
        Text(text).font(.appText(10)).foregroundStyle(AppTheme.tertiaryText)
    }

    private func kpi(_ label: String, value: Int, tint: Color, id: String) -> some View {
        HStack(spacing: 5) {
            Text("\(value)").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(tint)
            Text(label).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).textCase(.uppercase)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(AppTheme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(AppTheme.hairline))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier("day.overview.kpi.\(id)")
    }

    private func densityButton(_ title: String, active: Bool, id: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? AppTheme.primaryText : AppTheme.secondaryText)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(active ? AppTheme.surfaceElevated : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier("day.view.\(id)")
    }
}
