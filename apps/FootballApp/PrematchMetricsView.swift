import SwiftUI
import FootballAppCore

/// S234: az utolsó öt meccs formája és az 1X2 odds a hero alján —
/// a két leggyorsabban olvasható pre-match információ egy sorban.
struct HeroFormOddsStrip: View {
    let homeForm: [FormEntry]
    let awayForm: [FormEntry]
    let odds: OddsSnapshot?
    let homeName: String
    let awayName: String
    let accessibilityPrefix: String

    private static let price: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()

    private func priceText(_ value: Double?) -> String {
        guard let value else { return "–" }
        return Self.price.string(from: NSNumber(value: value)) ?? "–"
    }

    @ViewBuilder
    private func formColumn(_ entries: [FormEntry], name: String, side: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // S265: a beágyazott panel a legszűkebb (514 pt) esetben a
            // vendégcsapat nevét „Tene…”-ra vágta. A név zsugorodhat, és a
            // teljes név tooltipben is elérhető marad.
            Text(name)
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .help(name)
            if entries.isEmpty {
                Text("nincs forma").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
            } else {
                HStack(spacing: 3) {
                    ForEach(entries.prefix(5)) { entry in
                        let color: Color = entry.outcome == "W" ? AppTheme.liveGreen
                            : entry.outcome == "D" ? AppTheme.secondaryText : AppTheme.warning
                        VStack(spacing: 0) {
                            Text(entry.outcome)
                                .font(.appLabel(9))
                                .foregroundStyle(color)
                            Text("\(entry.teamGoals):\(entry.opponentGoals)")
                                .font(.appLabel(8))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                        .frame(width: 32)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(side) \(entry.outcome), \(entry.teamGoals):\(entry.opponentGoals) ellenfél \(entry.opponentName)")
                        .accessibilityIdentifier("\(accessibilityPrefix).form.\(side)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        HStack(alignment: .top, spacing: AppTheme.Spacing.m) {
            formColumn(homeForm, name: homeName, side: "hazai")
            VStack(spacing: 2) {
                Text("1X2").font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                HStack(spacing: 8) {
                    oddCell("1", priceText(odds?.home), AppTheme.predictionHome)
                    oddCell("X", priceText(odds?.draw), AppTheme.predictionDraw)
                    oddCell("2", priceText(odds?.away), AppTheme.predictionAway)
                }
                if odds == nil {
                    Text("nincs odds").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                }
            }
            .accessibilityIdentifier("\(accessibilityPrefix).hero.odds")
            formColumn(awayForm, name: awayName, side: "vendég")
        }
        .padding(.horizontal, AppTheme.Spacing.l)
        .padding(.bottom, AppTheme.Spacing.m)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(accessibilityPrefix).hero.formOdds")
    }

    private func oddCell(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 0) {
            Text(label).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
            Text(value).font(.appText(13, weight: .bold).monospacedDigit()).foregroundStyle(color)
        }
        .frame(minWidth: 44)
        .accessibilityLabel("\(label): \(value)")
    }
}

/// S234: csapatonkénti, csoportosított pre-match metrikák. A passzadat
/// a forrásban nem áll rendelkezésre — ezt nem becsüljük meg, hanem
/// egyértelműen jelezzük.
struct PrematchMetricsBlock: View {
    let home: PrematchStats?
    let away: PrematchStats?
    let homeName: String
    let awayName: String
    let accessibilityPrefix: String

    private var rows: [DetailPresentation.PrematchRow] {
        DetailPresentation.prematchRows(home: home, away: away)
    }

    private var groups: [String] {
        var seen: [String] = []
        for row in rows where !seen.contains(row.group) { seen.append(row.group) }
        return seen
    }

    var body: some View {
        DetailSectionCard(
            title: "Pre-match metrikák",
            symbol: "chart.bar.xaxis",
            note: rows.first?.coverage,
            accessibilityID: "\(accessibilityPrefix).block.prematch"
        ) {
            if rows.isEmpty {
                Text("A forrás nem adott összehasonlítható mutatót a közelmúlt meccseihez.")
                    .font(.appText(11)).foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(groups, id: \.self) { group in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.uppercased())
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.accent)
                        ForEach(rows.filter { $0.group == group }, id: \.label) { row in
                            HStack(alignment: .firstTextBaseline) {
                                Text(row.home).font(.appText(12, weight: .semibold).monospacedDigit())
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(row.label).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                                    .frame(width: 190)
                                Text(row.away).font(.appText(12, weight: .semibold).monospacedDigit())
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .padding(.vertical, 2)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(row.label): \(homeName) \(row.home), \(awayName) \(row.away), \(row.coverage)")
                            .accessibilityIdentifier("\(accessibilityPrefix).prematch.row")
                        }
                    }
                }
                Divider().overlay(AppTheme.hairline)
                VStack(alignment: .leading, spacing: 3) {
                    Text("PASSZOK • NINCS ADAT")
                        .font(.appLabel(9)).foregroundStyle(AppTheme.warning)
                    Text("A rögzített forrás nem tartalmaz csapat-szintű passz-/támadásszámokat ezekhez a meccsekhez. A lapot nem töltjük ki becsléssel.")
                        .font(.appText(10)).foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
    }
}
