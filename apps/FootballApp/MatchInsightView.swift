import SwiftUI
import FootballAppCore

/// S237: a research-adatok **látható**, jól tagolt kártyákban. Korábban a
/// legtöbb blokk egy összecsukott DisclosureGroup mögött volt — a felhasználó
/// így nem látta, mi van egyáltalán a forrásban. Minden kártya saját AX-
/// azonosítót és magyar címkét kap; a számított tartalom szövegben is jelölve.
struct MatchInsightView: View {
    let insight: MatchInsight
    var accessibilityPrefix: String = "match.detail"

    /// Az üres markets_raw nem számít adatnak — ilyenkor egyértelmű hiányüzenet.
    var showsOddsMarkets: Bool {
        !(insight.oddsMarkets?.marketsRaw?.isEmpty ?? true)
    }

    private static let number: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.numberStyle = .decimal
        f.maximumFractionDigits = 2
        return f
    }()

    private static func num(_ v: Double?) -> String {
        guard let v else { return "–" }
        return number.string(from: NSNumber(value: v)) ?? "–"
    }

    private static func pct(_ v: Double?) -> String {
        guard let v else { return "–" }
        return "\(Int(v.rounded()))%"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            // Egyetlen bizalmi fejléc — az egyes kártyák már nem ismétlik.
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                Text(ResearchPresentation.stamp(source: insight.source,
                                                capturedAt: insight.capturedAt))
                    .font(.appLabel(9))
                Spacer(minLength: 4)
                Text("Számított / nem ellenőrzött")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.warning)
                    .accessibilityIdentifier("match.insight.trust")
            }
            .foregroundStyle(AppTheme.secondaryText)
            // A címkét egészítsük ki a bélyeggel: különben a VoiceOver és az
            // XCUITest csak a "Sparkle" ikont olvassa, az időbélyeg elveszik.
            .accessibilityElement(children: .combine)
            .accessibilityLabel(ResearchPresentation.stamp(source: insight.source,
                                                            capturedAt: insight.capturedAt))
            .accessibilityIdentifier("match.insight")

            if let report = insight.matchReportHu,
               let text = report.text, !text.isEmpty {
                DetailSectionCard(
                    title: "Magyar riport",
                    symbol: "doc.text",
                    warning: "Generált összefoglaló — nem forrás-tény",
                    accessibilityID: "\(accessibilityPrefix).research.report"
                ) {
                    VStack(alignment: .leading, spacing: 5) {
                        if let title = report.title, !title.isEmpty {
                            Text(title)
                                .font(.appText(13, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        Text(text)
                            .font(.appText(12))
                            .foregroundStyle(AppTheme.secondaryText)
                        if let at = report.generatedAt {
                            Text(Self.stampText(at))
                                .font(.appLabel(9))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                    .textSelection(.enabled)
                }
                .accessibilityIdentifier("match.insight.report")
            }

            if let p = insight.prediction {
                DetailSectionCard(
                    title: "Research predikció",
                    symbol: "chart.line.uptrend.xyaxis",
                    warning: "Statisztikai modell — nem forrás-tény",
                    accessibilityID: "\(accessibilityPrefix).research.prediction"
                ) {
                    VStack(alignment: .leading, spacing: 7) {
                        if let prob = p.winProbabilityPct {
                            HStack(spacing: 12) {
                                probCell("Hazai", prob.home)
                                probCell("Döntetlen", prob.draw)
                                probCell("Vendég", prob.away)
                            }
                            .accessibilityIdentifier("match.insight.probabilities")
                        }
                        if let g = p.expectedGoals {
                            row("Várható gólszám",
                                "\(Self.num(g.total)) (h \(Self.num(g.home)) · v \(Self.num(g.away)))")
                        }
                        if let s = p.mostLikelyScore {
                            row("Legvalószínűbb eredmény",
                                "\(s.home ?? 0)–\(s.away ?? 0) · \(Self.pct(s.probabilityPct))")
                        }
                        if let model = p.model, !model.isEmpty {
                            row("Modell", model)
                        }
                        if let note = p.note, !note.isEmpty {
                            Text(note)
                                .font(.appText(10))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                }
                .accessibilityIdentifier("match.insight.prediction.warning")
            }

            if let s = insight.standings {
                DetailSectionCard(
                    title: "Tabella-pillanatkép",
                    symbol: "tablecells",
                    note: ResearchPresentation.standingSource(s),
                    accessibilityID: "\(accessibilityPrefix).research.standings"
                ) {
                    VStack(alignment: .leading, spacing: 4) {
                        row("Hazai", ResearchPresentation.standingRow(s.home))
                            .accessibilityIdentifier("match.insight.standing")
                        row("Vendég", ResearchPresentation.standingRow(s.away))
                            .accessibilityIdentifier("match.insight.standing")
                        if let at = s.snapshotAt {
                            row("Pillanatkép", Self.stampText(at))
                        }
                    }
                }
            }

            if let streaks = insight.h2hStreaks {
                DetailSectionCard(
                    title: "Egymás elleni trend",
                    symbol: "arrow.left.arrow.right",
                    warning: "Számított",
                    accessibilityID: "\(accessibilityPrefix).research.streaks"
                ) {
                    row("Hazai", ResearchPresentation.streak(streaks.home))
                        .accessibilityIdentifier("match.insight.streak")
                    row("Vendég", ResearchPresentation.streak(streaks.away))
                        .accessibilityIdentifier("match.insight.streak")
                }
            }

            if let poll = insight.fanPoll, !(poll.questions ?? []).isEmpty {
                DetailSectionCard(
                    title: "Szurfolói voksok",
                    symbol: "person.2",
                    note: poll.votes.map { "\($0) szavazat" },
                    accessibilityID: "\(accessibilityPrefix).research.poll"
                ) {
                    ForEach(Array(poll.questions!.prefix(4).enumerated()), id: \.offset) { _, q in
                        Text(ResearchPresentation.pollLine(q))
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.secondaryText)
                            .accessibilityIdentifier("match.insight.poll")
                    }
                }
            }

            if let odds = insight.oddsMarkets {
                DetailSectionCard(
                    title: "Fogadási piacok",
                    symbol: "percent",
                    note: ResearchPresentation.marketSummary(odds),
                    accessibilityID: "\(accessibilityPrefix).research.markets"
                ) {
                    if let raw = odds.marketsRaw, !raw.isEmpty {
                        ForEach(raw.keys.sorted().prefix(12), id: \.self) { market in
                            let items = raw[market] ?? [:]
                            VStack(alignment: .leading, spacing: 4) {
                                Text(market)
                                    .font(.appLabel(10))
                                    .foregroundStyle(AppTheme.accent)
                                HStack(spacing: 6) {
                                    ForEach(items.keys.sorted().prefix(4), id: \.self) { key in
                                        marketPill(key, value: items[key])
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel(market + ": " + items.keys.sorted().prefix(4)
                                .map { "\($0) \(Self.num(items[$0]))" }
                                .joined(separator: ", "))
                            .accessibilityIdentifier("match.insight.market")
                        }
                    } else {
                        Text("nincs rögzített piac")
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                }
            }

            if let venue = insight.venueDetails {
                DetailSectionCard(
                    title: "Helyszín részletei",
                    symbol: "mappin.and.ellipse",
                    accessibilityID: "\(accessibilityPrefix).research.venue"
                ) {
                    Text(ResearchPresentation.venueText(venue))
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier("match.insight.venue")
                }
            }
        }
    }

    private static let stampDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy. MM. dd. HH:mm"
        return f
    }()

    private static func stampText(_ d: Date) -> String { stampDate.string(from: d) }

    private func marketPill(_ key: String, value: Double?) -> some View {
        HStack(spacing: 3) {
            Text(key).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
            Text(Self.num(value)).font(.appText(11, weight: .semibold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(AppTheme.surfaceElevated,
                    in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
    }

    @ViewBuilder
    private func probCell(_ label: String, _ value: Double?) -> some View {
        VStack(spacing: 1) {
            Text(label).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
            Text(Self.pct(value))
                .font(.scoreboard(14))
                .foregroundStyle(AppTheme.primaryText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("\(label): \(Self.pct(value))")
    }

    @ViewBuilder
    private func row(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.appLabel(10))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 130, alignment: .leading)
            Text(detail)
                .font(.appText(11))
                .foregroundStyle(AppTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(detail)")
    }
}
