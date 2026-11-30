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

