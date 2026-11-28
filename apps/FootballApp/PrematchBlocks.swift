import SwiftUI
import FootballAppCore

/// S222: a kezdés előtti három blokk — szöveges bevezető, hiányzók és
/// kulcsjátékosok. Minden adat a már betöltött `/v1/match` és `/lineups`,
/// `/player-stats` válaszból jön; új hálózati hívás nincs.
///
/// A research `preview_hu` és az `injuries` **generated, illetve forrás-tény**
/// tartalom — a megjelenített jelzés a szövegben is ott van, nem csak színnel.

/// Tiszta, tesztelhető kiválasztó logika. Nem rajzol, nem olvas adatbázist.
enum PrematchData {
    /// Játékosonkénti legjobb értékelés oldalanként. A kezdő/csere szerep a
    /// felállásból jön; ahol csak játékosstatisztika van, ott a szerep ismeretlen.
    struct Player {
        let side: String
        let sourcePlayerId: String
        let name: String
        let rating: Double
        let role: String?
        let playerEntityId: UUID?
    }

    static func rankedPlayers(
        lineups: [LineupEntry],
        playerStats: [PlayerStatEntry],
        limit: Int = 3
    ) -> [Player] {
        var best: [String: Player] = [:]
        for lineup in lineups {
            guard let rating = lineup.rating else { continue }
            let key = "\(lineup.side)|\(lineup.sourcePlayerId)"
            let player = Player(
                side: lineup.side,
                sourcePlayerId: lineup.sourcePlayerId,
                name: lineup.playerName ?? "Ismeretlen játékos",
                rating: rating,
                role: lineup.role,
                playerEntityId: lineup.playerEntityId
            )
            if best[key].map({ player.rating > $0.rating }) ?? true { best[key] = player }
        }
        for stat in playerStats where stat.statKey.lowercased().contains("rating") {
            guard let rating = stat.value else { continue }
            let key = "\(stat.side)|\(stat.sourcePlayerId)"
            let player = Player(
                side: stat.side,
                sourcePlayerId: stat.sourcePlayerId,
                name: stat.playerName ?? "Ismeretlen játékos",
                rating: rating,
                role: best[key]?.role,
                playerEntityId: stat.playerEntityId ?? best[key]?.playerEntityId
            )
            if best[key].map({ player.rating > $0.rating }) ?? true { best[key] = player }
        }
        return ["home", "away"].flatMap { side in
            best.values
                .filter { $0.side == side }
                .sorted { $0.rating == $1.rating ? $0.name < $1.name : $0.rating > $1.rating }
                .prefix(limit)
        }
    }

    /// Magyar szerep-címke. A forrás nem erősíti meg a kezdőt — ezért
    /// „forrás szerinti" a megfogalmazás.
    static func roleLabel(_ role: String?) -> String {
        switch role?.lowercased() {
        case "starter": return "kezdő (forrás szerint)"
        case "substitute", "bench", "sub": return "kispad (forrás szerint)"
        default: return "szerep nem ismert"
        }
    }

    /// Csak a rögzített góleseményekből számol — nem szezonális góllövőlista.
    static func goalsByPlayer(_ incidents: [MatchIncident]?) -> [String: Int] {
        var counts: [String: Int] = [:]
        for incident in incidents ?? [] where incident.incidentType.lowercased().contains("goal") {
            guard let name = incident.playerName, !name.isEmpty else { continue }
            counts[name, default: 0] += 1
        }
        return counts
    }

    static func injuriesBySide(_ injuries: [MatchInjury]) -> (home: [MatchInjury], away: [MatchInjury], other: [MatchInjury]) {
        (
            injuries.filter { $0.side == "home" },
            injuries.filter { $0.side == "away" },
            injuries.filter { $0.side != "home" && $0.side != "away" }
        )
    }
}

// MARK: - Bevezető

/// A research által generált magyar bevezető a panel tetején. Nincs preview
/// esetén sem üres a blokk: ténysor + egyértelmű hiányüzenet jelenik meg.
struct IntroBlock: View {
    let preview: MatchPreview?
    let competition: String
    let round: String?
    let kickoff: String
    let status: String
    let accessibilityPrefix: String

    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Label("Bevezető", systemImage: "text.alignleft")
                    .font(.appLabel(11))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                if preview != nil {
                    Text("Generált — nem ellenőrzött")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.warning)
                        .accessibilityIdentifier("match.insight.preview.warning")
                }
            }

            if let preview {
                if let title = preview.title, !title.isEmpty {
                    Text(title)
                        .font(.appText(14, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                }
                ForEach(Array((preview.keyPoints ?? []).enumerated()), id: \.offset) { _, point in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").foregroundStyle(AppTheme.accent)
                        Text(point)
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .accessibilityIdentifier("match.insight.preview.section")
                }
                let sections = (preview.sections ?? []).filter { $0.heading != nil || $0.text != nil }
                ForEach(Array((showAll ? sections : Array(sections.prefix(2))).enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 2) {
                        if let heading = section.heading {
                            Text(heading)
                                .font(.appLabel(9))
                                .foregroundStyle(AppTheme.accent)
                        }
                        if let text = section.text {
                            Text(text)
                                .font(.appText(11))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .accessibilityIdentifier("match.insight.preview.section")
                }
                if sections.count > 2 {
                    Button(showAll ? "Kevesebb" : "További \(sections.count - 2) bekezdés") {
                        showAll.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.accent)
                }
            } else {
                Text("\(competition)\(round.map { " · \($0)" } ?? "") · \(kickoff) · \(status)")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.secondaryText)
                Text("A forrás nem adott szöveges bevezetőt.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .background(AppTheme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(accessibilityPrefix).block.intro")
    }
}

// MARK: - Hiányzók

struct AvailabilityBlock: View {
    let injuries: [MatchInjury]
    let homeName: String
    let awayName: String
    let homeLogo: String?
    let awayLogo: String?
    let logos: LogoStore
    let accessibilityPrefix: String

    @State private var showAll = false

    private var grouped: (home: [MatchInjury], away: [MatchInjury], other: [MatchInjury]) {
        PrematchData.injuriesBySide(injuries)
    }

    var body: some View {
        let sides = grouped
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack {
                Label("Hiányzók, sérülések", systemImage: "cross.case")
                    .font(.appLabel(11))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Text("Forrás-tény")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            if injuries.isEmpty {
                Text("Nincs rögzített sérülés a forrásban — ez nem jelenti azt, hogy senki sem hiányzik.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                HStack(alignment: .top, spacing: AppTheme.Spacing.l) {
                    injuryColumn(title: homeName, logo: homeLogo, items: sides.home)
                    Divider()
                    injuryColumn(title: awayName, logo: awayLogo, items: sides.away)
                }
                if !sides.other.isEmpty {
                    Text("Oldal nélkül rögzítve: \(sides.other.map { $0.name ?? "?" }.joined(separator: ", "))")
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                if sides.home.count + sides.away.count > 6 {
                    Button(showAll ? "Kevesebb mutatása" : "Többi hiányzó mutatása") {
                        showAll.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .background(AppTheme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(accessibilityPrefix).block.availability")
    }

    @ViewBuilder
    private func injuryColumn(title: String, logo: String?, items: [MatchInjury]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                CrestLogo(name: title, path: logo, store: logos, size: 18)
                Text(title)
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
            }
            if items.isEmpty {
                Text("Nincs rögzített sérülés")
                    .font(.appText(10))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(Array((showAll ? items : Array(items.prefix(3))).enumerated()), id: \.offset) { _, injury in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(injury.name ?? "Ismeretlen játékos")
                            .font(.appText(11, weight: .medium))
                        Text([injury.type, injury.expectedReturn].compactMap { $0 }.joined(separator: " · "))
                            .font(.appText(10))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .accessibilityIdentifier("match.insight.injury")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Kulcsjátékosok

struct KeyPlayersBlock: View {
    let micro: MatchMicro?
    let incidents: [MatchIncident]?
    let homeName: String
    let awayName: String
    let homeLogo: String?
    let awayLogo: String?
    let logos: LogoStore
    let accessibilityPrefix: String
    let onSelectPlayer: (UUID) -> Void

    private var ranked: [PrematchData.Player] {
        PrematchData.rankedPlayers(
            lineups: micro?.lineups ?? [],
            playerStats: micro?.playerStats ?? []
        )
    }

    private var goals: [String: Int] { PrematchData.goalsByPlayer(incidents) }

    var body: some View {
        let players = ranked
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack {
                Label("Kulcsjátékosok", systemImage: "star")
                    .font(.appLabel(11))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Text("Forrás szerinti szerep — nem megerősített kezdő")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.warning)
            }

            if players.isEmpty {
                Text("Nincs rögzített játékosértékelés a forrásban.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                HStack(alignment: .top, spacing: AppTheme.Spacing.l) {
                    playerColumn(side: "home", title: homeName, logo: homeLogo, players: players)
                    Divider()
                    playerColumn(side: "away", title: awayName, logo: awayLogo, players: players)
                }
            }
            Text("A forrás csak meccs-szintű gólokat ad; szezonális góllövőlista nem áll rendelkezésre.")
                .font(.appText(10))
                .foregroundStyle(AppTheme.tertiaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .background(AppTheme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(accessibilityPrefix).block.keyplayers")
    }

    @ViewBuilder
    private func playerColumn(side: String, title: String, logo: String?, players: [PrematchData.Player]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                CrestLogo(name: title, path: logo, store: logos, size: 18)
                Text(title)
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
            }
            let rows = players.filter { $0.side == side }
            if rows.isEmpty {
                Text("Nincs adat")
                    .font(.appText(10))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(rows, id: \.sourcePlayerId) { player in
                    Button {
                        if let id = player.playerEntityId { onSelectPlayer(id) }
                    } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            HStack {
                                Text(player.name)
                                    .font(.appText(11, weight: .medium))
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(Self.ratingText(player.rating))
                                    .font(.appText(11, weight: .bold).monospacedDigit())
                                    .foregroundStyle(AppTheme.accent)
                            }
                            Text([PrematchData.roleLabel(player.role),
                                  goals[player.name].map { "rögzített gól: \($0)" }]
                                 .compactMap { $0 }.joined(separator: " · "))
                                .font(.appText(10))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(player.playerEntityId == nil)
                    .accessibilityIdentifier("match.prematch.player")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func ratingText(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "hu_HU"), value)
    }
}
