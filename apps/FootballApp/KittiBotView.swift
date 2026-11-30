import SwiftUI
import FootballAppCore

/// Kitti Bot irányítópult: napi szelvények, KPI-k, portfólió-görbe,
/// téma-statisztika és kockázati szabályok — mind a futó `footballd` API
/// valós válaszából. A szerver `NaiveDate` formátumát a kliens nem módosítja.
struct KittiBotView: View {
    @State private var selectedDate = Calendar.current.startOfDay(for: Date())
    @State private var day: KittiBotDayDTO?
    @State private var stats: [KittiBotThemeStatDTO] = []
    @State private var rules: KittiBotRulesDTO?
    @State private var overlaps: [KittiBotThemeOverlapDTO] = []
    @State private var isLoading = true
    @State private var message = ""
    @State private var rulesExpanded = true

    private static let displayDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "yyyy. MMMM d., EEEE"
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading {
                        ProgressView("Kitti Bot adatok betöltése…")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 30)
                            .accessibilityIdentifier("kittibot.loading")
                    }

                    if !message.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(message)
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.warning)
                                .accessibilityIdentifier("kittibot.error")
                            Button {
                                Task { await load() }
                            } label: {
                                Text("Újratöltés")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(AppTheme.accent)
                            .accessibilityLabel("Kitti Bot adatok újrapróbálása")
                            .accessibilityIdentifier("kittibot.retry")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    }

                    if let day {
                        kpiRow(day)
                        sparkline(day.ledger)
                        rulesPanel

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
                            SectionHeader(title: "Portfólió napló")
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
                    } else if !isLoading && message.isEmpty {
                        Text("Nincs megjeleníthető Kitti Bot adat.")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.secondaryText)
                            .accessibilityIdentifier("kittibot.empty")
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(AppTheme.background.accessibilityIdentifier("kittibot.view"))
        .task(id: selectedDate) { await load() }
    }

    // MARK: - Fejléc és dátumnavigáció

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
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

            HStack(spacing: 8) {
                Button { shift(days: -1) } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)
                .accessibilityLabel("Előző nap")
                .accessibilityIdentifier("kittibot.date.prev")

                Text(Self.displayDate.string(from: selectedDate))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("kittibot.date")

                Button { shift(days: 1) } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)
                .accessibilityLabel("Következő nap")
                .accessibilityIdentifier("kittibot.date.next")

                Button {
                    selectedDate = Calendar.current.startOfDay(for: Date())
                } label: {
                    Text("Mai")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)
                .accessibilityLabel("Mai nap")
                .accessibilityIdentifier("kittibot.date.today")
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func shift(days: Int) {
        selectedDate = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) ?? selectedDate
    }

    // MARK: - KPI-k

    private func kpiRow(_ day: KittiBotDayDTO) -> some View {
        let wins = stats.reduce(0) { $0 + $1.wins }
        let profit = stats.reduce(0.0) { $0 + $1.profit }
        let profitTint = profit >= 0 ? AppTheme.liveGreen : AppTheme.warning
        let plTint = day.dayProfit > 0 ? AppTheme.liveGreen
            : (day.dayProfit < 0 ? AppTheme.warning : AppTheme.secondaryText)
        return HStack(spacing: 8) {
            kpiCard(value: money(day.portfolio), label: "Portfólió", tint: AppTheme.primaryText,
                    identifier: "kittibot.kpi.portfolio")
            kpiCard(value: signedMoney(day.dayProfit), label: "Napi P/L", tint: plTint,
                    identifier: "kittibot.kpi.dayProfit")
            kpiCard(value: percent(day.drawdown), label: "Drawdown", tint: AppTheme.secondaryText,
                    identifier: "kittibot.kpi.drawdown")
            kpiCard(value: "\(wins)", label: "Nyert szelvény", tint: AppTheme.accent,
                    identifier: "kittibot.kpi.wins")
            kpiCard(value: signedMoney(profit), label: "Összes profit", tint: profitTint,
                    identifier: "kittibot.kpi.profit")
        }
    }

    private func kpiCard(value: String, label: String, tint: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .lineLimit(1)
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier(identifier)
    }

    /// Önálló `Path` sparkline a ledger napi záróértékeiből — külső függőség
    /// és hálózat nélkül. A ledger a szervertől fordított időrendben jön.
    @ViewBuilder
    private func sparkline(_ ledger: [KittiBotLedgerDTO]) -> some View {
        let points = ledger.sorted { $0.date < $1.date }.map(\.closing)
        SectionHeader(title: "Portfólió görbe")
        if points.count < 2 {
            Text("Még nincs elég adat")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.secondaryText)
                .padding(.vertical, 12)
                .accessibilityIdentifier("kittibot.sparkline.empty")
        } else {
            GeometryReader { geo in
                let lowest = points.min() ?? 0
                let highest = points.max() ?? lowest + 1
                let span = highest - lowest
                let x: (Int) -> CGFloat = { index in
                    geo.size.width * CGFloat(index) / CGFloat(points.count - 1)
                }
                let y: (Double) -> CGFloat = { value in
                    let ratio = span > 0 ? (value - lowest) / span : 0.5
                    return geo.size.height - CGFloat(ratio) * geo.size.height
                }
                Path { path in
                    path.move(to: CGPoint(x: x(0), y: y(points[0])))
                    for index in 1..<points.count {
                        path.addLine(to: CGPoint(x: x(index), y: y(points[index])))
                    }
                }
                .stroke(AppTheme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            .frame(height: 80)
            .padding(8)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityIdentifier("kittibot.sparkline")
            .accessibilityLabel("Portfólió görbe, \(points.count) adatpont, \(money(points[0])) és \(money(points[points.count - 1])) között")
        }
    }

    // MARK: - Szabályok

    private var rulesPanel: some View {
        DisclosureGroup(isExpanded: $rulesExpanded) {
            VStack(alignment: .leading, spacing: 6) {
                ruleRow("rule_version", rules?.ruleVersion ?? "–", "Szabályverzió")
                ruleRow("kelly_fraction", rules.map { percent($0.kellyFraction) } ?? "–", "Kelly tört")
                ruleRow("min_stake", rules.map { money($0.minStake) } ?? "–", "Min. tét")
                ruleRow("max_stake_pct", rules.map { percent($0.maxStakePct) } ?? "–", "Max. tét arány")
                ruleRow("min_combined_odds", rules.map { format($0.minCombinedOdds) } ?? "–", "Min. odds")
                ruleRow("max_combined_odds", rules.map { format($0.maxCombinedOdds) } ?? "–", "Max. odds")
                ruleRow("start_portfolio", rules.map { money($0.startPortfolio) } ?? "–", "Induló portfólió")
            }
            .padding(.top, 6)
        } label: {
            Text("Kockázati szabályok")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
        }
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityIdentifier("kittibot.rules.panel")
    }

    private func ruleRow(_ key: String, _ value: String, _ label: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(AppTheme.primaryText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier("kittibot.rules.\(key)")
    }

    // MARK: - Szelvények

    @ViewBuilder
    private func slipCard(_ item: KittiBotSlipWithSettlementDTO, index: Int) -> some View {
        let settled = item.status == "settled"
        let statusTint = settled ? AppTheme.liveGreen : AppTheme.accent
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Szelvény \(index + 1)\(item.slip.kind == "experiment" ? " · kísérleti" : "") · \(item.slip.theme)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text(settled ? "LEZÁRT" : "NYITOTT")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(statusTint.opacity(0.16), in: Capsule())
                    .foregroundStyle(statusTint)
                    .accessibilityIdentifier("kittibot.slip.status.\(index)")
            }
            .accessibilityIdentifier("kittibot.slip.\(index)")

            Text("odds \(format(item.slip.combinedOdds)) · tét \(money(item.slip.stake)) · odds \(item.status)")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.secondaryText)

            if !item.slip.experimentReason.isEmpty {
                Text(item.slip.experimentReason)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("kittibot.experiment.\(index)")
            }

            ForEach(Array(item.slip.legs.enumerated()), id: \.element.matchId) { legIndex, leg in
                let legResult = item.legs.first {
                    $0.matchId == leg.matchId && $0.market == leg.market && $0.outcome == leg.outcome
                }
                let mark = legResult.map { $0.correct ? "✓" : "✗" } ?? "·"
                let voidNote = legResult?.resultKind == "void" ? " (érvénytelen)" : ""
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("\(leg.home) – \(leg.away)")
                        Spacer()
                        Text("\(leg.market)/\(leg.outcome) @\(format(leg.odds))")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(leg.home) – \(leg.away), \(leg.market)/\(leg.outcome), odds \(format(leg.odds))")
                    .accessibilityIdentifier("kittibot.leg.\(index).\(legIndex)")
                    HStack(spacing: 6) {
                        Text("p=\(percent(leg.modelProbability)) · edge=\(percent(leg.edge))")
                        if let url = URL(string: leg.sourceUrl) {
                            Link("Forrás megnyitása", destination: url)
                                .font(.system(size: 10))
                                .accessibilityLabel("Forrás megnyitása: \(leg.sourceUrl)")
                                .accessibilityIdentifier("kittibot.leg.source.\(index).\(legIndex)")
                        }
                    }
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.secondaryText)
                    Text(leg.reason)
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .accessibilityIdentifier("kittibot.leg.reason.\(index).\(legIndex)")
                    if let legResult {
                        Text("\(mark)\(voidNote) \(legResult.explanation)")
                            .font(.system(size: 11))
                            .foregroundStyle(legResult.correct ? AppTheme.liveGreen : AppTheme.warning)
                            .accessibilityLabel("Láb eredménye \(mark)\(voidNote): \(legResult.explanation)")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.primaryText)
            }

            HStack {
                Text("Kifizetés: \(money(item.payout))")
                Text("·")
                Text("Tényleges odds: \(item.effectiveOdds.map { format($0) } ?? "–")")
            }
            .font(.system(size: 12))
            .foregroundStyle(AppTheme.secondaryText)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Kifizetés \(money(item.payout)), tényleges odds \(item.effectiveOdds.map { format($0) } ?? "nem elérhető")")
            .accessibilityIdentifier("kittibot.payout.\(index)")
        }
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(statusTint.opacity(settled ? 0.35 : 0.7), lineWidth: 1)
        )
    }

    // MARK: - Adatbetöltés

    private func load() async {
        message = ""
        isLoading = true
        defer { isLoading = false }
        do {
            let info = try RuntimeInfoLoader().load()
            guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
                throw APIError.runtimeMissing
            }
            let service = HTTPKittiBotService(baseURL: baseURL, readToken: info.readToken)
            day = try await service.day(for: selectedDate)

            let monthAgo = Calendar.current.date(byAdding: .day, value: -30, to: selectedDate) ?? selectedDate
            // A másodlagos végpontok hibája nem üríti ki a fő nézetet.
            stats = (try? await service.stats(from: monthAgo, to: selectedDate)) ?? []
            rules = try? await service.rules()
            overlaps = (try? await service.themeOverlap(from: monthAgo, to: selectedDate)) ?? []
        } catch {
            day = nil
            message = "Nem sikerült betölteni a Kitti Bot adatokat: \(error.localizedDescription)"
        }
    }

    // MARK: - Formátumok

    private func money(_ value: Double) -> String {
        String(format: "%.0f", value)
    }

    private func signedMoney(_ value: Double) -> String {
        String(format: value >= 0 ? "+%.0f" : "−%.0f", abs(value))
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
