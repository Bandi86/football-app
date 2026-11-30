import SwiftUI
import FootballAppCore

/// S242: a játékosstatisztika három nézete egy kártyában, váltóval.
/// Korábban három külön blokk volt egymás alatt, részben átfedő adatokkal —
/// most egyszerre csak egy látszik, de mindhárom elérhető marad.
struct PlayerStatsPanel: View {
    let stats: [PlayerStatEntry]
    @State private var mode = 0
    private let modes = ["Tábla", "Scorecard", "Skála"]

    var body: some View {
        DetailSectionCard(
            title: "Játékos statisztika",
            symbol: "chart.bar.doc.horizontal",
            note: "forrás szerint · hiány „–",
            accessibilityID: "match.detail.block.playerstats"
        ) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
                Picker("Nézet", selection: $mode) {
                    ForEach(Array(modes.enumerated()), id: \.offset) { index, name in
                        Text(name).tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("match.playerstats.mode")

                switch mode {
                case 1:
                    PlayerScorecardView(stats: stats)
                case 2:
                    HeadToHeadScalesView(stats: stats)
                default:
                    PlayerStatTable(stats: stats)
                }
            }
        }
    }
}
