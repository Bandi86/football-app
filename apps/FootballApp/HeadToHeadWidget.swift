import SwiftUI
import FootballAppCore

/// S239: az „Egymás ellen" egyetlen widget. A számolt összesítő és a
/// meccsenkénti lista korábban külön kártya volt — most egy helyen,
/// világos hierarchiával: elöl a mutatók coverage-szal, alatta a meccsek.
struct HeadToHeadWidget: View {
    let summary: H2HSummary?
    let entries: [HeadToHeadEntry]
    let homeName: String
    let awayName: String
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void

    @FocusState private var focusedMatch: UUID?
    @State private var hoveredMatch: UUID?

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy. MM. dd."
        return f
    }()

    private var metrics: [DetailPresentation.H2HMetric] {
        DetailPresentation.h2hMetrics(summary)
    }

    /// Meccsenkénti kiegészítő adatok — csak akkor, ha a forrás rögzítette.
    private func statLine(_ entry: HeadToHeadEntry) -> String? {
        var parts: [String] = []
        if let h = entry.homeXg, let a = entry.awayXg {
            parts.append(String(format: "xG %.2f–%.2f", locale: Locale(identifier: "hu_HU"), h, a))
        }
        if let h = entry.homeCorners, let a = entry.awayCorners {
            parts.append("szöglet \(h)–\(a)")
        }
        let cards = (entry.homeYellow ?? 0) + (entry.awayYellow ?? 0)
            + (entry.homeRed ?? 0) + (entry.awayRed ?? 0)
        if entry.homeYellow != nil || entry.homeRed != nil {
            parts.append("lap \(cards)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func score(_ entry: HeadToHeadEntry) -> String {
        guard let h = entry.homeGoals, let a = entry.awayGoals else { return "–" }
        return "\(h)–\(a)"
    }

    var body: some View {
        DetailSectionCard(
            title: "Egymás ellen",
            symbol: "arrow.left.arrow.right",
            note: summary.map { "\($0.withStats)/\($0.matches) meccs statisztikával" },
            accessibilityID: "\(accessibilityPrefix).block.h2h"
        ) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
                if !metrics.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                              spacing: AppTheme.Spacing.s) {
                        ForEach(metrics, id: \.label) { m in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.label)
                                    .font(.appLabel(9))
                                    .foregroundStyle(AppTheme.secondaryText)
                                Text(m.value)
                                    .font(.scoreboard(19))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text(m.coverage)
                                    .font(.appLabel(9))
                                    .foregroundStyle(AppTheme.tertiaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(AppTheme.surface,
                                        in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip,
                                                             style: .continuous))
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(m.label): \(m.value), \(m.coverage)")
                            .accessibilityIdentifier("\(accessibilityPrefix).h2h.metric")
                        }
                    }
                    Text("A szöglet- és lapmutatók csak azokból a meccsekből számolnak, amelyekhez van rögzített statisztika.")
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.tertiaryText)
                } else {
                    Text("Nincs elég rögzített adat az összesítéshez.")
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.tertiaryText)
                }

                if !entries.isEmpty {
                    Divider().overlay(AppTheme.hairline)
                    Text("Korábbi meccsek").sectionLabel()
                    ForEach(entries) { entry in
                        Button { onSelectMatch(entry.matchId) } label: {
                            HStack(spacing: AppTheme.Spacing.s) {
                                Text(Self.day.string(from: entry.kickoffAt))
                                    .font(.appLabel(10))
                                    .foregroundStyle(AppTheme.tertiaryText)
                                    .frame(width: 100, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(entry.homeName) – \(entry.awayName)")
                                        .font(.appText(12))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .lineLimit(1)
                                    Text(entry.competitionName)
                                        .font(.appLabel(9))
                                        .foregroundStyle(AppTheme.tertiaryText)
                                        .lineLimit(1)
                                    if let detail = statLine(entry) {
                                        Text(detail)
                                            .font(.appLabel(9))
                                            .foregroundStyle(AppTheme.accent)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 4)
                                Text(score(entry))
                                    .font(.scoreboard(14, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(AppTheme.tertiaryText)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(AppTheme.surfaceElevated,
                                        in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip,
                                                             style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: AppTheme.Radius.chip,
                                                 style: .continuous)
                                    .strokeBorder(
                                        focusedMatch == entry.matchId ? AppTheme.accent
                                            : hoveredMatch == entry.matchId ? AppTheme.hairlineStrong
                                                : Color.clear,
                                        lineWidth: focusedMatch == entry.matchId ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .focused($focusedMatch, equals: entry.matchId)
                        .onHover { hoveredMatch = $0 ? entry.matchId : nil }
                        // Közös, tesztelt címke/azonosító: a hiányzó eredményt
                        // nem írja át 0–0-ra, és minden lánc-meccs egyedi.
                        .accessibilityLabel(AccessibilityLabels.headToHeadMatchLabel(entry))
                        .accessibilityIdentifier(AccessibilityLabels.headToHeadMatchIdentifier(
                            for: entry.matchId, detailPrefix: accessibilityPrefix))
                    }
                }
            }
        }
    }
}
