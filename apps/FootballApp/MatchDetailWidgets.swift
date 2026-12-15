import SwiftUI
import FootballAppCore

struct StandingsSlice: View {
    let homeName: String
    let awayName: String
    let rows: [CompetitionStanding]
    let store: LogoStore

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            header
            ForEach(rows) { row in
                rowView(row: row)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("#").frame(width: 22, alignment: .leading)
            Text("CSAPAT").frame(maxWidth: .infinity, alignment: .leading)
            Text("M").frame(width: 22, alignment: .trailing)
            Text("GY").frame(width: 22, alignment: .trailing)
            Text("D").frame(width: 22, alignment: .trailing)
            Text("V").frame(width: 22, alignment: .trailing)
            Text("GK").frame(width: 30, alignment: .trailing)
            Text("P").frame(width: 26, alignment: .trailing)
        }
        .font(.appLabel(8))
        .tracking(1.1)
        .foregroundStyle(AppTheme.tertiaryText)
    }

    private func rowView(row: CompetitionStanding) -> some View {
        let isHome = row.name == homeName
        let isAway = row.name == awayName
        return HStack(spacing: 8) {
            Text("\(row.position).")
                .font(.appText(11, weight: .semibold))
                .foregroundStyle(isHome || isAway ? AppTheme.accent : AppTheme.secondaryText)
                .frame(width: 22, alignment: .leading)
            HStack(spacing: 6) {
                CrestLogo(name: row.name, path: row.logo, store: store, size: 14)
                Text(row.name)
                    .font(.appText(11, weight: isHome || isAway ? .semibold : .regular))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            stat("M", row.played)
            stat("GY", row.wins)
            stat("D", row.draws)
            stat("V", row.losses)
            Text(row.goalDiff > 0 ? "+\(row.goalDiff)" : "\(row.goalDiff)")
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 30, alignment: .trailing)
            Text("\(row.points)")
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 26, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            (isHome || isAway) ? AppTheme.surfaceElevated : Color.clear,
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
        )
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        Text("\(value)")
            .font(.appText(11))
            .foregroundStyle(AppTheme.secondaryText)
            .frame(width: 22, alignment: .trailing)
            .accessibilityLabel("\(label) \(value)")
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
