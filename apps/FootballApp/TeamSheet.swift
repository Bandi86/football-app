import SwiftUI
import UniformTypeIdentifiers
import FootballAppCore

/// Csapat-adatlap: fejléc (logó, ország, nem/ág, Elo), megfigyelt mérleg,
/// majd a meccsek verseny szerint csoportosítva.
struct TeamSheet: View {
    /// A WebP UTType nem része a régi UniformTypeIdentifiers katalógusnak,
    /// ezért az azonosítójával kérjük; hiány esetén marad a PNG.
    static var logoTypes: [UTType] {
        [.png, UTType("org.webmproject.webp")].compactMap { $0 }
    }

    let teamId: UUID
    let name: String
    /// Jobb oldali inspectorba ágyazva (nincs saját fejléc/keret/bezárás).
    var embedded = false
    var onOpenMatch: ((UUID) -> Void)? = nil
    var onOpenPlayer: ((UUID) -> Void)? = nil
    @State private var model = TeamDetailModel()
    @State private var metricsModel = TeamMetricsModel()
    @State private var selectedMatch: SelectedMatch?
    @State private var selectedPlayer: SelectedPlayer?
    @State private var showLogoImporter = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if embedded {
                content
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Text(name.uppercased())
                            .font(.appLabel(11))
                            .tracking(2)
                            .foregroundStyle(AppTheme.secondaryText)
                            .accessibilityIdentifier("team.detail")
                        Spacer()
                        Button("Bezárás") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .buttonStyle(.plain)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)

                    Rectangle().fill(AppTheme.hairline).frame(height: 1)
                    content
                }
                .frame(minWidth: 760, minHeight: 600)
                .background(AppTheme.background)
            }
        }
        .task(id: teamId) {
            async let detailLoad: Void = model.load(id: teamId)
            async let metricsLoad: Void = metricsModel.load(teamId: teamId)
            _ = await (detailLoad, metricsLoad)
        }
        .sheet(item: $selectedMatch) { item in
            MatchDetailSheet(matchId: item.id)
        }
        .sheet(item: $selectedPlayer) { item in
            PlayerView(id: item.id)
        }
        .fileImporter(isPresented: $showLogoImporter, allowedContentTypes: Self.logoTypes) { result in
            guard case .success(let url) = result else { return }
            Task {
                guard url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                guard let data = try? Data(contentsOf: url) else { return }
                await model.uploadLogo(teamId: teamId, data: data, filename: url.lastPathComponent)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            ProgressView().controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: {
                Task { await model.load(id: teamId) }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let detail):
            loaded(detail)
        }
    }

    private func loaded(_ detail: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(detail)
            if let error = model.uploadError {
                Text(error)
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.warning)
                    .padding(.horizontal, 24)
                    .accessibilityIdentifier("team.logo.error")
            }
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
            if !(detail.form ?? []).isEmpty || !(detail.next ?? []).isEmpty {
                HStack(alignment: .top, spacing: AppTheme.Spacing.m) {
                    if let form = detail.form, !form.isEmpty {
                        DetailSectionCard(
                            title: "Forma · utolsó 5 meccs",
                            symbol: "chart.line.uptrend.xyaxis",
                            accessibilityID: "team.form.card"
                        ) {
                            TeamFormCard(teamName: detail.detail.name, form: form)
                        }
                    }
                    if let next = detail.next, !next.isEmpty {
                        DetailSectionCard(
                            title: "Következő meccsek",
                            symbol: "calendar",
                            accessibilityID: "team.next.card"
                        ) {
                            TeamNextCard(teamName: detail.detail.name, next: next)
                        }
                    }
                }
                .padding(AppTheme.Spacing.l)
                .accessibilityIdentifier("team.detail.extras")
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
            }
            if let metrics = metricsModel.data {
                TeamMetricsCard(data: metrics)
                    .padding(AppTheme.Spacing.l)
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
            }
            if let players = detail.players, !players.isEmpty {
                DetailSectionCard(
                    title: "Keret",
                    symbol: "person.3",
                    note: "\(players.count) játékos",
                    accessibilityID: "team.squad.card"
                ) {
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
                    ForEach(players) { player in
                        Group {
                            if let playerId = player.playerEntityId {
                                Button {
                                    if let onOpenPlayer { onOpenPlayer(playerId) } else { selectedPlayer = SelectedPlayer(id: playerId) }
                                } label: {
                                    Text(playerLabel(player))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Játékos megnyitása: \(playerLabel(player))")
                            } else {
                                Text(playerLabel(player))
                                    .accessibilityLabel(playerLabel(player))
                            }
                        }
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.primaryText)
                        .accessibilityIdentifier("team.player.\(player.sourcePlayerId)")
                    }
                    }
                }
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
            }
            if detail.matches.isEmpty {
                EmptyStateView(state: .teamMatches)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MatchListView(
                    leagues: LeagueGroup.fromDay(detail.matches),
                    logos: model.logos,
                    focusedMatch: nil
                ) { id in
                    if let uuid = UUID(uuidString: id) {
                        if let onOpenMatch { onOpenMatch(uuid) } else { selectedMatch = SelectedMatch(id: uuid) }
                    }
                }
            }
        }
    }

    private func header(_ detail: TeamDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                TeamMark(path: detail.detail.logo, store: model.logos)
                    .scaleEffect(2.2)
                    .frame(width: 64, height: 64)
                    .padding(.leading, 6)
                VStack(alignment: .leading, spacing: 5) {
                    Text(detail.detail.name)
                        .font(.appText(26, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                    HStack(spacing: 8) {
                        Text(country(detail)).font(.appText(12, weight: .regular))
                            .foregroundStyle(AppTheme.secondaryText)
                        if detail.detail.gender == "female" {
                            badge("NŐI")
                        } else if detail.detail.branch == "youth" {
                            badge("UTÁNPÓLTLÁS")
                        } else if detail.detail.branch == "reserve" {
                            badge("TARTALÉK")
                        }
                        if let elo = detail.detail.elo {
                            badge("ELO (Int(elo.rounded()))")
                        }
                    }
                }
                Spacer(minLength: 8)
                Button {
                    showLogoImporter = true
                } label: {
                    Label("Logó feltöltése", systemImage: "photo.badge.plus")
                        .font(.appLabel(10))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(AppTheme.accent)
                .accessibilityIdentifier("team.logo.upload")
            }
            // A mutatók saját sor: igy nem nyomodnak ossze a HStack-ben,
            // es a feltolto gomb sem csuszik rajuk at keskeny ablaknal.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TeamPresentation.metrics(detail.detail), id: \.label) { m in
                        formChip(m.label, m.value)
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("team.metrics")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private func playerLabel(_ player: TeamPlayer) -> String {
        let name = player.playerName ?? player.sourcePlayerId
        let number = player.shirtNumber.map { "\($0). " } ?? ""
        let position = player.position.map { " · \($0)" } ?? ""
        return number + name + position
    }

    private func country(_ detail: TeamDetail) -> String {
        CountryDisplay.display(code: detail.detail.countryCode,
                               name: detail.detail.countryName).name
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.appText(8.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(AppTheme.accent)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(AppTheme.accent.opacity(0.13), in: Capsule())
    }

    private func formChip(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.appText(13.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
            Text(label)
                .font(.appLabel(8))
                .tracking(0.7)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(width: 52)
        .padding(.vertical, 6)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}


/// A csapat utolsó öt meccsének formája egyetlen sorban (W/D/L chipek).
private struct TeamFormCard: View {
    let teamName: String
    let form: [FormEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack(spacing: AppTheme.Spacing.s) {
                ForEach(form) { entry in
                    Text(entry.outcome)
                        .font(.appText(11, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 22, height: 22)
                        .background(chipColor(entry.outcome), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .help("\(entry.isHome ? "hazai" : "vendég") \(entry.opponentName) ellen \(entry.teamGoals)–\(entry.opponentGoals)")
                        .accessibilityLabel(accessibilityLabel(entry))
                }
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chipColor(_ outcome: String) -> Color {
        switch outcome {
        case "W": return AppTheme.predictionHome
        case "L": return AppTheme.warning
        default: return AppTheme.predictionDraw
        }
    }

    private func accessibilityLabel(_ entry: FormEntry) -> String {
        let result = entry.outcome == "W" ? "győzelem" : (entry.outcome == "L" ? "vereség" : "döntetlen")
        return "\(entry.isHome ? "Hazai" : "Vendég") \(entry.opponentName) ellen \(entry.teamGoals)–\(entry.opponentGoals), \(result)"
    }
}

/// A csapat következő legfeljebb három meccse.
private struct TeamNextCard: View {
    let teamName: String
    let next: [NextMatchEntry]

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "MM. dd. HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            ForEach(next) { entry in
                HStack(spacing: AppTheme.Spacing.s) {
                    Text(Self.formatter.string(from: entry.kickoffAt))
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 82, alignment: .leading)
                    Text(entry.competitionName)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .lineLimit(1)
                        .frame(width: 96, alignment: .leading)
                    Text("\(entry.isHome ? "H" : "V") · \(entry.opponentName)")
                        .font(.appText(12))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                }
                .accessibilityLabel("\(Self.formatter.string(from: entry.kickoffAt)), \(entry.isHome ? "hazai" : "vendég") \(entry.opponentName) ellen, \(entry.competitionName)")
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }
}
