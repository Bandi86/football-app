import SwiftUI
import FootballAppCore

/// S240: a rögzített predikciók utólagos ellenőrzése egy helyen. A research
/// és a shadow modell külön sorban, saját forrásjelzéssel — a találat nem
/// színnel, hanem szöveggel is megjelenik.
struct PredictionValidationBlock: View {
    // S267: a sor oszlopai. A régi fix 110+160+80+80 = 430 pt a hézagokkal
    // 462 pt, az „EREDMÉNY" oszloppal 518 pt volt — a legszűkebb panel
    // 406 pt-os belső terébe nem fért bele, a jobb oldali oszlopok kilógtak.
    // A mutató- és az eredmény-oszlop most rugalmas (minimum + maxWidth),
    // a forrás- és a két érték-oszlop fix, de keskenyebb.
    static let sourceColumnWidth: CGFloat = 88
    static let metricColumnMinWidth: CGFloat = 90
    static let valueColumnWidth: CGFloat = 56
    static let columnSpacing: CGFloat = 8
    static let verdictMinWidth: CGFloat = 52

    /// A sor elvi minimuma: 88 + 90 + 56 + 56 + 52 + 4 rés = 374 pt, ami a
    /// legszűkebb panel 406 pt-jába 32 pt ráhagyással belefér.
    static var minimumWidth: CGFloat {
        sourceColumnWidth + metricColumnMinWidth + 2 * valueColumnWidth
            + verdictMinWidth + 4 * columnSpacing
    }

    let research: MatchPrediction?
    let shadow: ShadowPrediction?
    let detail: MatchDetail
    let accessibilityPrefix: String

    private var checks: [PredictionCheck] {
        PredictionValidation.checks(
            research: research,
            shadow: shadow,
            homeGoals: detail.homeFt.map { Int($0) },
            awayGoals: detail.awayFt.map { Int($0) }
        )
    }

    var body: some View {
        DetailSectionCard(
            title: "Predikciók utólag",
            symbol: "checkmark.seal",
            note: "Csak lezárt meccsnél · nem fogadási tanács",
            accessibilityID: "\(accessibilityPrefix).block.validation"
        ) {
            if checks.isEmpty {
                Text("Nincs rögzített predikció vagy végeredmény az ellenőrzéshez.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                HStack(spacing: Self.columnSpacing) {
                    Text("FORRÁS").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: Self.sourceColumnWidth, alignment: .leading)
                    Text("MUTATÓ").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(minWidth: Self.metricColumnMinWidth, maxWidth: .infinity,
                               alignment: .leading)
                    Text("JELZETT").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: Self.valueColumnWidth, alignment: .trailing)
                    Text("TÉNY").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: Self.valueColumnWidth, alignment: .trailing)
                    Text("EREDMÉNY").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                // A címke nem egyedi (a research és a shadow modell is adhat
                // "1X2 favorit" sort), ezért a pozíció az azonosító.
                ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                    HStack(spacing: Self.columnSpacing) {
                        Text(check.source)
                            .font(.appLabel(10))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: Self.sourceColumnWidth, alignment: .leading)
                            .lineLimit(1)
                        Text(check.label)
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(minWidth: Self.metricColumnMinWidth, maxWidth: .infinity,
                                   alignment: .leading)
                            .lineLimit(1)
                        Text(check.predicted)
                            .font(.appText(12).monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(width: Self.valueColumnWidth, alignment: .trailing)
                        Text(check.actual)
                            .font(.appText(13, weight: .bold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(width: Self.valueColumnWidth, alignment: .trailing)
                        Text(check.verdict)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(check.verdict == "talált" || check.verdict == "pontos"
                                             ? AppTheme.liveGreen : AppTheme.warning)
                            .frame(minWidth: Self.verdictMinWidth, maxWidth: .infinity,
                                   alignment: .trailing)
                    }
                    .padding(.vertical, 5)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("(check.source), (check.label): jelzett (check.predicted), tény (check.actual), (check.verdict)")
                    .accessibilityIdentifier("(accessibilityPrefix).validation.row")
                }
                if let note = checks.first(where: { $0.note != nil })?.note {
                    Text(note)
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
    }
}
