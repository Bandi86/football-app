import SwiftUI
import FootballAppCore

// MARK: - Megosztott avanzsált-metrika építőelemek

/// Magas / alacsony / átlagos címke a ligaátlaghoz képest, jó-rossz színnel.
struct MetricDirectionBadge: View {
    let diffPct: Double
    let higherIsBetter: Bool
    let direction: String

    private var good: Bool? {
        guard direction != "near" else { return nil }
        return higherIsBetter ? diffPct > 0 : diffPct < 0
    }

    private var tint: Color {
        guard let good else { return AppTheme.secondaryText }
        return good ? AppTheme.liveGreen : AppTheme.warning
    }

    private var text: String {
        switch direction {
        case "above": return "magas"
        case "below": return "alacsony"
        default: return "átlagos"
        }
    }

    var body: some View {
        HStack(spacing: 2) {
            if let good {
                Image(systemName: good ? "arrow.up.right" : "arrow.down.right")
                    .font(.system(size: 8, weight: .bold))
            }
            Text(text)
                .font(.system(size: 8, weight: .bold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

/// Csapatérték a ligaátlaghoz viszonyítva: a sáv a csapatértéket mutatja,
/// a függőleges jelölő a ligaátlagot.
struct MetricComparisonBar: View {
    let teamAvg: Double
    let leagueAvg: Double
    let diffPct: Double
    let higherIsBetter: Bool
    let reveal: CGFloat

    private var tint: Color {
        if abs(diffPct) < 8 { return AppTheme.secondaryText }
        let good = higherIsBetter ? diffPct > 0 : diffPct < 0
        return good ? AppTheme.liveGreen : AppTheme.warning
    }

    var body: some View {
        GeometryReader { geo in
            let maxValue = max(teamAvg, leagueAvg, 0.0001) * 1.2
            let teamWidth = geo.size.width * CGFloat(min(teamAvg / maxValue, 1.0)) * reveal
            let leagueX = geo.size.width * CGFloat(min(leagueAvg / maxValue, 1.0))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(tint.opacity(0.85)).frame(width: max(teamWidth, 2))
                Rectangle().fill(Color.white.opacity(0.55))
                    .frame(width: 1.5, height: geo.size.height + 2)
                    .offset(x: min(max(leagueX, 0), geo.size.width - 1.5))
            }
        }
        .frame(height: 5)
    }
}

private func metricFormat(_ value: Double, _ unit: String) -> String {
    if unit == "percent" { return String(format: "%.0f%%", value * 100) }
    return String(format: "%.2f", value)
}

private func metricTotalFormat(_ value: Double) -> String {
    value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
}

private let metricCategoryOrder = [
    "Támadás", "Védelem", "Kapus", "Birtoklás / középpálya", "Fegyelem", "Eredmény",
]

/// Egy metrika sor egy csapat ligaátlag-összehasonlításával.
struct TeamMetricDisplayRow: View {
    let row: TeamMetricRowDTO
    let reveal: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(row.label)
                    .font(.appText(10, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(metricFormat(row.teamAvg, row.unit))
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                MetricDirectionBadge(diffPct: row.diffPct, higherIsBetter: row.higherIsBetter, direction: row.direction)
            }
            HStack(spacing: 6) {
                MetricComparisonBar(
                    teamAvg: row.teamAvg, leagueAvg: row.leagueAvg,
                    diffPct: row.diffPct, higherIsBetter: row.higherIsBetter, reveal: reveal
                )
                Text("liga \(metricFormat(row.leagueAvg, row.unit))")
                    .font(.system(size: 8).monospacedDigit())
                    .foregroundStyle(AppTheme.tertiaryText)
                    .frame(width: 76, alignment: .trailing)
                if let total = row.teamTotal, row.unit == "number" {
                    Text("Σ \(metricTotalFormat(total))")
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 54, alignment: .trailing)
                } else {
                    Text("\(row.sample) meccs")
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 54, alignment: .trailing)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label): csapat \(metricFormat(row.teamAvg, row.unit)), ligaátlag \(metricFormat(row.leagueAvg, row.unit)), eltérés \(String(format: "%+.0f%%", row.diffPct)), \(row.direction == "above" ? "magas" : row.direction == "below" ? "alacsony" : "átlagos")")
        .accessibilityIdentifier("team.metrics.row.\(row.key)")
    }
}

/// Erősség / gyengeség chip-sor.
struct MetricHighlightChips: View {
    let strengths: [MetricHighlightDTO]
    let weaknesses: [MetricHighlightDTO]

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if !strengths.isEmpty {
                chipRow(title: "ERŐSSÉGEK", items: strengths, tint: AppTheme.liveGreen, symbol: "arrow.up.right")
            }
            if !weaknesses.isEmpty {
                chipRow(title: "GYENGESÉGEK", items: weaknesses, tint: AppTheme.warning, symbol: "arrow.down.right")
            }
        }
    }

    private func chipRow(title: String, items: [MetricHighlightDTO], tint: Color, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.appLabel(8)).foregroundStyle(tint)
            FlowChips(items: items) { item in
                HStack(spacing: 3) {
                    Image(systemName: symbol).font(.system(size: 7, weight: .bold))
                    Text("\(item.label) \(String(format: "%+.0f%%", item.diffPct))")
                        .font(.system(size: 9, weight: .semibold))
                    Text(item.detail)
                        .font(.system(size: 8))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                }
                .foregroundStyle(tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
        }
    }
}

/// Egyszerű tördelő chip-elrendezés.
private struct FlowChips<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items) { item in
                content(item)
            }
        }
    }
}

/// Összefüggés sor: győzelem / döntetlen / vereség arányok halmozott sávja.
struct MetricCorrelationDisplayRow: View {
    let item: MetricCorrelationDTO
    let reveal: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Text(item.label)
                    .font(.appText(10.5, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer(minLength: 4)
                if let win = item.winPct {
                    Text("győzelem \(String(format: "%.0f%%", win * 100))")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle((win) >= (item.overallWinPct ?? 0) ? AppTheme.liveGreen : AppTheme.warning)
                }
            }
            if item.winPct != nil || item.drawPct != nil || item.lossPct != nil {
                GeometryReader { geo in
                    let win = CGFloat(item.winPct ?? 0)
                    let draw = CGFloat(item.drawPct ?? 0)
                    let loss = CGFloat(item.lossPct ?? 0)
                    HStack(spacing: 1.5) {
                        Capsule().fill(AppTheme.liveGreen.opacity(0.9))
                            .frame(width: max(geo.size.width * win * reveal, win > 0 ? 3 : 0))
                        Capsule().fill(AppTheme.secondaryText.opacity(0.65))
                            .frame(width: max(geo.size.width * draw * reveal, draw > 0 ? 3 : 0))
                        Capsule().fill(AppTheme.warning.opacity(0.85))
                            .frame(width: max(geo.size.width * loss * reveal, loss > 0 ? 3 : 0))
                        Spacer(minLength: 0)
                    }
                }
                .frame(height: 6)
                HStack(spacing: 8) {
                    legend("Győzelem", color: AppTheme.liveGreen)
                    legend("Döntetlen", color: AppTheme.secondaryText)
                    legend("Vereség", color: AppTheme.warning)
                    Spacer(minLength: 0)
                    Text("\(item.sample) meccs")
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
            Text(item.detail)
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.secondaryText)
            if !item.note.isEmpty {
                Label(item.note, systemImage: "exclamationmark.triangle.fill")
                    .font(.appLabel(8))
                    .foregroundStyle(AppTheme.warning)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("team.metrics.correlation.\(item.key)")
    }

    private func legend(_ text: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(text).font(.system(size: 8)).foregroundStyle(AppTheme.secondaryText)
        }
    }
}

// MARK: - Csapat oldal: advanced metrikák

/// Csapat advanced metrikák kártya: kategóriák (támadás, védelem, kapus,
/// birtoklás, fegyelem, eredmény), ligaátlag-összehasonlítás, erősségek és
/// gyengeségek, valamint összefüggés-mutatók.
struct TeamMetricsCard: View {
    let data: TeamMetricsResponseDTO
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal: CGFloat = 0

    private var note: String {
        var parts = [data.competitionName, data.seasonLabel, "\(data.matchesPlayed) meccs"]
        if let withTeamStats = data.teamStatsMatches, withTeamStats > 0 {
            parts.append("\(withTeamStats) részletes stat")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        DetailSectionCard(
            title: "Advanced metrikák",
            symbol: "chart.bar.xaxis",
            note: note,
            accessibilityID: "team.metrics.card"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if !data.strengths.isEmpty || !data.weaknesses.isEmpty {
                    MetricHighlightChips(strengths: data.strengths, weaknesses: data.weaknesses)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(metricCategoryOrder, id: \.self) { category in
                        let rows = data.metrics.filter { $0.category == category }
                        if !rows.isEmpty {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(category.uppercased()).sectionLabel()
                                ForEach(rows) { row in
                                    TeamMetricDisplayRow(row: row, reveal: reveal)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                if !data.correlations.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ÖSSZEFÜGGÉSEK · mi történik, ha egy mutatóban jobb az ellenfélnél").sectionLabel()
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], alignment: .leading, spacing: 10) {
                            ForEach(data.correlations) { item in
                                MetricCorrelationDisplayRow(item: item, reveal: reveal)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                Text(data.note).font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .onAppear { animateIn() }
        .onChange(of: data.teamId) { _, _ in animateIn() }
    }

    private func animateIn() {
        if reduceMotion { reveal = 1; return }
        reveal = 0
        withAnimation(.easeOut(duration: 0.6)) { reveal = 1 }
    }
}

// MARK: - Meccs részletező: két csapat advanced metrikáinak összevetése

struct MatchAdvancedMetricsCard: View {
    let home: TeamMetricsResponseDTO?
    let away: TeamMetricsResponseDTO?
    let homeName: String
    let awayName: String
    let accessibilityPrefix: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal: CGFloat = 0
    @State private var selectedCategory: String = metricCategoryOrder[0]

    private struct MergedMetric: Identifiable {
        let key: String
        let label: String
        let home: TeamMetricRowDTO?
        let away: TeamMetricRowDTO?
        var id: String { key }
        var leagueAvg: Double? { home?.leagueAvg ?? away?.leagueAvg }
        var unit: String { home?.unit ?? away?.unit ?? "number" }
        var higherIsBetter: Bool { home?.higherIsBetter ?? away?.higherIsBetter ?? true }
    }

    private var reference: TeamMetricsResponseDTO? { home ?? away }

    private var availableCategories: [String] {
        metricCategoryOrder.filter { category in
            (home?.metrics ?? []).contains { $0.category == category }
                || (away?.metrics ?? []).contains { $0.category == category }
        }
    }

    private func mergedRows(in category: String) -> [MergedMetric] {
        var order: [String] = []
        var labels: [String: String] = [:]
        var homeByKey: [String: TeamMetricRowDTO] = [:]
        var awayByKey: [String: TeamMetricRowDTO] = [:]
        for row in home?.metrics ?? [] where row.category == category {
            if labels[row.key] == nil { order.append(row.key) }
            labels[row.key] = row.label
            homeByKey[row.key] = row
        }
        for row in away?.metrics ?? [] where row.category == category {
            if labels[row.key] == nil { order.append(row.key) }
            labels[row.key] = row.label
            awayByKey[row.key] = row
        }
        return order.map { key in
            MergedMetric(key: key, label: labels[key] ?? key, home: homeByKey[key], away: awayByKey[key])
        }
    }

    private var note: String {
        guard let reference else { return "" }
        var parts = [reference.competitionName, reference.seasonLabel]
        parts.append("hazai \(reference.teamName): \(reference.matchesPlayed) meccs")
        if let other = away { parts.append("vendég \(other.teamName): \(other.matchesPlayed) meccs") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        DetailSectionCard(
            title: "Advanced csapatmetrikák · ligaátlaghoz képest",
            symbol: "chart.bar.doc.horizontal",
            note: note,
            accessibilityID: "\(accessibilityPrefix).advanced.card"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let home, let away {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], alignment: .leading, spacing: 12) {
                        highlightColumn(name: homeName, tint: AppTheme.accent, data: home)
                        highlightColumn(name: awayName, tint: AppTheme.liveGreen, data: away)
                    }
                } else if let single = home ?? away {
                    highlightColumn(name: single.teamName, tint: AppTheme.accent, data: single)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(availableCategories, id: \.self) { category in
                            Button {
                                selectedCategory = category
                            } label: {
                                Text(category)
                                    .font(.appLabel(9))
                                    .foregroundStyle(selectedCategory == category ? AppTheme.primaryText : AppTheme.secondaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        selectedCategory == category ? AppTheme.accent.opacity(0.20) : Color.white.opacity(0.05),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("\(accessibilityPrefix).advanced.category.\(category)")
                        }
                    }
                }

                let rows = mergedRows(in: selectedCategory)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(homeName.uppercased()).font(.appLabel(8)).foregroundStyle(AppTheme.accent).frame(maxWidth: .infinity, alignment: .leading)
                        Spacer(minLength: 30)
                        Text(awayName.uppercased()).font(.appLabel(8)).foregroundStyle(AppTheme.liveGreen).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.bottom, 6)
                    ForEach(rows) { row in
                        matchMetricRow(row)
                        Rectangle().fill(AppTheme.hairline).frame(height: 1)
                    }
                }
                .padding(10)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                if !(home?.correlations.isEmpty ?? true) || !(away?.correlations.isEmpty ?? true) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ÖSSZEFÜGGÉSEK · győzelem / döntetlen / vereség, ha a feltétel teljesül").sectionLabel()
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], alignment: .leading, spacing: 10) {
                            if let home, !home.correlations.isEmpty {
                                correlationColumn(teamName: homeName, tint: AppTheme.accent, correlations: home.correlations)
                            }
                            if let away, !away.correlations.isEmpty {
                                correlationColumn(teamName: awayName, tint: AppTheme.liveGreen, correlations: away.correlations)
                            }
                        }
                    }
                }
                if let reference, !reference.note.isEmpty {
                    Text(reference.note).font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
        .onAppear { animateIn() }
        .onChange(of: home?.teamId) { _, _ in
            if !availableCategories.contains(selectedCategory), let first = availableCategories.first {
                selectedCategory = first
            }
            animateIn()
        }
    }

    private func animateIn() {
        if reduceMotion { reveal = 1; return }
        reveal = 0
        withAnimation(.easeOut(duration: 0.6)) { reveal = 1 }
    }

    @ViewBuilder
    private func highlightColumn(name: String, tint: Color, data: TeamMetricsResponseDTO) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(name).font(.appLabel(10)).foregroundStyle(tint).lineLimit(1)
                Spacer(minLength: 0)
                if let withStats = data.teamStatsMatches {
                    Text("\(withStats)/\(data.matchesPlayed) részletes").font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
                }
            }
            if data.strengths.isEmpty && data.weaknesses.isEmpty {
                Text("Nincs elég minta az erősség/gyengeség kiemeléshez.")
                    .font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
            } else {
                MetricHighlightChips(strengths: data.strengths, weaknesses: data.weaknesses)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func matchMetricRow(_ row: MergedMetric) -> some View {
        HStack(spacing: 6) {
            metricCell(row.home, tint: AppTheme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 1) {
                Text(row.label)
                    .font(.appText(9.5, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                if let league = row.leagueAvg {
                    Text("liga \(metricFormat(league, row.unit))")
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
            .frame(width: 156)
            metricCell(row.away, tint: AppTheme.liveGreen, alignment: .trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(row))
        .accessibilityIdentifier("\(accessibilityPrefix).advanced.row.\(row.key)")
    }

    @ViewBuilder
    private func metricCell(_ row: TeamMetricRowDTO?, tint: Color, alignment: Alignment = .leading) -> some View {
        if let row {
            VStack(alignment: alignment == .trailing ? .trailing : .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if alignment == .trailing {
                        MetricDirectionBadge(diffPct: row.diffPct, higherIsBetter: row.higherIsBetter, direction: row.direction)
                        valueText(row, tint: tint)
                    } else {
                        valueText(row, tint: tint)
                        MetricDirectionBadge(diffPct: row.diffPct, higherIsBetter: row.higherIsBetter, direction: row.direction)
                    }
                }
                MetricComparisonBar(
                    teamAvg: row.teamAvg, leagueAvg: row.leagueAvg,
                    diffPct: row.diffPct, higherIsBetter: row.higherIsBetter, reveal: reveal
                )
                if let total = row.teamTotal, row.unit == "number" {
                    Text("Σ \(metricTotalFormat(total))")
                        .font(.system(size: 8).monospacedDigit())
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        } else {
            Text("–").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
        }
    }

    private func valueText(_ row: TeamMetricRowDTO, tint: Color) -> some View {
        Text(metricFormat(row.teamAvg, row.unit))
            .font(.system(size: 11, weight: .bold).monospacedDigit())
            .foregroundStyle(tint)
    }

    private func accessibilityLabel(_ row: MergedMetric) -> String {
        let homeText: String
        if let h = row.home {
            homeText = "\(homeName) \(metricFormat(h.teamAvg, h.unit)) (\(h.direction == "above" ? "magas" : h.direction == "below" ? "alacsony" : "átlagos"), \(String(format: "%+.0f%%", h.diffPct)))"
        } else {
            homeText = "\(homeName): nincs adat"
        }
        let awayText: String
        if let a = row.away {
            awayText = "\(awayName) \(metricFormat(a.teamAvg, a.unit)) (\(a.direction == "above" ? "magas" : a.direction == "below" ? "alacsony" : "átlagos"), \(String(format: "%+.0f%%", a.diffPct)))"
        } else {
            awayText = "\(awayName): nincs adat"
        }
        let league = row.leagueAvg.map { "ligaátlag \(metricFormat($0, row.unit))" } ?? ""
        return "\(row.label): \(homeText); \(awayText); \(league)"
    }

    private func correlationColumn(teamName: String, tint: Color, correlations: [MetricCorrelationDTO]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text("\(teamName) · összefüggések").font(.appLabel(9)).foregroundStyle(tint).lineLimit(1)
            }
            ForEach(correlations) { item in
                MetricCorrelationDisplayRow(item: item, reveal: reveal)
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
