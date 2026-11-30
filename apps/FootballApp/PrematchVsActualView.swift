import SwiftUI
import FootballAppCore

/// S238: lezárt meccsnél az öt mecces várakozás és a tényleges eredmény
/// egymás mellett — ez érdekesebb, mint a pre-match önmagában.
struct PrematchVsActualBlock: View {
    let home: PrematchStats?
    let away: PrematchStats?
    let detail: MatchDetail
    let accessibilityPrefix: String

    private var rows: [PrematchVsActualRow] {
        let hg = detail.homeFt.map { Int($0) }
        let ag = detail.awayFt.map { Int($0) }
        let hc = detail.homeCorners.map { Int($0) }
        let ac = detail.awayCorners.map { Int($0) }
        return PrematchComparison.rows(
            home: home, away: away,
            homeGoals: hg, awayGoals: ag,
            homeXg: detail.homeXg, awayXg: detail.awayXg,
            homeCorners: hc, awayCorners: ac
        )
    }

    var body: some View {
        DetailSectionCard(
            title: "Várakozás vs. valóság",
            symbol: "arrow.left.and.right",
            note: "5 mecces átlag · lezárt meccs adatai",
            accessibilityID: "\(accessibilityPrefix).block.comparison"
        ) {
            if rows.isEmpty {
                Text("Nincs elég rögzített adat az összehasonlításhoz.")
                    .font(.appText(11)).foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(rows, id: \.label) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.label).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            valueCell(row.homeExpected, color: AppTheme.secondaryText)
                            Text("→").font(.appLabel(10)).foregroundStyle(AppTheme.accent)
                            valueCell(row.homeActual, color: AppTheme.primaryText)
                            Spacer()
                            Text("vs").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                            Spacer()
                            valueCell(row.awayActual, color: AppTheme.primaryText)
                            Text("←").font(.appLabel(10)).foregroundStyle(AppTheme.accent)
                            valueCell(row.awayExpected, color: AppTheme.secondaryText)
                        }
                        if let coverage = row.coverage {
                            Text(coverage).font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Hazai várt \(row.homeExpected), valós \(row.homeActual); vendég várt \(row.awayExpected), valós \(row.awayActual)")
                    .accessibilityIdentifier("\(accessibilityPrefix).comparison.row")
                }
            }
        }
    }

    private func valueCell(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.appText(13, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .frame(minWidth: 34)
    }
}
