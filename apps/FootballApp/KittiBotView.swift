import SwiftUI
import FootballAppCore

/// Kitti Bot irányítópult: napi szelvények, KPI-k, portfólió-görbe,
/// téma-statisztika és kockázati szabályok — mind a futó `footballd` API
/// valós válaszából. A szerver `NaiveDate` formátumát a kliens nem módosítja.
///
/// 2026-12-21 (K4): egységes `AppTheme` nyelv (kártya-sugár, hajszálvonal,
/// display számok), állapot-sáv a döntés okával, szűrő, eredmény-színezés.
struct KittiBotView: View {
    @State private var selectedDate = Calendar.current.startOfDay(for: Date())
    @State private var day: KittiBotDayDTO?
    @State private var stats: [KittiBotThemeStatDTO] = []
    @State private var rules: KittiBotRulesDTO?
    @State private var overlaps: [KittiBotThemeOverlapDTO] = []
    @State private var isLoading = true
    @State private var message = ""
    @State private var rulesExpanded = false
    @State private var slipFilter: SlipFilter = .all

    private enum SlipFilter: String, CaseIterable {
        case all = "Mind"
        case open = "Nyitott"
        case settled = "Lezárt"
    }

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
                LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
                    if isLoading {
                        ProgressView("Kitti Bot adatok betöltése…")
                            .font(.appText(12))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 30)
                            .accessibilityIdentifier("kittibot.loading")
                    }

                    if !message.isEmpty {
                        errorCard
                    }

                    if let day {
                        let decision = KittiBotDecision(notes: day.decisionNotes)
                        statusBanner(day, decision: decision)
                        kpiRow(day)
                        decisionPanel(decision)
                        portfolioCard(day.ledger)
                        slipSection(day, decision: decision)
                        lessonsSection(day)
                        overlapsSection
                        rulesPanel
                        ledgerSection(day)
                        Text("Szabály: \(day.ruleVersion) · státusz: \(day.status)")
                            .font(.appLabel(10))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .accessibilityIdentifier("kittibot.rule")
                    } else if !isLoading && message.isEmpty {
                        emptyState(
                            title: "Nincs megjeleníthető adat",
                            detail: "Erre a napra a Kitti Bot nem generált döntést. Válassz másik napot, vagy frissíts."
                        )
                    }
                }
                .padding(AppTheme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(AppTheme.background)
        .accessibilityIdentifier("kittibot.view")
        .task(id: selectedDate) { await load() }
    }

    // MARK: - Fejléc és dátumnavigáció

    private var header: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kitti Bot")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .accessibilityIdentifier("kittibot.title")
                    Text(day.map {
                        "Portfólió \(money($0.portfolio)) · napi \(signedMoney($0.dayProfit)) · drawdown \(percent($0.drawdown))"
                    } ?? "Nincs adat")
                        .font(.appText(12))
                        .foregroundStyle(AppTheme.secondaryText)
                        .monospacedDigit()
                        .accessibilityIdentifier("kittibot.portfolio")
                }
                Spacer()
                Button {
                    Task { await load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 28, height: 28)
                        .background(AppTheme.surface, in: Circle())
                        .overlay(Circle().strokeBorder(AppTheme.hairline))
                }
                .buttonStyle(.plain)
                .help("Újratöltés")
                .accessibilityLabel("Kitti Bot újratöltés")
                .accessibilityIdentifier("kittibot.reload")
            }

            HStack(spacing: AppTheme.Spacing.s) {
                Button { shift(days: -1) } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)
                .accessibilityLabel("Előző nap")
                .accessibilityIdentifier("kittibot.date.prev")

                Text(Self.displayDate.string(from: selectedDate))
                    .font(.appText(12, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("kittibot.date")

                Button { shift(days: 1) } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.accent)
                .accessibilityLabel("Következő nap")
                .accessibilityIdentifier("kittibot.date.next")

                Button {
                    selectedDate = Calendar.current.startOfDay(for: Date())
                } label: {
                    Text("Mai")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(AppTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(AppTheme.hairline))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mai nap")
                .accessibilityIdentifier("kittibot.date.today")
                Spacer()
            }
        }
        .padding(.horizontal, AppTheme.Spacing.l)
        .padding(.vertical, AppTheme.Spacing.m)
    }

    private func shift(days: Int) {
        selectedDate = Calendar.current.date(byAdding: .day, value: days, to: selectedDate) ?? selectedDate
    }

    // MARK: - Állapot-sáv

    private func statusTint(_ status: String) -> Color {
        switch status {
        case "ready": return AppTheme.accent
        case "no_bet": return AppTheme.info
        case "settled": return (day?.dayProfit ?? 0) >= 0 ? AppTheme.liveGreen : AppTheme.warning
        default: return AppTheme.secondaryText
        }
    }

    private func statusIcon(_ status: String) -> String {
        switch status {
        case "ready": return "checkmark.seal.fill"
        case "no_bet": return "pause.circle.fill"
        case "settled": return "flag.checkered"
        default: return "clock"
        }
    }

    private func statusBanner(_ day: KittiBotDayDTO, decision: KittiBotDecision) -> some View {
        let tint = statusTint(day.status)
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack(spacing: AppTheme.Spacing.s) {
                Image(systemName: statusIcon(day.status))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                Text(KittiBotPresentation.statusTitle(day.status))
                    .font(.appText(14, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text(day.status.uppercased())
                    .font(.appLabel(9))
                    .tracking(1.2)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.14), in: Capsule())
            }
            Text(KittiBotPresentation.statusExplanation(
                status: day.status,
                decision: decision,
                slips: day.slips,
                dayProfit: day.dayProfit
            ))
            .font(.appText(12))
            .foregroundStyle(AppTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("kittibot.status.explanation")

            let facts = decision.rejectionFacts
            if day.status == "no_bet" && !facts.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { index, fact in
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(fact.count)")
                                .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                            Text(fact.label)
                                .font(.appLabel(8))
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(AppTheme.Spacing.s)
                        .background(AppTheme.surfaceSunken, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(fact.label): \(fact.count) jelölt")
                        .accessibilityIdentifier("kittibot.reject.\(index)")
                    }
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false, accent: day.status == "ready")
        .accessibilityIdentifier("kittibot.status")
    }

    // MARK: - KPI-k

    private func kpiRow(_ day: KittiBotDayDTO) -> some View {
        let wins = stats.reduce(0) { $0 + $1.wins }
        let profit = stats.reduce(0.0) { $0 + $1.profit }
        let profitTint = profit >= 0 ? AppTheme.liveGreen : AppTheme.warning
        let plTint = day.dayProfit > 0 ? AppTheme.liveGreen
            : (day.dayProfit < 0 ? AppTheme.warning : AppTheme.secondaryText)
        return HStack(spacing: AppTheme.Spacing.s) {
            kpiCard(value: money(day.portfolio), label: "Portfólió", tint: AppTheme.primaryText,
                    identifier: "kittibot.kpi.portfolio", emphasized: true)
            kpiCard(value: signedMoney(day.dayProfit), label: "Napi P/L", tint: plTint,
                    identifier: "kittibot.kpi.dayProfit")
            kpiCard(value: percent(day.drawdown), label: "Drawdown",
                    tint: day.drawdown >= 0.20 ? AppTheme.warning : AppTheme.secondaryText,
                    identifier: "kittibot.kpi.drawdown")
            kpiCard(value: "\(wins)", label: "Nyert szelvény", tint: AppTheme.liveGreen,
                    identifier: "kittibot.kpi.wins")
            kpiCard(value: signedMoney(profit), label: "30 nap profit", tint: profitTint,
                    identifier: "kittibot.kpi.profit")
        }
    }

    private func kpiCard(value: String, label: String, tint: Color, identifier: String,
                         emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(emphasized
                      ? .system(size: 19, weight: .bold, design: .rounded).monospacedDigit()
                      : .system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.secondaryText)
                .textCase(.uppercase)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: emphasized, accent: emphasized)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Portfólió görbe

    private func portfolioCard(_ ledger: [KittiBotLedgerDTO]) -> some View {
        let rows = ledger.sorted { $0.date < $1.date }
        let points = rows.map(\.closing)
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Text("Portfólió görbe").sectionLabel()
                Spacer()
                if let last = points.last {
                    Text(money(last))
                        .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(AppTheme.primaryText)
                }
            }
            if points.count < 2 {
                emptyState(title: "Még nincs elég adat",
                           detail: "A görbéhez legalább két lezárt nap kell.")
                    .accessibilityIdentifier("kittibot.sparkline.empty")
            } else {
                let lowest = points.min() ?? 0
                let highest = points.max() ?? lowest + 1
                GeometryReader { geo in
                    let span = max(highest - lowest, 1)
                    let width = geo.size.width
                    let height = geo.size.height
                    let x: (Int) -> CGFloat = { CGFloat($0) / CGFloat(points.count - 1) * width }
                    let y: (Double) -> CGFloat = { height - CGFloat(($0 - lowest) / span) * height }

                    ZStack(alignment: .topLeading) {
                        // vízszintes rácsvonalak
                        ForEach([0.0, 0.5, 1.0], id: \.self) { fraction in
                            Rectangle()
                                .fill(AppTheme.hairline)
                                .frame(width: width, height: 1)
                                .position(x: width / 2, y: height * fraction)
                        }
                        // terület-kitöltés
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: height))
                            for (index, value) in points.enumerated() {
                                path.addLine(to: CGPoint(x: x(index), y: y(value)))
                            }
                            path.addLine(to: CGPoint(x: width, y: height))
                            path.closeSubpath()
                        }
                        .fill(LinearGradient(
                            colors: [AppTheme.accent.opacity(0.28), AppTheme.accent.opacity(0.0)],
                            startPoint: .top, endPoint: .bottom))
                        // vonal
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: y(points[0])))
                            for index in 1..<points.count {
                                path.addLine(to: CGPoint(x: x(index), y: y(points[index])))
                            }
                        }
                        .stroke(AppTheme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        // utolsó pont
                        Circle()
                            .fill(AppTheme.accent)
                            .frame(width: 7, height: 7)
                            .position(x: width, y: y(points[points.count - 1]))
                    }
                }
                .frame(height: 120)
                HStack {
                    Text(money(lowest)).font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                    Spacer()
                    if let first = rows.first, let last = rows.last {
                        Text("\(first.date) → \(last.date)")
                            .font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                    }
                    Spacer()
                    Text(money(highest)).font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
                }
                .monospacedDigit()
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard()
        .accessibilityIdentifier("kittibot.sparkline")
        .accessibilityLabel(points.isEmpty
                            ? "Portfólió görbe, nincs adat"
                            : "Portfólió görbe, \(points.count) adatpont, utolsó érték \(money(points.last ?? 0))")
    }

    // MARK: - Szabályok

    private var rulesPanel: some View {
        DisclosureGroup(isExpanded: $rulesExpanded) {
            VStack(alignment: .leading, spacing: 7) {
                ruleRow("rule_version", rules?.ruleVersion ?? "–", "Szabályverzió")
                ruleRow("kelly_fraction", rules.map { percent($0.kellyFraction) } ?? "–", "Kelly tört")
                ruleRow("min_stake", rules.map { money($0.minStake) } ?? "–", "Min. tét")
                ruleRow("max_stake_pct", rules.map { percent($0.maxStakePct) } ?? "–", "Max. tét arány")
                ruleRow("min_combined_odds", rules.map { format($0.minCombinedOdds) } ?? "–", "Min. odds")
                ruleRow("max_combined_odds", rules.map { format($0.maxCombinedOdds) } ?? "–", "Max. odds")
                ruleRow("start_portfolio", rules.map { money($0.startPortfolio) } ?? "–", "Induló portfólió")
            }
            .padding(.top, AppTheme.Spacing.s)
        } label: {
            Text("Kockázati szabályok")
                .font(.appText(13, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
        }
        .padding(AppTheme.Spacing.m)
        .appCard()
        .accessibilityIdentifier("kittibot.rules.panel")
    }

    private func ruleRow(_ key: String, _ value: String, _ label: String) -> some View {
        HStack {
            Text(label)
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier("kittibot.rules.\(key)")
    }

    // MARK: - Döntési átláthatóság

    private func decisionPanel(_ decision: KittiBotDecision) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(spacing: AppTheme.Spacing.s) {
                Image(systemName: "brain.head.profile")
                    .foregroundStyle(AppTheme.accent)
                Text("Miért így döntött?")
                    .font(.appText(13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text(decision.activeBranch.uppercased())
                    .font(.appLabel(9))
                    .tracking(0.8)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(AppTheme.accent)
                    .accessibilityIdentifier("kittibot.decision.branch")
            }
            Text(decision.branchExplanation)
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("kittibot.decision.explanation")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()),
                                 GridItem(.flexible()), GridItem(.flexible())], spacing: AppTheme.Spacing.s) {
                factTile("Portfólió", decision.portfolio.map { money($0) } ?? "–")
                factTile("Utolsó P/L", decision.lastProfit.map { signedMoney($0) } ?? "–")
                factTile("Drawdown", decision.drawdown.map { percent($0) } ?? "–")
                factTile("Tét-szorzó", decision.stakeMultiplier.map { "×\(KittiBotPresentation.num($0, digits: 2))" } ?? "–")
                factTile("Max szelvény", decision.maxSlips.map { "\($0)" } ?? "–")
                factTile("Jelölt meccs", decision.candidates.map { "\($0)" } ?? "–")
                factTile("Kombináció", decision.combos.map { "\($0)" } ?? "–")
                factTile("Legjobb edge", decision.bestEdge.map { KittiBotPresentation.signedPercent($0) } ?? "–")
                if let model = decision.modelBrier {
                    factTile("Modell Brier", KittiBotPresentation.num(model, digits: 3))
                }
                if let market = decision.marketBrier {
                    factTile("Piaci Brier", KittiBotPresentation.num(market, digits: 3))
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard(accent: true)
        .accessibilityIdentifier("kittibot.decision")
    }

    private func factTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.s)
        .background(AppTheme.surfaceSunken, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }

    // MARK: - Szelvények

    private func slipSection(_ day: KittiBotDayDTO, decision: KittiBotDecision) -> some View {
        let filtered: [KittiBotSlipWithSettlementDTO] = {
            switch slipFilter {
            case .all: return day.slips
            case .open: return day.slips.filter { $0.status != "settled" }
            case .settled: return day.slips.filter { $0.status == "settled" }
            }
        }()
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(spacing: AppTheme.Spacing.s) {
                Text("Szelvények").sectionLabel()
                Spacer()
                if !day.slips.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(SlipFilter.allCases, id: \.self) { filter in
                            Button {
                                slipFilter = filter
                            } label: {
                                Text(filter.rawValue)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(slipFilter == filter ? AppTheme.accent : AppTheme.secondaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(slipFilter == filter ? AppTheme.accent.opacity(0.18) : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Szelvény szűrő: \(filter.rawValue)")
                            .accessibilityAddTraits(slipFilter == filter ? [.isSelected] : [])
                            .accessibilityIdentifier("kittibot.filter.\(filter.rawValue.lowercased())")
                        }
                    }
                    .background(AppTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(AppTheme.hairline))
                }
            }

            if day.slips.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ezen a napon nincs szelvény.")
                        .font(.appText(13, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText)
                        .accessibilityIdentifier("kittibot.empty")
                    Text("A döntés: nincs fogadás. A fentebbi állapot-sáv megmondja, miért.")
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(AppTheme.Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard(elevated: false)
            } else if filtered.isEmpty {
                emptyState(title: "Ebben a szűrőben nincs szelvény",
                           detail: "Váltsd a szűrőt „Mind”-re.")
            } else {
                ForEach(Array(filtered.enumerated()), id: \.element.slipId) { slipIndex, item in
                    slipCard(item, index: slipIndex, decision: decision)
                }
            }
        }
    }

    private func slipTint(_ item: KittiBotSlipWithSettlementDTO) -> Color {
        if item.status != "settled" { return AppTheme.accent }
        return item.payout > 0 ? AppTheme.liveGreen : AppTheme.warning
    }

    @ViewBuilder
    private func slipCard(_ item: KittiBotSlipWithSettlementDTO, index: Int, decision: KittiBotDecision) -> some View {
        let settled = item.status == "settled"
        let tint = slipTint(item)
        let slip = item.slip
        let profit = item.payout - slip.stake
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(spacing: AppTheme.Spacing.s) {
                Text("SZELVÉNY \(index + 1)")
                    .font(.appLabel(10))
                    .tracking(1.2)
                    .foregroundStyle(AppTheme.tertiaryText)
                Text(themeTitle(slip.theme))
                    .font(.appText(12, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                if slip.kind == "experiment" {
                    Text("KÍSÉRLET")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.warning)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.warning.opacity(0.14), in: Capsule())
                }
                Spacer()
                Text(KittiBotPresentation.slipResult(item).uppercased())
                    .font(.appLabel(9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(tint.opacity(0.16), in: Capsule())
                    .foregroundStyle(tint)
                    .accessibilityIdentifier("kittibot.slip.status.\(index)")
            }
            .accessibilityIdentifier("kittibot.slip.\(index)")

            HStack(spacing: AppTheme.Spacing.s) {
                metricTile("KOMBINÁLT ODDS", KittiBotPresentation.num(slip.combinedOdds), "\(index).odds")
                metricTile("TÉT", money(slip.stake), "\(index).stake")
                metricTile("KIFIZETÉS", money(item.payout), "\(index).payout")
                metricTile("ESÉLY", KittiBotPresentation.percent(slip.combinedProbability), "\(index).prob")
            }

            if settled {
                HStack(spacing: 6) {
                    Image(systemName: item.payout > 0 ? "arrow.up.right" : "arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                    Text("Eredmény: \(signedMoney(profit))")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    Spacer()
                    Text("Tényleges odds: \(item.effectiveOdds.map { KittiBotPresentation.num($0) } ?? "–")")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .foregroundStyle(tint)
                .accessibilityIdentifier("kittibot.slip.profit.\(index)")
            }

            VStack(spacing: AppTheme.Spacing.s) {
                ForEach(Array(slip.legs.enumerated()), id: \.offset) { legIndex, leg in
                    legCard(leg, slipIndex: index, legIndex: legIndex,
                            settlement: settlement(for: leg, in: item))
                }
            }

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(KittiBotPresentation.stakeSteps(
                        slip: slip, decision: decision
                    ).enumerated()), id: \.offset) { stepIndex, step in
                        HStack(spacing: 8) {
                            Text("\(stepIndex + 1)")
                                .font(.system(size: 9, weight: .bold).monospacedDigit())
                                .foregroundStyle(AppTheme.tertiaryText)
                                .frame(width: 14)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(step.label).font(.appText(10)).foregroundStyle(AppTheme.secondaryText)
                                if let detail = step.detail {
                                    Text(detail).font(.appText(9)).foregroundStyle(AppTheme.tertiaryText)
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
                .padding(.top, AppTheme.Spacing.s)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "function")
                    Text("Tét számítása: \(money(slip.stake)) → miért?")
                        .font(.appText(11, weight: .semibold))
                }
                .foregroundStyle(AppTheme.primaryText)
            }
            .accessibilityIdentifier("kittibot.slip.stake.\(index)")

            if !slip.experimentReason.isEmpty {
                Text(slip.experimentReason)
                    .font(.appText(10))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("kittibot.experiment.\(index)")
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard(accent: !settled)
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.Radius.card, style: .continuous)
                .strokeBorder(tint.opacity(settled ? 0.45 : 0.6), lineWidth: 1)
        )
    }

    private func themeTitle(_ theme: String) -> String {
        switch theme {
        case "draw": return "Döntetlen"
        case "home_over": return "Hazai győzelem + 2,5 felett"
        case "btts_over": return "BTTS + 2,5 felett"
        default: return "Vegyes"
        }
    }

    private func metricTile(_ label: String, _ value: String, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText).lineLimit(1)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.s)
        .background(AppTheme.surfaceSunken, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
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
                Image(systemName: marketIcon(leg.market))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .frame(width: 16)
                Text("\(leg.home) – \(leg.away)")
                    .font(.appText(12, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("@\(KittiBotPresentation.num(leg.odds))")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(AppTheme.primaryText)
            }
            HStack(spacing: 6) {
                Text(KittiBotPresentation.marketLabel(leg))
                    .font(.appText(11, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                Spacer()
                Text(KittiBotPresentation.selectionSummary(leg))
                    .font(.appText(9))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            edgeBar(leg.edge)
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(KittiBotPresentation.selectionFacts(leg.reason).enumerated()), id: \.offset) { factIndex, fact in
                        HStack {
                            Text(fact.label).font(.appText(10)).foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text(fact.value).font(.system(size: 10, weight: .medium).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("kittibot.fact.\(slipIndex).\(legIndex).\(factIndex)")
                    }
                    if let url = URL(string: leg.sourceUrl) {
                        Link("Forrás megnyitása", destination: url)
                            .font(.appText(10))
                            .accessibilityIdentifier("kittibot.leg.source.\(slipIndex).\(legIndex)")
                    }
                    Text(leg.reason)
                        .font(.appText(9))
                        .foregroundStyle(AppTheme.tertiaryText)
                        .accessibilityIdentifier("kittibot.leg.reason.\(slipIndex).\(legIndex)")
                }
                .padding(.top, 4)
            } label: {
                Text("Miért erre a piacra?")
                    .font(.appText(10, weight: .semibold))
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
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                }
                .accessibilityIdentifier("kittibot.leg.result.\(slipIndex).\(legIndex)")
            }
        }
        .padding(AppTheme.Spacing.s + 2)
        .background(AppTheme.surfaceSunken, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous)
            .strokeBorder(AppTheme.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kittibot.leg.\(slipIndex).\(legIndex)")
    }

    private func marketIcon(_ market: String) -> String {
        let m = market.lowercased()
        if m == "ou" || m.contains("over") { return "arrow.up.arrow.down" }
        if m == "dc" || m.contains("double") { return "square.split.2x1" }
        if m.contains("clean_sheet") { return "shield.lefthalf.filled" }
        if m == "odd_even" { return "number" }
        if m == "dnb" { return "minus.circle" }
        return "target"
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

    // MARK: - Tanulságok, átfedés, napló

    /// Egy scope (piac vagy „döntés”) összes tanulsága egy kártyán: a régi
    /// napoknál így nem ismétlődik kétszer ugyanaz a sablon-szöveg.
    private struct LessonGroup: Identifiable {
        let scope: String
        let findings: [String]
        let nextActions: [String]
        var id: String { scope }
    }

    private func lessonGroups(_ lessons: [KittiBotLessonDTO]) -> [LessonGroup] {
        var order: [String] = []
        var findings: [String: [String]] = [:]
        var actions: [String: [String]] = [:]
        for lesson in lessons {
            if findings[lesson.scope] == nil {
                order.append(lesson.scope)
            }
            if findings[lesson.scope]?.contains(lesson.finding) != true {
                findings[lesson.scope, default: []].append(lesson.finding)
            }
            let action = lesson.nextAction.trimmingCharacters(in: .whitespacesAndNewlines)
            if !action.isEmpty, actions[lesson.scope]?.contains(action) != true {
                actions[lesson.scope, default: []].append(action)
            }
        }
        return order.map {
            LessonGroup(scope: $0, findings: findings[$0] ?? [], nextActions: actions[$0] ?? [])
        }
    }

    @ViewBuilder
    private func lessonsSection(_ day: KittiBotDayDTO) -> some View {
        let groups = lessonGroups(day.lessons)
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
                Text("Tanulságok").sectionLabel()
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    HStack(alignment: .top, spacing: AppTheme.Spacing.s) {
                        Text(group.scope)
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(AppTheme.accent.opacity(0.14), in: Capsule())
                            .frame(minWidth: 52, alignment: .center)
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(group.findings.enumerated()), id: \.offset) { _, finding in
                                Text(finding)
                                    .font(.appText(12, weight: .medium))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            ForEach(Array(group.nextActions.enumerated()), id: \.offset) { _, action in
                                Text(action)
                                    .font(.appText(11))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(AppTheme.Spacing.m)
                    .appCard(elevated: false)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("kittibot.lesson.\(index)")
                }
            }
        }
    }

    @ViewBuilder
    private var overlapsSection: some View {
        if !overlaps.isEmpty {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
                Text("Téma-átfedés").sectionLabel()
                VStack(spacing: 0) {
                    ForEach(Array(overlaps.prefix(6).enumerated()), id: \.offset) { index, item in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(AppTheme.accent.opacity(0.55))
                                .frame(width: 8, height: 8)
                            Text("\(item.first) ∩ \(item.second)")
                                .font(.appText(12))
                                .foregroundStyle(AppTheme.primaryText)
                            Spacer()
                            Text("\(item.days) nap")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                        .padding(.vertical, 6)
                        if index < min(overlaps.count, 6) - 1 {
                            Rectangle().fill(AppTheme.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.m)
                .padding(.vertical, AppTheme.Spacing.xs)
                .appCard(elevated: false)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("kittibot.overlaps")
            }
        }
    }

    @ViewBuilder
    private func ledgerSection(_ day: KittiBotDayDTO) -> some View {
        // A szerver a naplót nem dátum szerint adja vissza; a legfrissebb nap
        // legyen felül, hogy a görbe utolsó pontja és a napló első sora egyezzen.
        let rows = day.ledger.sorted { $0.date > $1.date }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
                Text("Portfólió napló").sectionLabel()
                VStack(spacing: 0) {
                    ForEach(Array(rows.prefix(11).enumerated()), id: \.element.date) { index, row in
                        HStack {
                            Text(row.date)
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text("\(money(row.opening)) → \(money(row.closing))")
                                .font(.system(size: 11, weight: .medium).monospacedDigit())
                                .foregroundStyle(AppTheme.primaryText)
                            Text(percent(row.drawdown))
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(row.drawdown >= 0.20 ? AppTheme.warning : AppTheme.tertiaryText)
                                .frame(width: 48, alignment: .trailing)
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("kittibot.ledger.\(row.date)")
                        if index < min(rows.count, 11) - 1 {
                            Rectangle().fill(AppTheme.hairline).frame(height: 1)
                        }
                    }
                }
                .padding(.horizontal, AppTheme.Spacing.m)
                .padding(.vertical, AppTheme.Spacing.xs)
                .appCard(elevated: false)
            }
        }
    }

    // MARK: - Állapot-kártyák

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppTheme.warning)
                Text(message)
                    .font(.appText(12))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("kittibot.error")
            }
            Button {
                Task { await load() }
            } label: {
                Text("Újratöltés")
                    .font(.appText(12, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(AppTheme.accent)
            .accessibilityLabel("Kitti Bot adatok újrapróbálása")
            .accessibilityIdentifier("kittibot.retry")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    private func emptyState(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.appText(13, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text(detail)
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
        .accessibilityElement(children: .combine)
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
        KittiBotPresentation.signedMoney(value)
    }

    private func percent(_ value: Double) -> String {
        KittiBotPresentation.percent(value)
    }

    private func format(_ value: Double) -> String {
        KittiBotPresentation.num(value)
    }
}
