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
                        let decision = KittiBotDecision(notes: day.decisionNotes)
                        kpiRow(day)
                        decisionPanel(decision)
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
                            slipCard(item, index: slipIndex, decision: decision)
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
        .background(AppTheme.background)
        .accessibilityIdentifier("kittibot.view")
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

    // MARK: - Döntési átláthatóság

    private func decisionPanel(_ decision: KittiBotDecision) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "brain.head.profile")
                    .foregroundStyle(AppTheme.accent)
                Text("Miért így döntött?")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text(decision.activeBranch.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityIdentifier("kittibot.decision.branch")
            }
            Text(decision.branchExplanation)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("kittibot.decision.explanation")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                factTile("Portfólió", decision.portfolio.map { money($0) } ?? "–")
                factTile("Utolsó P/L", decision.lastProfit.map { signedMoney($0) } ?? "–")
                factTile("Drawdown", decision.drawdown.map { percent($0) } ?? "–")
                factTile("Tét-szorzó", decision.stakeMultiplier.map { "×\(KittiBotPresentation.num($0, digits: 2))" } ?? "–")
                factTile("Max szelvény", decision.maxSlips.map { "\($0)" } ?? "–")
                factTile("Jelölt meccs", decision.candidates.map { "\($0)" } ?? "–")
                if let model = decision.modelBrier {
                    factTile("Modell Brier", KittiBotPresentation.num(model, digits: 3))
                }
                if let market = decision.marketBrier {
                    factTile("Piaci Brier", KittiBotPresentation.num(market, digits: 3))
                }
            }
        }
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(AppTheme.accent.opacity(0.35), lineWidth: 1))
        .accessibilityIdentifier("kittibot.decision")
    }

    private func factTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9)).foregroundStyle(AppTheme.secondaryText)
            Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(AppTheme.primaryText).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    // MARK: - Szelvények

    @ViewBuilder
    private func slipCard(_ item: KittiBotSlipWithSettlementDTO, index: Int, decision: KittiBotDecision) -> some View {
        let settled = item.status == "settled"
        let statusTint = settled ? AppTheme.liveGreen : AppTheme.accent
        let slip = item.slip
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("SZELVÉNY \(index + 1)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(AppTheme.tertiaryText)
                Text(slip.theme.capitalized)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                if slip.kind == "experiment" {
                    Text("KÍSÉRLET")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(AppTheme.warning)
                }
                Spacer()
                Text(settled ? "LEZÁRT" : "NYITOTT")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(statusTint.opacity(0.16), in: Capsule())
                    .foregroundStyle(statusTint)
                    .accessibilityIdentifier("kittibot.slip.status.\(index)")
            }
            .accessibilityIdentifier("kittibot.slip.\(index)")

            HStack(spacing: 6) {
                metricTile("KOMBINÁLT ODDS", KittiBotPresentation.num(slip.combinedOdds), "\(index).odds")
                metricTile("TÉT", money(slip.stake), "\(index).stake")
                metricTile("KIFIZETÉS", money(item.payout), "\(index).payout")
                metricTile("ESÉLY", KittiBotPresentation.percent(slip.combinedProbability), "\(index).prob")
            }

            ForEach(Array(slip.legs.enumerated()), id: \.element.matchId) { legIndex, leg in
                legCard(leg, slipIndex: index, legIndex: legIndex,
                        settlement: settlement(for: leg, in: item))
            }

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 6) {
                    // A 2026-12-01.1 szabálynál a core már maga számolja az
                    // 5%-os minimumt, a régi minStake paraméter megszűnt.
                    ForEach(Array(KittiBotPresentation.stakeSteps(
                        slip: slip, decision: decision
                    ).enumerated()), id: \.offset) { stepIndex, step in
                        HStack(spacing: 8) {
                            Text("\(stepIndex + 1)")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(AppTheme.tertiaryText)
                                .frame(width: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(step.label).font(.system(size: 10)).foregroundStyle(AppTheme.secondaryText)
                                if let detail = step.detail {
                                    Text(detail).font(.system(size: 9)).foregroundStyle(AppTheme.tertiaryText)
                                }
                            }
                            Spacer()
                            Text(step.value)
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(step.label == "Végeredmény" ? AppTheme.accent : AppTheme.primaryText)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("kittibot.stake.step.\(index).\(stepIndex)")
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "function")
                    Text("Tét számítása: \(money(slip.stake)) → miért?")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(AppTheme.primaryText)
            }
            .accessibilityIdentifier("kittibot.slip.stake.\(index)")

            if !slip.experimentReason.isEmpty {
                Text(slip.experimentReason)
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.warning)
                    .accessibilityIdentifier("kittibot.experiment.\(index)")
            }

            HStack {
                Text("Tényleges odds: \(item.effectiveOdds.map { KittiBotPresentation.num($0) } ?? "–")")
                Spacer()
                Text("\(slip.legs.count) láb")
            }
            .font(.system(size: 10))
            .foregroundStyle(AppTheme.tertiaryText)
            .accessibilityIdentifier("kittibot.payout.\(index)")
        }
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(statusTint.opacity(settled ? 0.35 : 0.7), lineWidth: 1)
        )
    }

    private func metricTile(_ label: String, _ value: String, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 8)).foregroundStyle(AppTheme.tertiaryText).lineLimit(1)
            Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(AppTheme.primaryText).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier("kittibot.slip.\(id)")
    }

    /// A láb rendezési eredménye; a keresést külön metódusba tettük, hogy a
    /// Swift típus-ellenőrzője ne a ViewBuilder closure-ban küzdjön vele.
    private func settlement(for leg: KittiBotLegDTO,
                            in item: KittiBotSlipWithSettlementDTO) -> KittiBotSettlementLegDTO? {
        item.legs.first {
            $0.matchId == leg.matchId && $0.market == leg.market && $0.outcome == leg.outcome
        }
    }

    @ViewBuilder
    private func legCard(_ leg: KittiBotLegDTO, slipIndex: Int, legIndex: Int,
                         settlement: KittiBotSettlementLegDTO?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: leg.market.lowercased().contains("ou") ? "arrow.up.arrow.down" : "target")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.accent)
                Text("\(leg.home) – \(leg.away)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("@\(KittiBotPresentation.num(leg.odds))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
            }
            HStack(spacing: 6) {
                Text(KittiBotPresentation.marketLabel(leg))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                Spacer()
                Text(KittiBotPresentation.selectionSummary(leg))
                    .font(.system(size: 9))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            edgeBar(leg.edge)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(KittiBotPresentation.selectionFacts(leg.reason).enumerated()), id: \.offset) { factIndex, fact in
                        HStack {
                            Text(fact.label).font(.system(size: 10)).foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text(fact.value).font(.system(size: 10, weight: .medium)).monospacedDigit()
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("kittibot.fact.\(slipIndex).\(legIndex).\(factIndex)")
                    }
                    if let url = URL(string: leg.sourceUrl) {
                        Link("Forrás megnyitása", destination: url)
                            .font(.system(size: 10))
                            .accessibilityIdentifier("kittibot.leg.source.\(slipIndex).\(legIndex)")
                    }
                    Text(leg.reason)
                        .font(.system(size: 9))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .accessibilityIdentifier("kittibot.leg.reason.\(slipIndex).\(legIndex)")
                }
                .padding(.top, 4)
            } label: {
                Text("Miért erre a piacra?")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .accessibilityIdentifier("kittibot.leg.why.\(slipIndex).\(legIndex)")
            if let settlement {
                HStack(spacing: 6) {
                    Image(systemName: settlement.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(settlement.correct ? AppTheme.liveGreen : AppTheme.warning)
                    Text(settlement.resultKind == "void" ? "érvénytelen"
                         : (settlement.correct ? "talált" : "nem talált"))
                        .font(.system(size: 10, weight: .semibold))
                    Text(settlement.explanation)
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                }
                .accessibilityIdentifier("kittibot.leg.result.\(slipIndex).\(legIndex)")
            }
        }
        .padding(9)
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kittibot.leg.\(slipIndex).\(legIndex)")
    }

    private func edgeBar(_ edge: Double) -> some View {
        let strength = min(max(edge, 0) / 0.50, 1)
        let tint = edge >= 0 ? AppTheme.liveGreen : AppTheme.warning
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(AppTheme.surface).frame(height: 5)
                Capsule().fill(tint)
                    .frame(width: max(4, geo.size.width * strength), height: 5)
            }
        }
        .frame(height: 5)
        .accessibilityLabel("Érték: \(KittiBotPresentation.percent(edge))")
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
        KittiBotPresentation.money(value)
    }

    private func signedMoney(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + KittiBotPresentation.money(abs(value))
    }

    private func percent(_ value: Double) -> String {
        KittiBotPresentation.percent(value)
    }

    private func format(_ value: Double) -> String {
        KittiBotPresentation.num(value)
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
