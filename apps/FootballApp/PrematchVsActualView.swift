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
            homeCorners: hc, awayCorners: ac,
            homeShots: detail.homeShots.map { Int($0) },
            awayShots: detail.awayShots.map { Int($0) },
            homeShotsOnTarget: detail.homeShotsOnTarget.map { Int($0) },
            awayShotsOnTarget: detail.awayShotsOnTarget.map { Int($0) },
            homeYellow: detail.homeYellow.map { Int($0) },
            awayYellow: detail.awayYellow.map { Int($0) },
            homeFouls: detail.homeFouls.map { Int($0) },
            awayFouls: detail.awayFouls.map { Int($0) }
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
                HStack(spacing: 8) {
                    Text("MUTATÓ").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 150, alignment: .leading)
                    Text(detail.homeName).font(.appLabel(10)).foregroundStyle(AppTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                    Text(detail.awayName).font(.appLabel(10)).foregroundStyle(AppTheme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1)
                }
                ForEach(rows, id: \.label) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(row.label).font(.appLabel(10)).foregroundStyle(AppTheme.primaryText)
                                .frame(width: 150, alignment: .leading)
                            sideCell(expected: row.homeExpected, actual: row.homeActual)
                            sideCell(expected: row.awayExpected, actual: row.awayActual)
                        }
                        if let coverage = row.coverage {
                            Text(coverage).font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                                .padding(.leading, 158)
                        }
                    }
                    .padding(.vertical, 3)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(row.label): hazai várt \(row.homeExpected), valós \(row.homeActual); vendég várt \(row.awayExpected), valós \(row.awayActual)")
                    .accessibilityIdentifier("\(accessibilityPrefix).comparison.row")
                }
            }
        }
    }

    private func sideCell(expected: String, actual: String) -> some View {
        HStack(spacing: 6) {
            Text(expected)
                .font(.appText(11).monospacedDigit())
                .foregroundStyle(AppTheme.secondaryText)
                .frame(minWidth: 42, alignment: .trailing)
            Text("→")
                .font(.appLabel(10))
                .foregroundStyle(AppTheme.accent)
            Text(actual)
                .font(.appText(14, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
                .frame(minWidth: 42, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func valueCell(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.appText(13, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .frame(minWidth: 34)
    }
}
