import SwiftUI
import FootballAppCore

/// Egyetlen prezentációs pont: több `.sheet` ugyanahhoz a nézethez rendre
/// elveszíti az újonnan beállított értéket (l. S1 UI-teszt tapasztalat).
private enum DetailOverlay: Identifiable {
    case manual(ManualEditTarget)
    case match(SelectedMatch)
    case entity(EntityTarget)
    case player(UUID)

    var id: UUID {
        switch self {
        case .manual(let target): return target.id
        case .match(let target): return target.id
        case .entity(let target): return target.id
        case .player(let id): return id
        }
    }
}

/// A meccs-részletezés közös gazdája: a modalis sheet és a főoldal jobb
/// panelje is ezt rajzolja. Minden szakasz adatvezérelt — ami hiányzik, az
/// nem jelenik meg, hamis értéket nem rajzolunk. Egy helyen marad a betöltés,
/// a hibaállapot és a kapcsolódó lapok (manuális szerkesztés, meccs, csapat,
/// verseny, játékos) kezelése is.
struct MatchDetailPane: View {
    let matchId: UUID
    /// Láncolt meccslapnál a fejléc „Vissza" gombot mutat.
    var isPresentedInChain = false
    /// Napi nézetből érkező azonos meccs a friss élő eredményhez.
    var dayMatch: DayMatch? = nil
    /// Bezáró gomb: a sheet a `dismiss`-t, a beágyazott panel a kijelölés
    /// törlését küldi ide. `nil` esetén nincs bezáró gomb.
    var onClose: (() -> Void)? = nil
    var headerTitle = "Meccs"
    /// A tartalom maximális szélessége. A sheet a régi 860 pt-et használja,
    /// a széles jobb panel viszont kihasználja a rendelkezésre álló helyet.
    var contentMaxWidth: CGFloat? = nil
    /// Inspector-navigáció: ha meg van adva, a csapat/verseny/meccs linkek
    /// nem sheetet nyitnak, hanem a jobb oldali panel rétegébe navigálnak.
    var onOpenTeam: ((UUID, String) -> Void)? = nil
    var onOpenCompetition: ((UUID, String) -> Void)? = nil
    var onOpenMatch: ((UUID) -> Void)? = nil

    @State private var model = MatchDetailModel()
    @State private var overlay: DetailOverlay?

    private var accessibilityPrefix: String {
        isPresentedInChain ? "match.detail.\(matchId.uuidString)" : "match.detail"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if isPresentedInChain {
                    Button("Vissza") { overlay = nil }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.accent)
                        .accessibilityIdentifier("match.detail.back")
                        .onExitCommand { overlay = nil }
                }
                Text(headerTitle)
                    .font(.appText(15, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(accessibilityPrefix)
                Spacer()
                Button {
                    overlay = model.detail.map { .manual(ManualEditTarget(detail: $0)) }
                } label: {
                    Label("Meccs szerkesztése", systemImage: "square.and.pencil")
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.detail == nil ? AppTheme.tertiaryText : AppTheme.accent)
                .disabled(model.detail == nil)
                .help(model.detail == nil
                      ? "A szerkesztés a meccs betöltése után érhető el."
                      : "Kezdés, státusz és eredmény szerkesztése")
                .accessibilityIdentifier("match.detail.manual")
                if let onClose {
                    Button("Bezárás", action: onClose)
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .padding(.horizontal, AppTheme.Spacing.xl)
            .padding(.vertical, AppTheme.Spacing.m)

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            content
        }
        .task(id: matchId) { await model.load(matchId: matchId) }
        .sheet(item: $overlay) { target in
            switch target {
            case .manual(let edit):
                ManualResultSheet(model: model, detail: edit.detail)
            case .match(let match):
                MatchDetailSheet(matchId: match.id, isPresentedInChain: true)
            case .entity(let entity):
                if entity.kind == "competition" {
                    CompetitionSheet(competitionId: entity.id, name: entity.name)
                } else {
                    TeamSheet(teamId: entity.id, name: entity.name)
                }
            case .player(let playerId):
                PlayerView(id: playerId)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: {
                Task { await model.load(matchId: matchId) }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let detail):
            MatchDetailContent(
                detail: detail,
                micro: model.micro,
                markets: model.markets,
                prediction: model.prediction,
                dayMatch: dayMatch,
                analysis: model.analysis,
                homeMetrics: model.homeMetrics,
                awayMetrics: model.awayMetrics,
                notes: model.notes,
                history: model.history,
                onAddNote: { body, kind in
                    try? await model.addNote(matchId: detail.id, body: body, kind: kind)
                },
                logos: model.logos,
                contentMaxWidth: contentMaxWidth,
                accessibilityPrefix: accessibilityPrefix,
                onSelectMatch: { id in
                    if let onOpenMatch { onOpenMatch(id) } else { overlay = .match(SelectedMatch(id: id)) }
                },
                onSelectTeam: { id, name in
                    if let onOpenTeam { onOpenTeam(id, name) } else { overlay = .entity(EntityTarget(id: id, name: name, kind: "team")) }
                },
                onSelectCompetition: { id, name in
                    if let onOpenCompetition { onOpenCompetition(id, name) } else { overlay = .entity(EntityTarget(id: id, name: name, kind: "competition")) }
                },
                onSelectPlayer: { overlay = .player($0) }
            )
        }
    }
}

/// A régi modalis megjelenítés: mostantól csak vékony burkoló, hogy a
/// tartalom és a sheet/bezárás viselkedése ne ágazzon kétfelé.
struct MatchDetailSheet: View {
    let matchId: UUID
    var isPresentedInChain = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MatchDetailPane(
            matchId: matchId,
            isPresentedInChain: isPresentedInChain,
            onClose: { dismiss() }
        )
        .frame(minWidth: 720, minHeight: 620)
        .background(AppTheme.background)
    }
}
