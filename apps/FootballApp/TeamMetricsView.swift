import SwiftUI
import FootballAppCore

/// Csapat advanced metrikák kártya: kategóriák (támadás, védelem, kapus,
/// középpálya/fegyelem, eredmény), ligaátlag-összehasonlítás, erősségek és
/// gyengeségek, valamint összefüggés-mutatók.
struct TeamMetricsCard: View {
    let data: TeamMetricsResponseDTO

    private let categoryOrder = ["Támadás", "Védelem", "Kapus (becsült)", "Középpálya / fegyelem", "Eredmény"]

    var body: some View {
        DetailSectionCard(
            title: "Advanced metrikák",
            symbol: "chart.bar.xaxis",
            note: "\(data.competitionName) · \(data.seasonLabel) · \(data.matchesPlayed) meccs",
            accessibilityID: "team.metrics.card"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if !data.strengths.isEmpty || !data.weaknesses.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        if !data.strengths.isEmpty {
                            highlightRow("Erősségek", items: data.strengths, tint: AppTheme.liveGreen)
                        }
                        if !data.weaknesses.isEmpty {
                            highlightRow("Gyengeségek", items: data.weaknesses, tint: AppTheme.warning)
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(categoryOrder, id: \.self) { category in
                        let rows = data.metrics.filter { $0.category == category }
                        if !rows.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(category.uppercased()).sectionLabel()
                                ForEach(rows) { row in metricRow(row) }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                if !data.correlations.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ÖSSZEFÜGGÉSEK").sectionLabel()
                        ForEach(data.correlations) { item in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.label).font(.appText(11, weight: .medium)).foregroundStyle(AppTheme.primaryText)
                                Text(item.detail + (item.note.isEmpty ? "" : " · \(item.note)"))
                                    .font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("team.metrics.correlation.\(item.key)")
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Text(data.note).font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
            }
        }
    }

    private func highlightRow(_ title: String, items: [MetricHighlightDTO], tint: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(title.uppercased()).font(.appLabel(8)).foregroundStyle(tint).frame(width: 72, alignment: .leading)
            Text(items.map { "\($0.label): \($0.detail)" }.joined(separator: " · "))
                .font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
        }
    }

    private func metricRow(_ row: TeamMetricRowDTO) -> some View {
        let good = row.higherIsBetter ? row.diffPct > 0 : row.diffPct < 0
        let tint = row.direction == "near" ? AppTheme.secondaryText : (good ? AppTheme.liveGreen : AppTheme.warning)
        return HStack(spacing: 6) {
            Text(row.label).font(.appText(10, weight: .medium)).foregroundStyle(AppTheme.primaryText)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(format(row.teamAvg, row.unit)).font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(AppTheme.primaryText)
            Text("/ \(format(row.leagueAvg, row.unit))").font(.system(size: 9).monospacedDigit()).foregroundStyle(AppTheme.tertiaryText)
            Text(row.diffPct == 0 ? "0%" : String(format: "%+.0f%%", row.diffPct))
                .font(.system(size: 9, weight: .bold).monospacedDigit()).foregroundStyle(tint)
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label): csapat \(format(row.teamAvg, row.unit)), ligaátlag \(format(row.leagueAvg, row.unit)), eltérés \(String(format: "%+.0f%%", row.diffPct))")
        .accessibilityIdentifier("team.metrics.row.\(row.key)")
    }

    private func format(_ value: Double, _ unit: String) -> String {
        if unit == "percent" { return String(format: "%.0f%%", value * 100) }
        return String(format: "%.2f", value)
    }
}
