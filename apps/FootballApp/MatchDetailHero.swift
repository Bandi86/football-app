import SwiftUI
import FootballAppCore

// MARK: - Egységes szekció-kártya

/// Minden részletblokk ugyanazt a keretet és címsort kapja: ikon, magyar cím,
/// opcionális forrás-/időpont-megjegyzés. A szín soha nem egyedüli hordozó.
struct DetailSectionCard<Content: View>: View {
    let title: String
    let symbol: String
    var note: String? = nil
    var warning: String? = nil
    let accessibilityID: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                Text(title)
                    .font(.appLabel(11))
                    .tracking(0.4)
                    .foregroundStyle(AppTheme.primaryText)
                Spacer(minLength: 4)
                if let warning {
                    Text(warning).font(.appLabel(9)).foregroundStyle(AppTheme.warning)
                } else if let note {
                    Text(note).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .modifier(AppCardStyle(elevated: true))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(accessibilityID)
    }
}

// MARK: - Hero: csapatcímerek + eredmény/óra elöl

/// A meccsrészletező első, legnagyobb blokkja. A FotMob/Sofascore mintáját
/// követve itt azonnal látszik a két csapat címere, az eredmény vagy a
/// kezdési idő — a szöveges bevezető csak utána jön.
struct MatchHeroHeader: View {
    let detail: MatchDetail
    let scoreText: String
    let scoreNote: String?
    let isLive: Bool
    let logos: LogoStore
    let accessibilityPrefix: String
    let onSelectTeam: (UUID, String) -> Void
    let onSelectCompetition: (UUID, String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let kickoff: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "yyyy. MMMM d., EEEE HH:mm"
        return f
    }()
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "hu_HU")
        f.dateFormat = "HH:mm"
        return f
    }()

    private var statusText: String { MatchRowView.statusLabel(for: detail.status) }
    private var isUpcoming: Bool { ["scheduled", "confirmed"].contains(detail.status) }

    private var statusColor: Color {
        if isLive { return AppTheme.liveGreen }
        if detail.status == "postponed" || detail.status == "canceled" { return AppTheme.warning }
        return AppTheme.secondaryText
    }

    /// A középső oszlop: a lejátszott meccsnél eredmény, a jövőbelinél
    /// nagy kezdési idő — nem hamis 0:0 (FotMob-tanulság).
    @ViewBuilder
    private var centerDisplay: some View {
        VStack(spacing: 2) {
            if isUpcoming {
                Text(detail.kickoffPrecision == "date_only" ? "–:–" : Self.clock.string(from: detail.kickoffAt))
                    .font(.scoreboard(34))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("\(accessibilityPrefix).hero.kickoff")
                Text(detail.kickoffPrecision == "date_only"
                     ? "időpont egyeztetés alatt"
                     : Self.kickoff.string(from: detail.kickoffAt))
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            } else {
                Text(scoreText)
                    .font(.scoreboard(38))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("\(accessibilityPrefix).hero.score")
                if let note = scoreNote {
                    Text(note).font(.appLabel(9)).foregroundStyle(AppTheme.secondaryText)
                } else {
                    Text(statusText).font(.appLabel(10)).foregroundStyle(statusColor)
                }
            }
        }
        .frame(minWidth: 110)
    }

    @ViewBuilder
    private func teamSide(name: String, logo: String?, id: UUID?, isHome: Bool) -> some View {
        let side = isHome ? "hazai" : "vendég"
        let rank = isHome ? detail.homePosition : detail.awayPosition
        let elo = isHome ? detail.homeElo : detail.awayElo
        VStack(spacing: 5) {
            CrestLogo(name: name, path: logo, store: logos, size: 46)
            Group {
                if let id {
                    Button { onSelectTeam(id, name) } label: { Text(name) }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.accent)
                } else { Text(name) }
            }
            .font(.appText(14, weight: .semibold))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 150, minHeight: 34)
            HStack(spacing: 4) {
                if let rank { Text("\(rank).") }
                if let elo { Text("Elo \(Int(elo.rounded()))") }
            }
            .font(.appLabel(9))
            .foregroundStyle(AppTheme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(side) csapat: \(name)" + (rank.map { ", \($0). hely" } ?? ""))
        .accessibilityIdentifier("\(accessibilityPrefix).hero.\(isHome ? "home" : "away")")
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.m) {
            HStack(spacing: 6) {
                Group {
                    if let cid = detail.competitionId {
                        Button { onSelectCompetition(cid, detail.competitionName) } label: {
                            Text("\(detail.competitionName) · \(detail.seasonLabel)")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.accent)
                    } else {
                        Text("\(detail.competitionName) · \(detail.seasonLabel)")
                    }
                }
                .font(.appLabel(10))
                .lineLimit(1)
                if let round = detail.roundLabel {
                    Text("· \(MatchCardModel.roundText(for: round) ?? round)")
                        .font(.appLabel(10))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    if isLive && !reduceMotion { LiveDot() }
                    Text(statusText)
                        .font(.appLabel(10))
                }
                .foregroundStyle(statusColor)
                StatusBadge(state: detail.gateState ?? .unknown)
            }

            HStack(alignment: .center, spacing: AppTheme.Spacing.s) {
                teamSide(name: detail.homeName, logo: detail.homeLogo,
                         id: detail.homeTeamId, isHome: true)
                centerDisplay
                teamSide(name: detail.awayName, logo: detail.awayLogo,
                         id: detail.awayTeamId, isHome: false)
            }

            HeroFormOddsStrip(
                homeForm: detail.homeForm ?? [],
                awayForm: detail.awayForm ?? [],
                odds: detail.odds,
                homeName: detail.homeName,
                awayName: detail.awayName,
                accessibilityPrefix: accessibilityPrefix
            )

            // Minden ténysor EGYSZER, itt — külön metaGrid már nincs.
            VStack(spacing: 3) {
                Text(Self.kickoff.string(from: detail.kickoffAt))
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.secondaryText)
                HStack(spacing: 6) {
                    if let referee = detail.referee, !referee.isEmpty {
                        metaChip("jv: \(referee)")
                    }
                    if let venue = detail.venue?.displayText {
                        metaChip(venue)
                    }
                    if let weather = detail.weather?.displayText {
                        metaChip(weather)
                    }
                }
                .lineLimit(1)
                if let source = detail.statsSource {
                    Text("Statisztika: \(source)")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier("\(accessibilityPrefix).hero.meta")
        }
        .padding(AppTheme.Spacing.l)
        .background(
            LinearGradient(colors: [AppTheme.surfaceElevated, AppTheme.surface],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(AppTheme.accent.opacity(0.25), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(accessibilityPrefix).hero")
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.appLabel(9))
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(AppTheme.surface, in: Capsule())
    }
}
