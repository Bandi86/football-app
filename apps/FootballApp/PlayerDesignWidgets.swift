import SwiftUI
import FootballAppCore

/// ScoutingStats-scorecard mintája: játékos × metrika négyzetrács, ahol a
/// színárnyalat az adott mezőben elfoglalt helyet mutatja. Csak a research
/// által ténylegesen adott statokból dolgozik; a hiány „–", nem kitalált 0.
struct PlayerScorecardView: View {
    let stats: [PlayerStatEntry]
    private let metrics = [
        "Goals", "Assists", "Shots", "Chances created",
        "Accurate passes", "Aerial duels won", "Recoveries", "Tackles",
    ]

    private struct Cell {
        let player: String
        let value: Double
    }

    private var players: [String] {
        let counts = Dictionary(grouping: stats, by: { $0.playerName ?? $0.sourcePlayerId })
            .mapValues { Set($0.map(\.statKey)).count }
        return counts
            .sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .prefix(8)
            .map(\.key)
    }

    private var columns: [String] {
        let present = Set(stats.map(\.statKey))
        return metrics.filter { present.contains($0) }
    }

    private func cells(for player: String, metric: String) -> Cell? {
        guard let stat = stats.first(where: {
            ($0.playerName ?? $0.sourcePlayerId) == player && $0.statKey == metric
        }), let value = stat.value else { return nil }
        return Cell(player: player, value: value)
    }

    private func shade(_ value: Double, metric: String) -> Double {
        let all = stats.filter { $0.statKey == metric }.compactMap(\.value).sorted()
        guard let first = all.first, let last = all.last, last > first else { return 0.12 }
        return 0.15 + 0.65 * ((value - first) / (last - first))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("JÁTÉKOS SCORECARD")
                .sectionLabel()
            if columns.isEmpty || players.isEmpty {
                Text("Nincs scorecard-adat").font(.appText(11)).foregroundStyle(AppTheme.secondaryText)
            } else {
                ScrollView(.horizontal) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text("Játékos").font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                                .frame(width: 130, alignment: .leading)
                            ForEach(columns, id: \.self) { metric in
                                Text(metric).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                                    .frame(width: 74)
                            }
                        }
                        ForEach(Array(players.enumerated()), id: \.offset) { row, player in
                            HStack(spacing: 4) {
                                Text(player).font(.appText(10)).foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1).frame(width: 130, alignment: .leading)
                                ForEach(Array(columns.enumerated()), id: \.offset) { col, metric in
                                    let cell = cells(for: player, metric: metric)
                                    Text(cell.map { String(format: "%.1f", $0.value) } ?? "–")
                                        .font(.scoreboard(11))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .frame(width: 74, height: 30)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5)
                                                .fill(AppTheme.accent.opacity(cell.map { shade($0.value, metric: metric) } ?? 0.08))
                                        )
                                        .accessibilityIdentifier("scorecard.cell.\(row).\(col)")
                                }
                            }
                        }
                    }
                }
                Text("Sötétebb négyzet = jobb érték a meccs játékosai között.")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .accessibilityIdentifier("scorecard.view")
    }
}

/// Head-to-head skálák: egy kiválasztott metrika hazai/vendég játékosai,
/// közös skálán, csapatoldal szerinti színnel.
struct HeadToHeadScalesView: View {
    let stats: [PlayerStatEntry]
    @State private var metric: String = ""

    private var metrics: [String] {
        Array(Set(stats.map(\.statKey))).sorted()
    }

    private var selected: String {
        metrics.contains(metric) ? metric : (metrics.first ?? "")
    }

    private func rows(for side: String) -> [(name: String, value: Double)] {
        stats
            .filter { $0.side == side && $0.statKey == selected }
            .compactMap { stat -> (name: String, value: Double)? in
                guard let value = stat.value else { return nil }
                return (stat.playerName ?? stat.sourcePlayerId, value)
            }
            .sorted { $0.1 > $1.1 }
    }

    private var scale: Double {
        max(1, (rows(for: "home") + rows(for: "away")).map(\.1).max() ?? 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Text("HEAD TO HEAD · SKÁLA").sectionLabel()
                Spacer()
                if !metrics.isEmpty {
                    Picker("Metrika", selection: $metric) {
                        ForEach(metrics, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 190)
                }
            }
            if metrics.isEmpty {
                Text("Nincs összehasonlítható statisztika")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.secondaryText)
            } else {
                scaleRow("Hazai", side: "home", color: AppTheme.accent)
                scaleRow("Vendég", side: "away", color: AppTheme.secondaryText)
            }
        }
        .accessibilityIdentifier("h2h.scales")
        .task {
            if metric.isEmpty { metric = metrics.first ?? "" }
        }
    }

    @ViewBuilder
    private func scaleRow(_ title: String, side: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
            ForEach(Array(rows(for: side).prefix(5).enumerated()), id: \.offset) { index, row in
                HStack(spacing: 6) {
                    Text(row.name).font(.appText(10)).foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1).frame(width: 120, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(AppTheme.surface)
                            Capsule().fill(color.opacity(0.65))
                                .frame(width: max(4, geo.size.width * CGFloat(row.value / scale)))
                        }
                    }
                    .frame(height: 8)
                    Text(String(format: "%.1f", row.value))
                        .font(.scoreboard(10))
                        .foregroundStyle(AppTheme.primaryText)
                        .frame(width: 42, alignment: .trailing)
                }
                .accessibilityIdentifier("h2h.scale.\(side).\(index)")
            }
        }
    }
}
