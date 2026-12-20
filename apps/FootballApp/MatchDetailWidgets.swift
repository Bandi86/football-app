import SwiftUI
import FootballAppCore

/// Bajnoki tabella-részlet a meccs két csapata körül. A két érintett csapat
/// színes sávval és háttérrel kiemelt; minden sor megmutatja a gólarányt is.
struct StandingsSlice: View {
    let homeName: String
    let awayName: String
    let rows: [CompetitionStanding]
    let store: LogoStore

    private enum Col {
        static let rank: CGFloat = 24
        static let compact: CGFloat = 26
        static let goals: CGFloat = 56
        static let diff: CGFloat = 34
        static let points: CGFloat = 32
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1).padding(.vertical, 2)
            ForEach(rows) { row in
                rowView(row: row)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("#").frame(width: Col.rank, alignment: .leading)
            Text("CSAPAT").frame(maxWidth: .infinity, alignment: .leading)
            Text("M").frame(width: Col.compact, alignment: .trailing)
            Text("GY").frame(width: Col.compact, alignment: .trailing)
            Text("D").frame(width: Col.compact, alignment: .trailing)
            Text("V").frame(width: Col.compact, alignment: .trailing)
            Text("GÓL").frame(width: Col.goals, alignment: .trailing)
            Text("GK").frame(width: Col.diff, alignment: .trailing)
            Text("P").frame(width: Col.points, alignment: .trailing)
        }
        .font(.appLabel(8))
        .tracking(1.1)
        .foregroundStyle(AppTheme.tertiaryText)
        .padding(.horizontal, 6)
    }

    private func rowView(row: CompetitionStanding) -> some View {
        let isHome = row.name == homeName
        let isAway = row.name == awayName
        let highlighted = isHome || isAway
        let tint: Color = isHome ? AppTheme.accent : AppTheme.liveGreen
        return HStack(spacing: 6) {
            Text("\(row.position).")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(highlighted ? tint : AppTheme.secondaryText)
                .frame(width: Col.rank, alignment: .leading)
            HStack(spacing: 6) {
                CrestLogo(name: row.name, path: row.logo, store: store, size: 16)
                Text(row.name)
                    .font(.appText(11, weight: highlighted ? .semibold : .regular))
                    .foregroundStyle(highlighted ? AppTheme.primaryText : AppTheme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            stat("\(row.played)", width: Col.compact)
            stat("\(row.wins)", width: Col.compact)
            stat("\(row.draws)", width: Col.compact)
            stat("\(row.losses)", width: Col.compact)
            Text("\(row.goalsFor):\(row.goalsAgainst)")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: Col.goals, alignment: .trailing)
            Text(row.goalDiff > 0 ? "+\(row.goalDiff)" : "\(row.goalDiff)")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(row.goalDiff > 0 ? AppTheme.liveGreen
                                 : row.goalDiff < 0 ? AppTheme.warning : AppTheme.secondaryText)
                .frame(width: Col.diff, alignment: .trailing)
            Text("\(row.points)")
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: Col.points, alignment: .trailing)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .background(
            highlighted ? tint.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
        )
        .overlay(alignment: .leading) {
            if highlighted {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint)
                    .frame(width: 3)
                    .padding(.vertical, 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.position). \(row.name), \(row.played) mérkőzés, \(row.wins) győzelem, \(row.draws) döntetlen, \(row.losses) vereség, \(row.goalsFor):\(row.goalsAgainst), \(row.goalDiff >= 0 ? "+" : "")\(row.goalDiff), \(row.points) pont")
    }

    private func stat(_ value: String, width: CGFloat) -> some View {
        Text(value)
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(AppTheme.secondaryText)
            .frame(width: width, alignment: .trailing)
    }
}

struct FormStrip: View {
    let homeName: String
    let awayName: String
    let homeForm: [FormEntry]
    let awayForm: [FormEntry]
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void

    @FocusState private var focusedMatch: UUID?
    @State private var hoveredMatch: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("FORMA · UTOLSÓ 5 MECCS")
                .font(.appLabel(9))
                .tracking(1.4)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("\(accessibilityPrefix).form")
            row(name: homeName, entries: homeForm)
            row(name: awayName, entries: awayForm)
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }

    private func row(name: String, entries: [FormEntry]) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Text(name)
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .frame(width: 190, alignment: .leading)
            if entries.isEmpty {
                Text("nincs korábbi lejátszott meccs")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(entries) { entry in
                    Button {
                        onSelectMatch(entry.matchId)
                    } label: {
                        Text(entry.outcome)
                            .font(.appText(11, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 28, height: 28)
                            .background(chipColor(entry.outcome), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .frame(minWidth: 36, minHeight: 36)
                    .contentShape(Rectangle())
                    .help("\(entry.isHome ? "hazai" : "vendég") \(entry.opponentName) ellen \(entry.teamGoals)–\(entry.opponentGoals)")
                    .accessibilityLabel(AccessibilityLabels.formMatchLabel(teamName: name, entry))
                    .accessibilityIdentifier(AccessibilityLabels.formMatchIdentifier(
                        for: entry.matchId,
                        detailPrefix: accessibilityPrefix
                    ))
                    .focusAccessibility(focusedMatch == entry.matchId)
                    .focusable()
                    .focused($focusedMatch, equals: entry.matchId)
                    .onKeyPress(.return) {
                        onSelectMatch(entry.matchId)
                        return .handled
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                focusedMatch == entry.matchId ? AppTheme.accent
                                    : (hoveredMatch == entry.matchId ? AppTheme.hairlineStrong : Color.clear),
                                lineWidth: focusedMatch == entry.matchId ? 2 : 1
                            )
                    )
                    .onHover { hovering in hoveredMatch = hovering ? entry.matchId : nil }
                }
            }
            Spacer()
        }
    }

    private func chipColor(_ outcome: String) -> Color {
        switch outcome {
        case "W": return AppTheme.predictionHome
        case "L": return AppTheme.warning
        default: return AppTheme.predictionDraw
        }
    }
}

/// A két csapat következő meccsei: ki ellen, hol és mikor.
struct NextMatchesStrip: View {
    let homeName: String
    let awayName: String
    let homeNext: [NextMatchEntry]
    let awayNext: [NextMatchEntry]
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void

    @FocusState private var focusedMatch: UUID?
    @State private var hoveredMatch: UUID?

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "MM. dd. HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            row(name: homeName, entries: homeNext)
            row(name: awayName, entries: awayNext)
        }
    }

    private func row(name: String, entries: [NextMatchEntry]) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Text(name)
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .frame(width: 190, alignment: .leading)
            if entries.isEmpty {
                Text("nincs betárazott következő meccs")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(entries) { entry in
                    Button {
                        onSelectMatch(entry.matchId)
                    } label: {
                        HStack(spacing: 5) {
                            Text(Self.formatter.string(from: entry.kickoffAt))
                                .font(.appText(10))
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text(entry.opponentName)
                                .font(.appText(11, weight: .medium))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                            Text(entry.isHome ? "H" : "V")
                                .font(.appLabel(8))
                                .foregroundStyle(AppTheme.secondaryText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .frame(minHeight: 32)
                        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
                                .strokeBorder(
                                    focusedMatch == entry.matchId ? AppTheme.accent
                                        : (hoveredMatch == entry.matchId ? AppTheme.hairlineStrong : Color.clear),
                                    lineWidth: focusedMatch == entry.matchId ? 2 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .help(entry.competitionName)
                    .accessibilityLabel(AccessibilityLabels.nextMatchLabel(teamName: name, entry))
                    .accessibilityIdentifier(AccessibilityLabels.nextMatchIdentifier(
                        for: entry.matchId,
                        detailPrefix: accessibilityPrefix
                    ))
                    .focusAccessibility(focusedMatch == entry.matchId)
                    .focusable()
                    .focused($focusedMatch, equals: entry.matchId)
                    .onKeyPress(.return) {
                        onSelectMatch(entry.matchId)
                        return .handled
                    }
                    .onHover { hovering in hoveredMatch = hovering ? entry.matchId : nil }
                }
            }
            Spacer()
        }
    }
}
