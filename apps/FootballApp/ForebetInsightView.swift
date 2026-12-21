import SwiftUI
import FootballAppCore

/// Forebet pre-match kártya: 10 piac előrejelzés + forma, H2H, tabella,
/// overall statok, trendek, sérültek, intro — forrás- és rögzítésjelöléssel.
struct ForebetInsightView: View {
    let insight: ForebetInsight
    let homeName: String
    let awayName: String
    var accessibilityPrefix: String = "match.detail"

    var sourceLine: String {
        ForebetPresentation.sourceStamp(capturedAt: insight.capturedAt)
    }

    var hasPredictionWarning: Bool {
        ForebetPresentation.captureWarning(insight) != nil
    }

    var marketLines: [(title: String, summary: String)] {
        insight.markets.map {
            (ForebetPresentation.marketTitle($0.market),
             ForebetPresentation.marketSummary($0))
        }
    }

    private static func num(_ value: Double?) -> String {
        guard let value else { return "–" }
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.2f", value)
    }

    private func bestOddsLine() -> String? {
        guard let best = insight.bestOdds else { return nil }
        let rows: [(String, Double?)] = [("1", best.one), ("X", best.x), ("2", best.two)]
        let parts: [String] = rows.compactMap { pair in
            guard let value = pair.1 else { return nil }
            return "\(pair.0) \(Self.num(value))"
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func movementLine() -> String? {
        guard let move = insight.oddsMovement else { return nil }
        let rows: [(String, String?)] = [("1", move.one), ("X", move.x), ("2", move.two)]
        let parts: [String] = rows.compactMap { pair in
            guard let value = pair.1, !value.isEmpty else { return nil }
            return "\(pair.0): \(value)"
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func isHighlightedTeam(_ team: String?) -> Bool {
        guard let team else { return false }
        let t = team.lowercased()
        for name in [homeName, awayName] where !name.isEmpty {
            let n = name.lowercased()
            if t == n || n.contains(t) || t.contains(n) { return true }
        }
        return false
    }

    var body: some View {
        DetailSectionCard(
            title: "Forebet előrejelzés",
            symbol: "chart.bar.doc.horizontal",
            warning: "Nem ellenőrzött előrejelzés",
            accessibilityID: "\(accessibilityPrefix).block.forebet"
        ) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
                HStack(spacing: 6) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text(sourceLine).font(.appLabel(9))
                    Spacer(minLength: 4)
                }
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(sourceLine)
                .accessibilityIdentifier("match.forebet.source")

                if let warning = ForebetPresentation.captureWarning(insight) {
                    Text(warning)
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityIdentifier("match.forebet.capture-warning")
                }

                if !insight.markets.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("PIACOK")
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.accent)
                        ForEach(insight.markets, id: \.market) { market in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ForebetPresentation.marketTitle(market.market))
                                    .font(.appText(12, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text(ForebetPresentation.marketSummary(market))
                                    .font(.appText(11))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 3)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(ForebetPresentation.marketTitle(market.market)): \(ForebetPresentation.marketSummary(market))")
                            .accessibilityIdentifier("match.forebet.market.\(market.market)")
                        }
                    }
                }

                if let best = bestOddsLine() {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Legjobb odds (Forebet)")
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.secondaryText)
                        Spacer()
                        Text(best)
                            .font(.appText(11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                    }
                }
                if let move = movementLine() {
                    Text("Odds-mozgás: \(move)")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                }

                if let form = insight.form, !form.blocks.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("FORMA")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    ForEach(Array(form.blocks.enumerated()), id: \.offset) { _, block in
                        VStack(alignment: .leading, spacing: 3) {
                            if let title = block.title, !title.isEmpty {
                                Text(title)
                                    .font(.appText(11, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                            }
                            ForEach(Array(block.rows.prefix(6).enumerated()), id: \.offset) { _, row in
                                HStack(spacing: 8) {
                                    Text(row.date ?? "–")
                                        .font(.appLabel(9).monospacedDigit())
                                        .foregroundStyle(AppTheme.tertiaryText)
                                        .frame(width: 72, alignment: .leading)
                                    Text("\(row.home ?? "–") – \(row.away ?? "–")")
                                        .font(.appText(10))
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(row.score ?? "–")
                                        .font(.appText(10, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(AppTheme.primaryText)
                                    if let outcome = row.outcome {
                                        Text(outcome)
                                            .font(.appLabel(9))
                                            .foregroundStyle(outcome == "W" ? AppTheme.liveGreen
                                                             : outcome == "D" ? AppTheme.secondaryText
                                                             : AppTheme.warning)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(.bottom, 3)
                    }
                }

                if let h2h = insight.headToHead, !h2h.rows.isEmpty || !(h2h.stats ?? []).isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("EGYMÁS ELLEN")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    if let stats = h2h.stats, !stats.isEmpty {
                        Text(stats.joined(separator: " · "))
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    ForEach(Array(h2h.rows.prefix(8).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            Text(row.date ?? "–")
                                .font(.appLabel(9).monospacedDigit())
                                .foregroundStyle(AppTheme.tertiaryText)
                                .frame(width: 72, alignment: .leading)
                            Text("\(row.home ?? "–") – \(row.away ?? "–")")
                                .font(.appText(10))
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(row.score ?? "–")
                                .font(.appText(10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                if !insight.standings.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("TABELLA")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    ForEach(Array(insight.standings.enumerated()), id: \.offset) { _, group in
                        if let g = group.group, !g.isEmpty {
                            Text(g)
                                .font(.appLabel(9))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                        ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 6) {
                                Text(row.pos ?? "–")
                                    .font(.appLabel(9).monospacedDigit())
                                    .foregroundStyle(AppTheme.tertiaryText)
                                    .frame(width: 20, alignment: .trailing)
                                Text(row.team ?? "–")
                                    .font(.appText(11, weight: isHighlightedTeam(row.team) ? .semibold : .regular))
                                    .foregroundStyle(isHighlightedTeam(row.team) ? AppTheme.accent : AppTheme.primaryText)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(row.gp ?? "–") m")
                                    .font(.appLabel(9).monospacedDigit())
                                    .foregroundStyle(AppTheme.secondaryText)
                                Text("\(row.pts ?? "–") pt")
                                    .font(.appText(11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(AppTheme.primaryText)
                                    .frame(width: 44, alignment: .trailing)
                                Text(row.gf.map { "\($0):\(row.ga ?? "–")" } ?? "–")
                                    .font(.appLabel(9).monospacedDigit())
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .frame(width: 38, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }

                if let stats = insight.overallStats, !stats.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("OVERALL STATISZTIKA (\(homeName) / \(awayName))")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)],
                              alignment: .leading, spacing: 3) {
                        ForEach(stats.keys.sorted(), id: \.self) { key in
                            if let pair = stats[key] {
                                HStack(spacing: 6) {
                                    Text(pair.h ?? "–")
                                        .font(.appLabel(10).monospacedDigit())
                                        .frame(width: 44, alignment: .leading)
                                    Text(key)
                                        .font(.appLabel(9))
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(pair.a ?? "–")
                                        .font(.appLabel(10).monospacedDigit())
                                        .frame(width: 44, alignment: .trailing)
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }

                if let trends = insight.trends, !trends.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("TRENDEK")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    ForEach(trends.keys.sorted(), id: \.self) { key in
                        ForEach(Array((trends[key] ?? []).enumerated()), id: \.offset) { _, trend in
                            if let text = trend.text, !text.isEmpty {
                                Text(text)
                                    .font(.appText(10))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                        }
                    }
                }

                if !insight.injuries.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("SÉRÜLTEK / ELTILTÁSOK")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    ForEach(Array(insight.injuries.enumerated()), id: \.offset) { _, team in
                        if let name = team.team, !name.isEmpty {
                            Text(name)
                                .font(.appText(11, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        ForEach(Array(team.players.enumerated()), id: \.offset) { _, player in
                            Text("\(player.player ?? "–") — \(player.reason ?? "–")\(player.until.map { $0 == "-" ? "" : " (\($0))" } ?? "")")
                                .font(.appText(10))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                }

                if let intro = insight.intro, !intro.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text(insight.introGenerated == true ? "BEVEZETŐ (GENERÁLT SZÖVEG)" : "BEVEZETŐ")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.accent)
                    Text(intro)
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.secondaryText)
                        .textSelection(.enabled)
                }
            }
        }
        .accessibilityIdentifier("match.forebet")
    }
}
