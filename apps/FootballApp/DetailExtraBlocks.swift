import SwiftUI
import FootballAppCore

/// S233: kétcsapatos szezon-összehasonlítás. Csak a forrás által tényleg
/// megadott mezőket mutatja; a hiány „–
/// A forrásnév és a pillanatkép ideje láblécben van.
struct SeasonComparisonBlock: View {
    let stats: SeasonPair?
    let homeName: String
    let awayName: String
    let generatedAt: Date?
    let accessibilityPrefix: String

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy. MM. dd. HH:mm"
        return f
    }()

    private var rows: [DetailPresentation.CompareRow] {
        DetailPresentation.seasonRows(home: stats?.home, away: stats?.away)
    }

    var body: some View {
        DetailSectionCard(
            title: "Szezon összehasonlítás",
            symbol: "chart.bar.fill",
            note: DetailPresentation.sourceLabel(stats?.home?.source ?? stats?.away?.source),
            accessibilityID: "\(accessibilityPrefix).block.season"
        ) {
            if rows.isEmpty {
                Text("A forrás nem adott összehasonlítható szezonmutatót.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                HStack {
                    Text(homeName).font(.appLabel(10)).foregroundStyle(AppTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Mutató").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                    Text(awayName).font(.appLabel(10)).foregroundStyle(AppTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                ForEach(rows, id: \.label) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.home).font(.appText(12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.label).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 170)
                        Text(row.away).font(.appText(12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .padding(.vertical, 3)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(row.label): \(homeName) \(row.home), \(awayName) \(row.away)")
                    .accessibilityIdentifier("\(accessibilityPrefix).season.row")
                }
                if let generatedAt {
                    Text("Tabella-pillanatkép: \(Self.stamp.string(from: generatedAt)) · forrás: \(DetailPresentation.sourceLabel(stats?.home?.source) ?? "nem megadott")")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
    }
}

/// S233: az S221-ben érkezett `h2h_summary` rajzolása, minden szám mellett
/// a coverage-számlálóval — nem találunk ki statisztikát ott, ahol nincs.
struct HeadToHeadSummaryBlock: View {
    let summary: H2HSummary?
    let accessibilityPrefix: String

    private var metrics: [DetailPresentation.H2HMetric] {
        DetailPresentation.h2hMetrics(summary)
    }

    var body: some View {
        DetailSectionCard(
            title: "Egymás ellen — összesítő",
            symbol: "arrow.left.arrow.right",
            note: "Számított — csak rögzített meccsekből",
            accessibilityID: "\(accessibilityPrefix).block.h2h.summary"
        ) {
            if metrics.isEmpty {
                Text("Nincs elég rögzített adat az összesítéshez.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: AppTheme.Spacing.s) {
                    ForEach(metrics, id: \.label) { metric in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(metric.label).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                            Text(metric.value).font(.scoreboard(18)).foregroundStyle(AppTheme.primaryText)
                            Text(metric.coverage).font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        }
                        .padding(10)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(metric.label): \(metric.value), \(metric.coverage)")
                        .accessibilityIdentifier("\(accessibilityPrefix).h2h.metric")
                    }
                }
                Text("A szöglet- és lapmutatók csak azokból az egymás elleni meccsekből számolnak, amelyekhez van rögzített meccsstatisztika.")
                    .font(.appText(10))
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
    }
}
