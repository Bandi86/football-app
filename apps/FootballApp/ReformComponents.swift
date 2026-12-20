import SwiftUI
import FootballAppCore

/// App-reform közös vizuális komponensei (1a szelet, 2026-12-16).
/// Additív: a meglévő nézeteket még nem módosítja, a következő szeletek
/// építenek rá. Minden komponens saját VoiceOver-címkét ad.

extension AppTheme {
    static let info = Color(hex: 0x5AC8FA)
    static let valueGold = Color(hex: 0xE8B84A)
}

/// 1X2 (vagy bármilyen háromágú) valószínűségi sáv; hiány esetén őszinte üres állapot.
struct ReformProbabilityBar: View {
    let home: Double?
    let draw: Double?
    let away: Double?
    var height: CGFloat = 8

    private var values: (Double, Double, Double)? {
        guard let home, let draw, let away, home.isFinite, draw.isFinite, away.isFinite else {
            return nil
        }
        let sum = home + draw + away
        guard sum > 0 else { return nil }
        return (home / sum, draw / sum, away / sum)
    }

    var body: some View {
        Group {
            if let values {
                GeometryReader { geo in
                    HStack(spacing: 1) {
                        Rectangle().fill(AppTheme.predictionHome)
                            .frame(width: max(0, geo.size.width * values.0 - 1))
                        Rectangle().fill(AppTheme.predictionDraw)
                            .frame(width: max(0, geo.size.width * values.1 - 1))
                        Rectangle().fill(AppTheme.predictionAway)
                    }
                }
            } else {
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .strokeBorder(AppTheme.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .animation(.easeOut(duration: 0.35), value: home)
        .animation(.easeOut(duration: 0.35), value: draw)
        .animation(.easeOut(duration: 0.35), value: away)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let values else { return "Nincs modell-valószínűség" }
        return "Hazai \(AnalysisDisplay.percent(values.0)), döntetlen \(AnalysisDisplay.percent(values.1)), vendég \(AnalysisDisplay.percent(values.2))"
    }
}

struct ReformEdgeChip: View {
    let edge: Double?
    let expectedValue: Double?

    init(edge: Double?, expectedValue: Double? = nil) {
        self.edge = edge
        self.expectedValue = expectedValue
    }

    private var tint: Color {
        switch AnalysisDisplay.edgeStrength(edge) {
        case .strong: return AppTheme.valueGold
        case .positive: return AppTheme.accent
        case .neutral: return AppTheme.secondaryText
        case .negative: return AppTheme.warning
        case .none: return AppTheme.tertiaryText
        }
    }

    var body: some View {
        Text(edge.map { AnalysisDisplay.signedPercent($0) } ?? "–")
            .font(.system(size: 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
            .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let edge else { return "Nincs piaci összevetés" }
        var text = "Modell-előny \(AnalysisDisplay.signedPercent(edge))"
        if let expectedValue {
            text += ", várható érték \(AnalysisDisplay.signedPercent(expectedValue))"
        }
        return text
    }
}

struct ReformFormDots: View {
    let outcomes: [String]
    var size: CGFloat = 18

    var body: some View {
        HStack(spacing: 4) {
            if outcomes.isEmpty {
                Text("nincs forma")
                    .font(.appLabel(8))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(Array(outcomes.prefix(5).enumerated()), id: \.offset) { _, outcome in
                    Text(outcome.uppercased())
                        .font(.system(size: max(7, size * 0.45), weight: .bold))
                        .foregroundStyle(color(for: outcome))
                        .frame(width: size, height: size)
                        .background(color(for: outcome).opacity(0.16), in: Circle())
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(outcomes.isEmpty ? "Nincs formaadat" : "Forma: \(outcomes.joined(separator: ", "))")
    }

    private func color(for outcome: String) -> Color {
        switch outcome.uppercased() {
        case "W": return AppTheme.liveGreen
        case "L": return AppTheme.warning
        default: return AppTheme.secondaryText
        }
    }
}

struct ReformMarketOutcomeRow: View {
    let outcome: MatchAnalysisMarketOutcomeDTO

    private func valueColumn(_ label: String, _ value: String, emphasized: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 11, weight: emphasized ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(emphasized ? AppTheme.primaryText : AppTheme.secondaryText)
                .lineLimit(1)
            Text(label)
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .frame(width: 44, alignment: .leading)
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(AnalysisDisplay.outcomeTitle(outcome.outcome, market: outcome.market))
                .font(.appText(11, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .frame(minWidth: 40, maxWidth: .infinity, alignment: .leading)
            valueColumn("modell", AnalysisDisplay.optionalPercent(outcome.modelProbability),
                        emphasized: outcome.modelProbability != nil)
            valueColumn("piac", AnalysisDisplay.optionalPercent(outcome.marketProbability),
                        emphasized: false)
            Text(AnalysisDisplay.odds(outcome.bestPrice))
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.accent)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 42, alignment: .trailing)
            ReformEdgeChip(edge: outcome.edge, expectedValue: outcome.expectedValue)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(AnalysisDisplay.outcomeTitle(outcome.outcome, market: outcome.market)): " +
            "modell \(AnalysisDisplay.optionalPercent(outcome.modelProbability)), " +
            "piac \(AnalysisDisplay.optionalPercent(outcome.marketProbability)), " +
            "odds \(AnalysisDisplay.odds(outcome.bestPrice)), " +
            "\(AnalysisDisplay.edgeText(outcome.edge))"
        )
    }
}

struct ReformMarketGroupCard: View {
    let group: AnalysisMarketGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.title)
                    .font(.appText(12, weight: .semibold))
                Spacer()
                if let overround = group.overround {
                    Text("overround \(AnalysisDisplay.percent(overround, fractionDigits: 1))")
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
            ForEach(group.outcomes) { outcome in
                ReformMarketOutcomeRow(outcome: outcome)
                if outcome.id != group.outcomes.last?.id {
                    Rectangle().fill(AppTheme.hairline).frame(height: 1)
                }
            }
        }
        .padding(12)
        .appCard()
    }
}

/// A teljes elemzés-panel: 1X2 sáv, modell-ajánlott értékek, piac-csoportok,
/// hiánylista. A `MatchAnalysisResponseDTO`-t közvetlenül fogyasztja.
struct ReformAnalysisPanel: View {
    let analysis: MatchAnalysisResponseDTO

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Modell és piacok")
                    .font(.appText(13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                if let model = analysis.model {
                    Text("\(model.modelVersion) · \(model.quality)")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            if let p = analysis.model1x2 {
                VStack(alignment: .leading, spacing: 6) {
                    ReformProbabilityBar(home: p.home, draw: p.draw, away: p.away)
                    HStack {
                        Text("1 \(AnalysisDisplay.percent(p.home))")
                            .foregroundStyle(AppTheme.predictionHome)
                        Spacer()
                        Text("X \(AnalysisDisplay.percent(p.draw))")
                            .foregroundStyle(AppTheme.predictionDraw)
                        Spacer()
                        Text("2 \(AnalysisDisplay.percent(p.away))")
                            .foregroundStyle(AppTheme.predictionAway)
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
                .padding(12)
                .appCard(elevated: false)
            }
            let values = analysis.valueOutcomes()
            if !values.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Modell-eltérés (min. 3%)")
                        .sectionLabel()
                    ForEach(values.prefix(4)) { outcome in
                        HStack {
                            Text("\(AnalysisDisplay.marketTitle(outcome.market, line: outcome.line)) · \(AnalysisDisplay.outcomeTitle(outcome.outcome, market: outcome.market))")
                                .font(.appText(11, weight: .medium))
                            Spacer()
                            ReformEdgeChip(edge: outcome.edge, expectedValue: outcome.expectedValue)
                        }
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 10)],
                      alignment: .leading, spacing: 10) {
                ForEach(analysis.marketGroups) { group in
                    ReformMarketGroupCard(group: group)
                }
            }
            if !analysis.missingLabels.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hiányzó részek")
                        .sectionLabel()
                    Text(analysis.missingLabels.joined(separator: " · "))
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
    }
}

/// Napi KPI-sáv + determinisztikus érdekességek (3a szelet). A HomeView
/// fejléce alatt jelenik meg, a napi feed meglévő adataiból számolva.
struct ReformDayOverviewStrip: View {
    let overview: DayOverview
    let onSelectMatch: (UUID) -> Void
    var valueOnly: Binding<Bool>? = nil
    var compactMode: Binding<Bool>? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                kpi("Összes", value: overview.total, tint: AppTheme.primaryText, id: "total")
                kpi("Élő", value: overview.live, tint: AppTheme.liveGreen, id: "live")
                kpi("Következik", value: overview.upcoming, tint: AppTheme.accent, id: "upcoming")
                kpi("Lezárt", value: overview.finished, tint: AppTheme.secondaryText, id: "finished")
                kpi("Oddsos", value: overview.withOdds, tint: AppTheme.info, id: "odds")
                kpi("Modell", value: overview.withModel, tint: AppTheme.accent, id: "model")
                kpi("Érték", value: overview.valueCandidates, tint: AppTheme.valueGold, id: "value")
                if let valueOnly {
                    Button {
                        valueOnly.wrappedValue.toggle()
                    } label: {
                        Text("Értékjelölt")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(valueOnly.wrappedValue ? AppTheme.valueGold : AppTheme.secondaryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(valueOnly.wrappedValue ? AppTheme.valueGold.opacity(0.14) : AppTheme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(valueOnly.wrappedValue ? AppTheme.valueGold.opacity(0.5) : AppTheme.hairline))
                    }
                    .buttonStyle(.plain)
                    .help("Csak a legalább 3%-os modell-eltéréssel rendelkező meccsek")
                    .accessibilityIdentifier("day.valueOnly")
                    .accessibilityLabel("Értékjelölt szűrő")
                }
                if let compactMode {
                    HStack(spacing: 0) {
                        densityButton("Kártyás", active: !compactMode.wrappedValue, id: "cards") {
                            compactMode.wrappedValue = false
                        }
                        densityButton("Kompakt", active: compactMode.wrappedValue, id: "compact") {
                            compactMode.wrappedValue = true
                        }
                    }
                    .background(AppTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(AppTheme.hairline))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Nézet sűrűsége")
                }
                Spacer(minLength: 0)
            }
            if !overview.insights.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(overview.insights) { insight in
                            Button {
                                onSelectMatch(insight.matchId)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: insight.kind.symbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(AppTheme.accent)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(insight.title)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(AppTheme.primaryText)
                                        Text(insight.detail)
                                            .font(.appText(10))
                                            .foregroundStyle(AppTheme.secondaryText)
                                            .lineLimit(1)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(AppTheme.hairline))
                            }
                            .buttonStyle(.plain)
                            .help(insight.detail)
                            .accessibilityLabel("\(insight.title): \(insight.detail)")
                            .accessibilityIdentifier("day.insight.\(insight.kind.rawValue)")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }


    private func densityButton(_ title: String, active: Bool, id: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(active ? AppTheme.primaryText : AppTheme.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? AppTheme.surfaceElevated : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? [.isSelected] : [])
        .accessibilityIdentifier("day.view.\(id)")
    }

    private func kpi(_ label: String, value: Int, tint: Color, id: String) -> some View {
        HStack(spacing: 5) {
            Text("\(value)")
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
            Text(label)
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.secondaryText)
                .textCase(.uppercase)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(AppTheme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(AppTheme.hairline))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier("day.overview.kpi.\(id)")
    }
}

/// Összefüggések-kártya: Elo, tabellahely, forma-pontok, gól/xG-átlag és H2H
/// összesítő a meccs-elemzés adataiból (4/2 szelet).
struct ReformContextFactsCard: View {
    let analysis: MatchAnalysisResponseDTO

    var body: some View {
        let facts = AnalysisContextBuilder.facts(from: analysis)
        if !facts.isEmpty {
            DetailSectionCard(title: "Összefüggések", symbol: "link",
                              accessibilityID: "match.detail.block.context") {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(facts) { fact in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: fact.kind.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(fact.title)
                                    .font(.appLabel(9))
                                    .foregroundStyle(AppTheme.secondaryText)
                                Text(fact.detail)
                                    .font(.appText(12, weight: .medium))
                                    .foregroundStyle(AppTheme.primaryText)
                            }
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(fact.title): \(fact.detail)")
                        .accessibilityIdentifier("match.context.\(fact.kind.rawValue)")
                    }
                }
            }
        }
    }
}

/// „Ezen a napon régen” sáv (7. szakasz): korábbi évek azonos naptári napjának
/// eredménnyel rendelkező meccsei; kattintásra a részletező nyílik.
struct ReformOnThisDayStrip: View {
    let matches: [OnThisDayMatchDTO]
    let onSelectMatch: (UUID) -> Void

    private static let yearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Ezen a napon régen").sectionLabel()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(matches) { match in
                        Button { onSelectMatch(match.matchId) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Self.yearFormatter.string(from: match.kickoffAt))
                                    .font(.appLabel(8))
                                    .foregroundStyle(AppTheme.accent)
                                Text("\(match.homeName) – \(match.awayName)")
                                    .font(.appText(11, weight: .medium))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                Text("\(match.homeFt.map(String.init) ?? "–") – \(match.awayFt.map(String.init) ?? "–") · \(match.competitionName)")
                                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(AppTheme.hairline))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Ezen a napon régen: \(Self.yearFormatter.string(from: match.kickoffAt)), \(match.homeName) – \(match.awayName), \(match.homeFt ?? 0)-\(match.awayFt ?? 0), \(match.competitionName)")
                        .accessibilityIdentifier("day.onThisDay.\(match.matchId.uuidString)")
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
    }
}
