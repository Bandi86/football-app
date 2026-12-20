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

    private var kickoffDisplay: DetailPresentation.KickoffDisplay {
        DetailPresentation.kickoffDisplay(
            precision: detail.kickoffPrecision,
            kickoffAt: detail.kickoffAt
        )
    }

    /// A lista és a részletező ugyanazt az elavultsági szabályt használja:
    /// a régi `live` sor nem „Élő”, hanem eredményre váró.
    private var effectiveStatus: String {
        MatchCardModel.effectiveStatus(
            status: detail.status,
            kickoffAt: detail.kickoffAt,
            now: Date()
        )
    }

    private var statusText: String { MatchRowView.statusLabel(for: effectiveStatus) }
    private var isUpcoming: Bool { ["scheduled", "confirmed"].contains(detail.status) }

    /// Törölt/elhalasztott/félbeszakadt meccsnél a forrásból megmaradt gólszám
    /// nem eredmény: a hero ilyenkor a kezdést és a magyarázatot mutatja, nem
    /// egy hamis pontszámot.
    private var voidNote: String? { DetailPresentation.voidResultNote(status: detail.status) }

    /// A lezárt meccs eredménye egy blokkban: nagy döntő szám, alatta a
    /// félidő és — ha volt — a hosszabbítás/tizenegyesállás.
    private var breakdown: ScoreBreakdown? {
        let ftH = detail.homeFt.map { Int($0) }
        let ftA = detail.awayFt.map { Int($0) }
        let htH = detail.homeHt.map { Int($0) }
        let htA = detail.awayHt.map { Int($0) }
        let etH = detail.homeEt.map { Int($0) }
        let etA = detail.awayEt.map { Int($0) }
        let pH = detail.homePens.map { Int($0) }
        let pA = detail.awayPens.map { Int($0) }
        return ScoreBreakdown.make(
            status: detail.status, homeFt: ftH, awayFt: ftA,
            homeHt: htH, awayHt: htA, homeEt: etH, awayEt: etA,
            homePens: pH, awayPens: pA, decidedBy: detail.decidedBy
        )
    }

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
            if isUpcoming || voidNote != nil {
                Text(kickoffDisplay.primary)
                    .font(.scoreboard(34))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("\(accessibilityPrefix).hero.kickoff")
                Text(kickoffDisplay.secondary)
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                if let zoneLabel = kickoffDisplay.zoneLabel {
                    Text(zoneLabel)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityIdentifier("\(accessibilityPrefix).hero.kickoff.zone")
                }
                if let note = voidNote {
                    Text(note)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.warning)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .accessibilityIdentifier("\(accessibilityPrefix).hero.void")
                }
            } else if let b = breakdown {
                Text(b.finalText)
                    .font(.scoreboard(38))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("\(accessibilityPrefix).hero.score")
                if let label = b.finishLabel {
                    Text(label)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(AppTheme.liveGreen)
                }
                if let half = b.halfTimeText {
                    Text(half)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                        .accessibilityIdentifier("\(accessibilityPrefix).hero.halftime")
                }
                if let extra = b.extraText {
                    Text(extra)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .lineLimit(1)
                        .accessibilityIdentifier("\(accessibilityPrefix).hero.extra")
                }
            } else {
                Text(scoreText)
                    .font(.scoreboard(34))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("\(accessibilityPrefix).hero.score")
                Text(statusText).font(.appLabel(10)).foregroundStyle(statusColor)
            }
        }
        .frame(width: 190)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func teamSide(name: String, logo: String?, id: UUID?, isHome: Bool) -> some View {
        let side = isHome ? "hazai" : "vendég"
        let rank = isHome ? detail.homePosition : detail.awayPosition
        let elo = isHome ? detail.homeElo : detail.awayElo
        VStack(spacing: 7) {
            // A cimer viseli az osszevont 「oldal」 elemet — igy a nev-gomb
            // kulon AX-elem marad, es a navigacios azonosito elerheto.
            CrestLogo(name: name, path: logo, store: logos, size: 56)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(side) csapat: \(name)" + (rank.map { ", \($0). hely" } ?? ""))
                .accessibilityIdentifier("\(accessibilityPrefix).hero.\(isHome ? "home" : "away")")
            Group {
                if let id {
                    Button { onSelectTeam(id, name) } label: { Text(name) }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.accent)
                } else { Text(name) }
            }
            .font(.appText(15, weight: .semibold))
            .lineLimit(2)
            .minimumScaleFactor(0.75)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 170, minHeight: 36)
            .accessibilityIdentifier("\(accessibilityPrefix).link.\(isHome ? "home" : "away").team")
            HStack(spacing: 5) {
                if let rank {
                    Text("\(rank). hely")
                        .font(.appLabel(9).monospacedDigit())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(AppTheme.accent, in: Capsule())
                        .accessibilityLabel("\(rank). helyezés a tabellán")
                }
                if let elo {
                    Text("Elo \(Int(elo.rounded()))")
                        .font(.appLabel(9).monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(AppTheme.surface, in: Capsule())
                }
            }
        }
        .frame(maxWidth: .infinity)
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
                        .accessibilityIdentifier("\(accessibilityPrefix).link.competition")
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

            // Fix szélességű oldalak + rugalmas térközök: a pontszám így
            // garantáltan a két csapat közepén marad, függetlenül a panel
            // szélességétől (korábban a maxInfinity oldalak kinyomták).
            HStack(alignment: .center, spacing: AppTheme.Spacing.s) {
                teamSide(name: detail.homeName, logo: detail.homeLogo,
                         id: detail.homeTeamId, isHome: true)
                    .frame(maxWidth: 240)
                Spacer(minLength: 4)
                centerDisplay
                Spacer(minLength: 4)
                teamSide(name: detail.awayName, logo: detail.awayLogo,
                         id: detail.awayTeamId, isHome: false)
                    .frame(maxWidth: 240)
            }

            HeroFormOddsStrip(
                homeForm: detail.homeForm ?? [],
                awayForm: detail.awayForm ?? [],
                odds: detail.odds,
                homeName: detail.homeName,
                awayName: detail.awayName,
                accessibilityPrefix: accessibilityPrefix
            )

            // Minden ténysor EGYSZER, itt — a felső blokk már kiírja a
            // kezdést, ezért az csak a lejátszott meccsnél ismétlődik.
            VStack(spacing: 5) {
                if !(isUpcoming || voidNote != nil) {
                    Text(kickoffDisplay.fullText)
                        .font(.appLabel(10))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                let hasMeta = (detail.referee?.isEmpty == false)
                    || detail.venue?.displayText != nil
                    || detail.weather?.displayText != nil
                    || DetailPresentation.sourceLabel(detail.statsSource) != nil
                if hasMeta {
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            if let referee = detail.referee, !referee.isEmpty {
                                metaChip("jv: \(referee)")
                            }
                            if let venue = detail.venue?.displayText {
                                metaChip(venue)
                            }
                        }
                        if let weather = detail.weather?.displayText {
                            metaChip(weather)
                        }
                        if let source = DetailPresentation.sourceLabel(detail.statsSource) {
                            Text("Statisztika: \(source)")
                                .font(.appLabel(9))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityIdentifier("\(accessibilityPrefix).hero.meta")
        }
        .padding(.top, AppTheme.Spacing.l)
        .padding(.bottom, AppTheme.Spacing.m)
        .background(
            LinearGradient(colors: [AppTheme.surfaceElevated, AppTheme.surface],
                           startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(AppTheme.hairlineStrong, lineWidth: 1)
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
