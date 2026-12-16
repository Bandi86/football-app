import SwiftUI
import UniformTypeIdentifiers
import FootballAppCore

/// Verseny-adatlap: fejléc + összesítők, majd meccsek és csapat-mérlegek.
struct CompetitionSheet: View {
    /// WebP az azonosítójával (a régi UTType katalógusban nincs külön tagja).
    static var logoTypes: [UTType] {
        [.png, UTType("org.webmproject.webp")].compactMap { $0 }
    }

    let competitionId: UUID
    let name: String
    var date: Date = Date()
    /// Jobb oldali inspectorba ágyazva (nincs saját fejléc/keret/bezárás).
    var embedded = false
    var onOpenMatch: ((UUID) -> Void)? = nil
    var onOpenTeam: ((UUID, String) -> Void)? = nil
    @State private var model = CompetitionDetailModel()
    @State private var tab: CompetitionTab = .matches
    @State private var selectedMatch: SelectedMatch?
    @State private var selectedTeam: EntityTarget?
    @State private var showLogoImporter = false
    @Environment(\.dismiss) private var dismiss

    enum CompetitionTab: String, CaseIterable, Identifiable {
        case matches = "Meccsek"
        case standings = "Tabella"
        case players = "Játékosok"
        case teams = "Csapatok"
        case seasons = "Szezonok"
        var id: String { rawValue }
    }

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
                            .accessibilityIdentifier("competition.detail")
                        Spacer()
                        Button("Bezárás") { dismiss() }
                            .keyboardShortcut(.cancelAction)
                            .buttonStyle(.plain)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(.horizontal, AppTheme.Spacing.xl)
                    .padding(.vertical, 14)

                    Rectangle().fill(AppTheme.hairline).frame(height: 1)
                    content
                }
                .frame(minWidth: 760, minHeight: 620)
                .background(AppTheme.background)
            }
        }
        .task(id: competitionId) { await model.load(id: competitionId, date: date) }
        .sheet(item: $selectedMatch) { item in
            MatchDetailSheet(matchId: item.id)
        }
        .sheet(item: $selectedTeam) { item in
            TeamSheet(teamId: item.id, name: item.name)
        }
        .fileImporter(isPresented: $showLogoImporter, allowedContentTypes: Self.logoTypes) { result in
            guard case .success(let url) = result else { return }
            Task {
                guard url.startAccessingSecurityScopedResource() else { return }
                defer { url.stopAccessingSecurityScopedResource() }
                guard let data = try? Data(contentsOf: url) else { return }
                await model.uploadLogo(competitionId: competitionId, data: data, filename: url.lastPathComponent)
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
                Task { await model.load(id: competitionId, date: date) }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let detail):
            loaded(detail)
        }
    }

    private func loaded(_ detail: CompetitionDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(detail)
            if let error = model.uploadError {
                Text(error)
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.warning)
                    .padding(.horizontal, AppTheme.Spacing.xl)
                    .accessibilityIdentifier("competition.logo.error")
            }
            tabBar(detail)
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
            switch tab {
            case .matches:
                MatchListView(
                    leagues: LeagueGroup.fromDay(detail.matches),
                    logos: model.logos,
                    focusedMatch: nil
                ) { id in
                    if let uuid = UUID(uuidString: id) {
                        if let onOpenMatch { onOpenMatch(uuid) } else { selectedMatch = SelectedMatch(id: uuid) }
                    }
                }
            case .standings:
                standingsList(detail.standings ?? [])
            case .players:
                playersList(detail.players ?? [])
            case .teams:
                teamsList(detail.teams)
            case .seasons:
                seasonsList(model.seasons)
            }
        }
    }

    private func header(_ detail: CompetitionDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                CompetitionLogo(path: detail.detail.logo, store: model.logos,
                                fallbackFlag: detail.detail.countryCode)
                    .scaleEffect(1.5)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(detail.detail.name)
                        .font(.appText(24, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text(subtitle(detail))
                        .font(.appLabel(10))
                        .tracking(1.2)
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
                Button {
                    showLogoImporter = true
                } label: {
                    Label("Logó feltöltése", systemImage: "photo.badge.plus")
                        .font(.appLabel(10))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(AppTheme.accent)
                .accessibilityIdentifier("competition.logo.upload")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(CompetitionPresentation.metrics(detail.detail), id: \.label) { m in
                        aggregate(m.label, m.value)
                    }
                }
            }
            .accessibilityIdentifier("competition.metrics")
            Text("A fejléc csak ellenőrzött publikációjú meccseket számol; a Meccsek fül az ideigleneseket is mutatja.")
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.tertiaryText)
                .accessibilityIdentifier("competition.metrics.note")
        }
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.vertical, AppTheme.Spacing.l)
    }

    private func subtitle(_ detail: CompetitionDetail) -> String {
        var parts: [String] = []
        let display = CountryDisplay.display(code: detail.detail.countryCode,
                                             name: detail.detail.countryName)
        if display.name != "Ismeretlen" { parts.append(display.name.uppercased()) }
        if let season = detail.detail.seasonLabel { parts.append(season) }
        parts.append("±14 NAP")
        return parts.joined(separator: " · ")
    }

    private func bttsText(_ detail: CompetitionDetail) -> String {
        guard detail.detail.matches > 0 else { return "–" }
        let pct = Double(detail.detail.bttsMatches) / Double(detail.detail.matches) * 100
        return String(format: "%.0f%%", pct)
    }

    private func aggregate(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.appText(17, weight: .semibold).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
            Text(label.uppercased())
                .font(.appLabel(8.5))
                .tracking(0.9)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(minWidth: 86)
        .padding(.vertical, 8)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func tabBar(_ detail: CompetitionDetail) -> some View {
        DetailTabStrip(
            items: CompetitionTab.allCases.map { candidate in
                DetailTabItem(id: candidate.rawValue,
                              title: candidate.rawValue,
                              symbol: symbol(candidate),
                              count: count(candidate, detail))
            },
            selectedID: tab.rawValue,
            containerIdentifier: "competition.tabs",
            containerLabel: "Verseny szekciók",
            identifier: { item in "competition.tab.\(item.id)" },
            onSelect: { item in
                guard let candidate = CompetitionTab(rawValue: item.id) else { return }
                tab = candidate
            }
        )
    }

    private func symbol(_ tab: CompetitionTab) -> String {
        switch tab {
        case .matches: return "soccerball"
        case .standings: return "tablecells"
        case .players: return "trophy.fill"
        case .teams: return "person.3"
        case .seasons: return "calendar"
        }
    }

    private func count(_ tab: CompetitionTab, _ detail: CompetitionDetail) -> Int {
        switch tab {
        case .matches: return detail.matches.count
        case .standings: return detail.standings?.count ?? 0
        case .players: return detail.players?.count ?? 0
        case .teams: return detail.teams.count
        case .seasons: return model.seasons.count
        }
    }

    private func seasonsList(_ seasons: [CompetitionSeason]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if seasons.isEmpty {
                    EmptyStateView(state: .competitionSeasons)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, AppTheme.Spacing.xl)
                } else {
                    ForEach(seasons) { season in
                        HStack {
                            Text(season.label)
                                .font(.appText(13, weight: .semibold))
                                .frame(width: 90, alignment: .leading)
                            Text("\(season.matches) meccs")
                                .font(.appText(12, weight: .regular))
                                .foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text("eredmény \(season.withResult)")
                                .font(.appText(11, weight: .regular))
                                .foregroundStyle(AppTheme.secondaryText)
                            Text("odds \(season.withOdds)")
                                .font(.appText(11, weight: .regular))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(.horizontal, AppTheme.Spacing.xl)
                        .padding(.vertical, 10)
                        Rectangle().fill(AppTheme.hairline).frame(height: 1)
                    }
                }
            }
        }
    }

    private func playersList(_ rows: [CompetitionPlayer]) -> some View {
        Group {
            if rows.isEmpty {
                EmptyStateView(state: .competitionStandings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        HStack(spacing: AppTheme.Spacing.s) {
                            Text("#").frame(width: 28, alignment: .leading)
                            Text("JÁTÉKOS").frame(maxWidth: .infinity, alignment: .leading)
                            Text("CSAPAT").frame(width: 130, alignment: .leading)
                            ForEach(["G", "A", "P", "É"], id: \.self) { label in
                                Text(label).frame(width: 34, alignment: .trailing)
                            }
                        }
                        .font(.appLabel(9.5))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, AppTheme.Spacing.xl)
                        .padding(.vertical, 8)
                        Rectangle().fill(AppTheme.hairline).frame(height: 1)
                        ForEach(rows) { row in
                            HStack(spacing: AppTheme.Spacing.s) {
                                Text("\(row.rank)")
                                    .font(.appText(11, weight: .regular).monospacedDigit())
                                    .foregroundStyle(row.rank <= 3 ? AppTheme.accent : AppTheme.secondaryText)
                                    .frame(width: 28, alignment: .leading)
                                Text(row.name)
                                    .font(.appText(12))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(row.teamName ?? "–")
                                    .font(.appLabel(10))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                                    .frame(width: 130, alignment: .leading)
                                statValue(row.goals)
                                statValue(row.assists)
                                statValue(row.minutes)
                                if let rating = row.rating {
                                    Text(String(format: "%.2f", rating))
                                        .font(.appText(11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(AppTheme.primaryText)
                                        .frame(width: 34, alignment: .trailing)
                                } else {
                                    Text("–").frame(width: 34, alignment: .trailing)
                                }
                            }
                            .padding(.horizontal, AppTheme.Spacing.xl)
                            .padding(.vertical, 7)
                            .accessibilityIdentifier("competition.player.row.\(row.rank)")
                            Rectangle().fill(AppTheme.hairline).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func standingsList(_ rows: [CompetitionStanding]) -> some View {
        Group {
            if rows.isEmpty {
                EmptyStateView(state: .competitionStandings)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        HStack(spacing: AppTheme.Spacing.s) {
                            Text("#").frame(width: 28, alignment: .leading)
                            Text("CSAPAT").frame(maxWidth: .infinity, alignment: .leading)
                            ForEach(["M", "GY", "D", "V", "LG", "KG", "GK", "P"], id: \.self) { label in
                                Text(label).frame(width: 30, alignment: .trailing)
                            }
                        }
                        .font(.appLabel(9.5))
                        .tracking(0.8)
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, AppTheme.Spacing.xl)
                        .padding(.vertical, 8)
                        Rectangle().fill(AppTheme.hairline).frame(height: 1)
                        ForEach(rows) { row in
                          Button {
                            openTeam(row.teamId, row.name)
                          } label: {
                            HStack(spacing: AppTheme.Spacing.s) {
                                Text("\(row.position)")
                                    .font(.appText(11, weight: .regular).monospacedDigit())
                                    .foregroundStyle(row.position <= 4 ? AppTheme.accent : AppTheme.secondaryText)
                                    .frame(width: 28, alignment: .leading)
                                CrestLogo(name: row.name, path: row.logo, store: model.logos, size: 18)
                                Text(row.name)
                                    .font(.appText(12))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                statValue(row.played)
                                statValue(row.wins)
                                statValue(row.draws)
                                statValue(row.losses)
                                statValue(row.goalsFor)
                                statValue(row.goalsAgainst)
                                statValue(row.goalDiff, signed: true)
                                Text("\(row.points)")
                                    .font(.appText(12, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(AppTheme.primaryText)
                                    .frame(width: 30, alignment: .trailing)
                            }
                            .padding(.horizontal, AppTheme.Spacing.xl)
                            .padding(.vertical, 7)
                          }
                          .buttonStyle(.borderless)
                          .accessibilityLabel("Csapat megnyitása: \(row.name)")
                          .accessibilityIdentifier("competition.standing.\(row.teamId.uuidString)")
                          Rectangle().fill(AppTheme.hairline).frame(height: 1)
                        }
                    }
                }
            }
        }
    }

    private func statValue(_ value: Int, signed: Bool = false) -> some View {
        Text(signed && value > 0 ? "+\(value)" : "\(value)")
            .font(.appText(11, weight: .regular).monospacedDigit())
            .foregroundStyle(AppTheme.secondaryText)
            .frame(width: 30, alignment: .trailing)
    }

    private func teamsList(_ teams: [CompetitionTeam]) -> some View {
        Group {
            if teams.isEmpty {
                EmptyStateView(state: .competitionTeams)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(teams.enumerated()), id: \.element.id) { index, team in
                            teamRow(team)
                            if index < teams.count - 1 {
                                Rectangle().fill(AppTheme.hairline)
                                    .frame(height: 1).padding(.leading, 52)
                            }
                        }
                    }
                    .background(AppTheme.surfaceElevated,
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AppTheme.hairline))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(AppTheme.Spacing.xl)
                }
            }
        }
    }

    private func teamRow(_ team: CompetitionTeam) -> some View {
        Button {
            openTeam(team.teamId, team.name)
        } label: {
        HStack(spacing: AppTheme.Spacing.m) {
            TeamMark(path: team.logo, store: model.logos)
            Text(team.name)
                .font(.appText(14))
                .foregroundStyle(AppTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            statColumn("M", "\(team.played)")
            statColumn("GY", "\(team.wins)")
            statColumn("D", "\(team.draws)")
            statColumn("V", "\(team.losses)")
            statColumn("GÓL", "\(team.goalsFor)–\(team.goalsAgainst)")
            statColumn("GK", CompetitionPresentation.goalDiffText(
                CompetitionPresentation.teamGoalDiff(team)))
            statColumn("P", "\(CompetitionPresentation.teamPoints(team))")
        }
        .padding(.horizontal, AppTheme.Spacing.l)
        .padding(.vertical, 10)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Csapat megnyitása: \(team.name)")
        .accessibilityIdentifier("competition.team.\(team.teamId.uuidString)")
    }

    private func statColumn(_ label: String, _ value: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.appText(12.5).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
            Text(label)
                .font(.appLabel(8))
                .tracking(0.6)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(width: 42, alignment: .trailing)
    }

    private func openTeam(_ id: UUID, _ name: String) {
        if let onOpenTeam { onOpenTeam(id, name) } else { selectedTeam = EntityTarget(id: id, name: name, kind: "team") }
    }
}

struct TeamMark: View {
    let path: String?
    let store: LogoStore
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(1.5)
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(AppTheme.surface)
            }
        }
        .frame(width: 24, height: 24)
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(AppTheme.hairline))
        .task(id: path) {
            guard let path else { return }
            image = await store.image(for: path)
        }
    }
}
