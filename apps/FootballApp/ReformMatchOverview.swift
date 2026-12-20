import SwiftUI
import FootballAppCore

/// Meccs-részletező KPI-sáv (teljes ablakos átalakítás): 5 egyforma magasságú
/// összefoglaló widget a hero alatt — Elo, forma, tabella, modell 1X2, H2H.
struct ReformMatchKpiStrip: View {
    let detail: MatchDetail
    let analysis: MatchAnalysisResponseDTO?
    let prediction: ShadowPrediction?

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 190), spacing: 10)]
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            eloCard
            formCard
            tableCard
            oddsCard
            modelCard
            h2hCard
        }
        .accessibilityIdentifier("match.kpi.strip")
    }

    private func card<Content: View>(_ title: String, _ symbol: String,
                                    @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 9, weight: .semibold)).foregroundStyle(AppTheme.accent)
                Text(title).sectionLabel().lineLimit(1)
                Spacer(minLength: 0)
            }
            content()
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .appCard()
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.appLabel(9))
            .foregroundStyle(AppTheme.secondaryText)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var eloCard: some View {
        card("Elo", "chart.line.uptrend.xyaxis") {
            if let h = detail.homeElo, let a = detail.awayElo {
                Text("\(Int(h.rounded())) – \(Int(a.rounded()))")
                    .font(.system(size: 15, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                caption("\(detail.homeName) vs \(detail.awayName) · Δ\(Int(abs(h - a).rounded()))")
            } else {
                caption("Nincs Elo-adat")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(eloAccessibility)
    }

    private var eloAccessibility: String {
        guard let h = detail.homeElo, let a = detail.awayElo else { return "Elo: nincs adat" }
        return "Elo: \(detail.homeName) \(Int(h.rounded())), \(detail.awayName) \(Int(a.rounded()))"
    }

    private var formCard: some View {
        let home = (detail.homeForm ?? []).map(\.outcome)
        let away = (detail.awayForm ?? []).map(\.outcome)
        return card("Forma (utolsó 5)", "circle.grid.3x3") {
            if home.isEmpty && away.isEmpty {
                caption("Nincs formaadat")
            } else {
                HStack(spacing: 6) {
                    Text(detail.homeName)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 54, alignment: .leading)
                        .help(detail.homeName)
                    ReformFormDots(outcomes: home, size: 15)
                }
                HStack(spacing: 6) {
                    Text(detail.awayName)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(width: 54, alignment: .leading)
                        .help(detail.awayName)
                    ReformFormDots(outcomes: away, size: 15)
                }
            }
        }
    }

    private var tableCard: some View {
        let isLeague = detail.showsLeagueTable
        return card(isLeague ? "Tabella" : "Sorozat", isLeague ? "tablecells" : "trophy") {
            if isLeague, let hp = detail.homePosition, let ap = detail.awayPosition {
                Text("\(hp). – \(ap).")
                    .font(.system(size: 17, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
                caption("\(detail.homeName): \(hp). hely\n\(detail.awayName): \(ap). hely")
            } else if detail.isKnockoutOrSeries {
                Text("Kupa / sorozat")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                caption(detail.roundLabel ?? detail.competitionName)
            } else {
                caption("Nincs tabella-helyezés")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(isLeague ? "Tabella" : "Kupa vagy sorozat")
    }

    private var oddsCard: some View {
        card("Piaci 1X2", "percent") {
            if let odds = detail.odds, let h = odds.home, let d = odds.draw, let a = odds.away {
                HStack(spacing: 6) {
                    odd("1", h, AppTheme.predictionHome)
                    odd("X", d, AppTheme.predictionDraw)
                    odd("2", a, AppTheme.predictionAway)
                }
                caption(detail.oddsSource ?? "forrás nélkül")
            } else {
                caption("Nincs 1X2 odds")
            }
        }
    }

    private func odd(_ label: String, _ price: Double, _ tint: Color) -> some View {
        VStack(spacing: 1) {
            Text(label).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
            Text(AnalysisDisplay.odds(price))
                .font(.system(size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var modelCard: some View {
        let model = analysis?.model1x2
        let home = model?.home ?? prediction?.home
        let draw = model?.draw ?? prediction?.draw
        let away = model?.away ?? prediction?.away
        return card("Modell 1X2", "function") {
            if let home, let draw, let away {
                ReformProbabilityBar(home: home, draw: draw, away: away, height: 6)
                HStack {
                    Text("1 \(AnalysisDisplay.percent(home))").foregroundStyle(AppTheme.predictionHome)
                    Spacer()
                    Text("X \(AnalysisDisplay.percent(draw))").foregroundStyle(AppTheme.predictionDraw)
                    Spacer()
                    Text("2 \(AnalysisDisplay.percent(away))").foregroundStyle(AppTheme.predictionAway)
                }
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
            } else {
                caption("Nincs modell-előrejelzés")
            }
        }
    }

    private var h2hCaption: String {
        guard let s = detail.h2hSummary, s.matches > 0 else { return "" }
        var parts: [String] = []
        if let goals = s.totalGoals { parts.append("\(goals) gól") }
        if let btts = s.bttsPct { parts.append("BTTS \(AnalysisDisplay.percentPoints(btts, fractionDigits: 0))") }
        return parts.joined(separator: " · ")
    }

    private var h2hCard: some View {
        card("Egymás ellen", "arrow.left.arrow.right") {
            if let s = detail.h2hSummary, s.matches > 0 {
                Text("\(s.matches) meccs").font(.system(size: 15, weight: .bold).monospacedDigit()).foregroundStyle(AppTheme.primaryText)
                caption(h2hCaption)
            } else {
                caption("Nincs H2H-összesítő")
            }
        }
        .accessibilityElement(children: .combine)
    }
}
