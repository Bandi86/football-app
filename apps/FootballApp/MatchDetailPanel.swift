import SwiftUI

/// A jobb oldali inspector navigációs célpontja (meccs → csapat/verseny → ...).
/// Ugyanaz a panel marad, csak a tartalom vált — nincs modális sheet-ugrálás.
enum InspectorRoute: Equatable {
    case match(UUID)
    case team(UUID, String)
    case competition(UUID, String)

    var title: String {
        switch self {
        case .match: return "Meccs"
        case .team(_, let name): return name
        case .competition(_, let name): return name
        }
    }

    var symbol: String {
        switch self {
        case .match: return "sportscourt"
        case .team: return "shield"
        case .competition: return "trophy"
        }
    }
}

/// A főoldal jobb oldali, beágyazott inspector panelje.
///
/// A bal oldali listán kattintva meccs nyílik; a meccs-részletező csapat-,
/// verseny- és meccs-linkjei nem sheetet nyitnak, hanem ezen a panelen
/// belül navigálnak (vissza gombbal és útvonallal). Így a bal lista és a
/// kontextus is megmarad, ahogy egy profi adatböngészőben.
struct MatchDetailPanel: View {
    let matchID: UUID?
    let onClose: () -> Void

    @State private var stack: [InspectorRoute] = []

    private var current: InspectorRoute? {
        if let last = stack.last { return last }
        return matchID.map { .match($0) }
    }

    var body: some View {
        Group {
            if let current {
                VStack(spacing: 0) {
                    if shouldShowBar(for: current) {
                        inspectorBar(current)
                        Rectangle().fill(AppTheme.hairline).frame(height: 1)
                    }
                    routeContent(current)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                emptySelection
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(AppTheme.surface.opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(AppTheme.hairline)
                .allowsHitTesting(false)
        )
        .clipped()
        .onAppear { sync(with: matchID) }
        .onChange(of: matchID) { _, newValue in sync(with: newValue) }
    }

    private func shouldShowBar(for route: InspectorRoute) -> Bool {
        if stack.count > 1 { return true }
        if case .match = route { return false }
        return true
    }

    private func sync(with id: UUID?) {
        guard let id else { stack = []; return }
        let root = InspectorRoute.match(id)
        if stack.first != root { stack = [root] }
    }

    private func push(_ route: InspectorRoute) {
        if stack.isEmpty { if let matchID { stack = [.match(matchID)] } }
        guard stack.last != route else { return }
        stack.append(route)
    }

    private func back() {
        if stack.count > 1 { stack.removeLast() }
    }

    @ViewBuilder
    private func inspectorBar(_ route: InspectorRoute) -> some View {
        HStack(spacing: 10) {
            if stack.count > 1 {
                Button { back() } label: {
                    Label("Vissza", systemImage: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("[", modifiers: .command)
                .help("Vissza az előző nézetre (⌘[)")
                .accessibilityIdentifier("home.inspector.back")
            }
            HStack(spacing: 6) {
                Image(systemName: route.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                Text(route.title)
                    .font(.appLabel(10))
                    .tracking(1.2)
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Útvonal: \(stack.map(\.title).joined(separator: " / "))")
            .accessibilityIdentifier("home.inspector.route")
            Spacer()
            Button("Bezárás", action: onClose)
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("home.inspector.close")
        }
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.vertical, 10)
        .background(AppTheme.surface.opacity(0.6))
    }

    @ViewBuilder
    private func routeContent(_ route: InspectorRoute) -> some View {
        switch route {
        case .match(let id):
            MatchDetailPane(
                matchId: id,
                onClose: onClose,
                headerTitle: "Meccs részletei",
                contentMaxWidth: nil,
                onOpenTeam: { id, name in push(.team(id, name)) },
                onOpenCompetition: { id, name in push(.competition(id, name)) },
                onOpenMatch: { id in push(.match(id)) }
            )
        case .team(let id, let name):
            TeamSheet(
                teamId: id,
                name: name,
                embedded: true,
                onOpenMatch: { id in push(.match(id)) }
            )
            .accessibilityIdentifier("home.inspector.team")
        case .competition(let id, let name):
            CompetitionSheet(
                competitionId: id,
                name: name,
                date: Date(),
                embedded: true,
                onOpenMatch: { id in push(.match(id)) },
                onOpenTeam: { id, name in push(.team(id, name)) }
            )
            .accessibilityIdentifier("home.inspector.competition")
        }
    }

    private var emptySelection: some View {
        VStack(spacing: 14) {
            Image(systemName: "sportscourt")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(AppTheme.tertiaryText)
            Text("Válassz meccset")
                .font(.appLabel(13))
                .foregroundStyle(AppTheme.secondaryText)
            Text("A bal oldali listán kattints egy meccsre.\nA részletezőből a csapatokra és versenyekre is ugorhatsz.")
                .font(.appText(11))
                .foregroundStyle(AppTheme.tertiaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Nincs kijelölt meccs. Válassz egy meccset a bal oldali listán.")
        .accessibilityIdentifier("home.detail.empty")
    }
}
