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
                ForEach(checks, id: \.label) { check in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(check.source)
                                .font(.appLabel(9))
                                .foregroundStyle(AppTheme.accent)
                            Text(check.label)
                                .font(.appLabel(10))
                                .foregroundStyle(AppTheme.secondaryText)
                            Spacer(minLength: 4)
                            Text(check.verdict)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(check.verdict == "talált" || check.verdict == "pontos"
                                                 ? AppTheme.liveGreen : AppTheme.warning)
                        }
                        HStack(spacing: 8) {
                            Text("jelzett: \(check.predicted)")
                                .font(.appText(11))
                                .foregroundStyle(AppTheme.secondaryText)
                            Text("→")
                                .font(.appLabel(10))
                                .foregroundStyle(AppTheme.accent)
                            Text("tény: \(check.actual)")
                                .font(.appText(11, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                            Spacer()
                        }
                        if let note = check.note {
                            Text(note)
                                .font(.appLabel(9))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                    }
                    .padding(10)
                    .background(AppTheme.surface,
                                in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip,
                                                     style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(check.source), \(check.label): jelzett \(check.predicted), tény \(check.actual), \(check.verdict)")
                    .accessibilityIdentifier("\(accessibilityPrefix).validation.row")
                }
            }
        }
    }
}
