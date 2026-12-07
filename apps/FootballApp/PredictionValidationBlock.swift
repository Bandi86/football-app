import SwiftUI
import FootballAppCore

/// S240: a rögzített predikciók utólagos ellenőrzése egy helyen. A research
/// és a shadow modell külön sorban, saját forrásjelzéssel — a találat nem
/// színnel, hanem szöveggel is megjelenik.
struct PredictionValidationBlock: View {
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
                HStack(spacing: 8) {
                    Text("FORRÁS").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 110, alignment: .leading)
                    Text("MUTATÓ").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 160, alignment: .leading)
                    Text("JELZETT").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 80, alignment: .trailing)
                    Text("TÉNY").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(width: 80, alignment: .trailing)
                    Text("EREDMÉNY").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                // A címke nem egyedi (a research és a shadow modell is adhat
                // "1X2 favorit" sort), ezért a pozíció az azonosító.
                ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                    HStack(spacing: 8) {
                        Text(check.source)
                            .font(.appLabel(10))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 110, alignment: .leading)
                        Text(check.label)
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 160, alignment: .leading)
                            .lineLimit(1)
                        Text(check.predicted)
                            .font(.appText(12).monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 80, alignment: .trailing)
                        Text(check.actual)
                            .font(.appText(13, weight: .bold).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(width: 80, alignment: .trailing)
                        Text(check.verdict)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(check.verdict == "talált" || check.verdict == "pontos"
                                             ? AppTheme.liveGreen : AppTheme.warning)
                            .frame(maxWidth: .infinity, alignment: .trailing)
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
