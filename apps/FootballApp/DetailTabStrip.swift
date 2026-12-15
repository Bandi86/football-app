import SwiftUI
import FootballAppCore

/// Részletező nézetek közös fül-sávja (S284): vízszintesen görgethető chipek,
/// opcionális ikonnal és darabszámmal. A kiválasztás jelentését a szülő dönti
/// el (a Meccs-központban görgetés, a Verseny-adatlapon tartalomváltás), a
/// megjelenés és az akadálymentesítés viszont mindenhol ugyanaz.
struct DetailTabStrip: View {
    let items: [DetailTabItem]
    let selectedID: String?
    let containerIdentifier: String
    let containerLabel: String
    /// Az egyes fülek AX-azonosítója; a meglévő nézetek megtarthatják saját
    /// sémájukat (pl. match.detail.section.overview).
    let identifier: (DetailTabItem) -> String
    let onSelect: (DetailTabItem) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.s) {
                ForEach(items) { item in
                    chip(item)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppTheme.Spacing.xl)
            .frame(minWidth: .infinity)
        }
        .padding(.vertical, 10)
        .background(AppTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(containerLabel)
        .accessibilityIdentifier(containerIdentifier)
    }

    private func chip(_ item: DetailTabItem) -> some View {
        let active = selectedID == item.id
        return Button {
            onSelect(item)
        } label: {
            HStack(spacing: 5) {
                if let symbol = item.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
                Text(item.title)
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.primaryText)
                if let countText = item.countText {
                    Text(countText)
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(
                active ? AppTheme.accent.opacity(0.18) : AppTheme.surface,
                in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
                    .stroke(active ? AppTheme.accent.opacity(0.5) : .clear, lineWidth: 1)
            }
            .opacity(item.isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled)
        .accessibilityIdentifier(identifier(item))
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
