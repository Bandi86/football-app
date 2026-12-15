import SwiftUI
import FootballAppCore

/// Közös üres állapot: minden nézet ugyanazt a tokent és magyar szöveget
/// használja, de a saját tartalmát mondja (S283).
struct EmptyStateView: View {
    var state: ListEmptyState = .matchesForDay

    var body: some View {
        VStack(spacing: AppTheme.Spacing.s) {
            Image(systemName: state.symbol)
                .font(.largeTitle)
                .foregroundStyle(AppTheme.tertiaryText)
            Text(state.title)
                .font(.appText(13, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText)
            Text(state.detail)
                .font(.appText(11))
                .foregroundStyle(AppTheme.tertiaryText)
                .multilineTextAlignment(.center)
        }
        .padding(AppTheme.Spacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(state.title) \(state.detail)")
        .accessibilityIdentifier(state.accessibilityIdentifier)
    }
}
