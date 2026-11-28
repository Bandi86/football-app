import SwiftUI
import FootballAppCore

/// Kitti Bot lap: a napi szelvények, a Kelly-tét, a validáció és a tanulási
/// napló — mind a futó `footballd` API valós válaszából.
struct KittiBotView: View {
    @State private var day: KittiBotDayDTO?
    @State private var overlaps: [KittiBotThemeOverlapDTO] = []
    @State private var message = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Kitti Bot")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .accessibilityIdentifier("kittibot.title")
                    Text(day.map { "Portfólió \(money($0.portfolio)) · napi \(money($0.dayProfit)) · drawdown \(percent($0.drawdown))" } ?? "Nincs adat")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier("kittibot.portfolio")
                }
                Spacer()
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Újratöltés")
                .accessibilityLabel("Kitti Bot újratöltés")
                .accessibilityIdentifier("kittibot.reload")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !message.isEmpty {
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.warning)
                            .accessibilityIdentifier("kittibot.error")
                    }
                    if let day {
                        Text("Szabály: \(day.ruleVersion) · státusz: \(day.status)")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.secondaryText)
                            .accessibilityIdentifier("kittibot.rule")

                        if day.slips.isEmpty {
                            Text("Ezen a napon nincs szelvény.")
                                .font(.system(size: 13))
                                .foregroundStyle(AppTheme.secondaryText)
                                .accessibilityIdentifier("kittibot.empty")
                        }
                        ForEach(Array(day.slips.enumerated()), id: \.element.slipId) { slipIndex, item in
                            slipCard(item, index: slipIndex)
                        }
                        if !day.lessons.isEmpty {
                            SectionHeader(title: "Tanulási napló")
                            ForEach(Array(day.lessons.enumerated()), id: \.element.finding) { index, lesson in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(lesson.scope): \(lesson.finding)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AppTheme.primaryText)
                                    Text(lesson.nextAction)
                                        .font(.system(size: 11))
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                                .accessibilityIdentifier("kittibot.lesson.\(index)")
                            }
                        }
                        if !overlaps.isEmpty {
                            SectionHeader(title: "Téma-átfedés")
                            ForEach(Array(overlaps.prefix(6).enumerated()), id: \.element.first) { index, item in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(AppTheme.accent.opacity(0.45))
                                        .frame(width: 10, height: 10)
                                    Text("\(item.first) ∩ \(item.second)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(AppTheme.primaryText)
                                    Spacer()
                                    Text("\(item.days) nap")
                                        .font(.system(size: 11))
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                                .accessibilityIdentifier("kittibot.overlap.\(index)")
                            }
                        }
                        if !day.ledger.isEmpty {
                            SectionHeader(title: "Portfólió")
                            ForEach(day.ledger, id: \.date) { row in
                                HStack {
                                    Text(row.date)
                                    Spacer()
                                    Text("\(money(row.opening)) → \(money(row.closing))")
                                }
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.secondaryText)
                                .accessibilityIdentifier("kittibot.ledger.\(row.date)")
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(AppTheme.background)
        .accessibilityIdentifier("kittibot.view")
        .task { await load() }
    }

    @ViewBuilder
    private func slipCard(_ item: KittiBotSlipWithSettlementDTO, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Szelvény \(index + 1)\(item.slip.kind == "experiment" ? " · kísérleti" : "") · \(item.slip.theme)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text("odds \(format(item.slip.combinedOdds)) · tét \(money(item.slip.stake)) · \(item.status)")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .accessibilityIdentifier("kittibot.slip.\(index)")

            if !item.slip.experimentReason.isEmpty {
                Text(item.slip.experimentReason)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("kittibot.experiment.\(index)")
            }

            ForEach(Array(item.slip.legs.enumerated()), id: \.element.matchId) { legIndex, leg in
                let settled = item.legs.first { $0.matchId == leg.matchId && $0.market == leg.market && $0.outcome == leg.outcome }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(leg.home) – \(leg.away)")
                        Spacer()
                        Text("\(leg.market)/\(leg.outcome) @\(format(leg.odds))")
                    }
                    Text("p=\(percent(leg.modelProbability)) · edge=\(percent(leg.edge)) · \(leg.sourceUrl)")
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.secondaryText)
                    if let settled {
                        Text("\(settled.resultKind == "void" ? "1.00" : (settled.correct ? "✓" : "✗")) \(settled.explanation)")
                            .font(.system(size: 11))
                            .foregroundStyle(settled.correct ? AppTheme.primaryText : AppTheme.warning)
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.primaryText)
                .accessibilityIdentifier("kittibot.leg.\(index).\(legIndex)")
            }
            if item.status == "settled" {
                Text("Nyeremény: \(money(item.payout)) · tényleges odds \(item.effectiveOdds.map { format($0) } ?? "-")")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("kittibot.payout.\(index)")
            }
        }
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
    }

    private func load() async {
        message = ""
        do {
            let info = try RuntimeInfoLoader().load()
            guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
                throw APIError.runtimeMissing
            }
            let service = HTTPKittiBotService(baseURL: baseURL, readToken: info.readToken)
            day = try await service.day(for: Date())
            let today = Date()
            let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: today) ?? today
            overlaps = (try? await service.themeOverlap(from: monthAgo, to: today)) ?? []
        } catch {
            message = "Nem sikerült betölteni a Kitti Bot adatokat: \(error.localizedDescription)"
        }
    }

    private func money(_ value: Double) -> String {
        String(format: "%.0f", value)
    }

    private func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }

    private func format(_ value: Double) -> String {
        String(format: "%.2f", value)
    }
}

private struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AppTheme.primaryText)
            .padding(.top, 6)
            .accessibilityIdentifier("kittibot.section.\(title)")
    }
}
