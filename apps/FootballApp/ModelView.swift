import SwiftUI
import FootballAppCore

/// Központi azonosító-regiszter a Modell oldal akadálymentességi elemeihez.
/// A nézet és a view-teszt is innen dolgozik, így nem maradhat dupla azonosító.
enum ModelAX {
    static let view = "model.view"
    static let title = "model.title"
    static let summary = "model.summary"
    static let reload = "model.reload"
    static let loading = "model.loading"
    static let error = "model.error"
    static let retry = "model.retry"
    static let sectionMessage = "model.sectionError"
    static let status = "model.status"
    static let statusDetail = "model.status.detail"
    static let statusChip = "model.status.chip"
    static let kpiVersion = "model.kpi.version"
    static let kpiPredictions = "model.kpi.predictions"
    static let kpiWindow = "model.kpi.window"
    static let kpiMarkets = "model.kpi.markets"
    static let marketSection = "model.section.markets"
    static let marketRow = "model.market.row"
    static let marketVerdict = "model.market.verdict"
    static let marketBar = "model.market.bar"
    static let marketGap = "model.market.gap"
    static let calibrationSection = "model.section.calibration"
    static let calibrationMarket = "model.calibration.market"
    static let calibrationRow = "model.calibration.row"
    static let calibrationChart = "model.calibration.chart"
    static let calibrationSummary = "model.calibration.summary"
    static let coverageSection = "model.section.coverage"
    static let coverageRow = "model.coverage.row"
    static let coverageBar = "model.coverage.bar"
    static let coverageSummary = "model.coverage.summary"
    static let valueSection = "model.section.valueBets"
    static let valueRow = "model.valueBet.row"
    static let valueSource = "model.valueBet.source"
    static let valueEdge = "model.valueBet.edge"
    static let empty = "model.empty"

    static let all = [
        view, title, summary, reload, loading, error, retry, sectionMessage,
        status, statusDetail, statusChip,
        kpiVersion, kpiPredictions, kpiWindow, kpiMarkets,
        marketSection, marketRow, marketVerdict, marketBar, marketGap,
        calibrationSection, calibrationMarket, calibrationRow, calibrationChart, calibrationSummary,
        coverageSection, coverageRow, coverageBar, coverageSummary,
        valueSection, valueRow, valueSource, valueEdge, empty
    ]
}

/// Egy value-bet sor azonosítója. Ugyanahhoz a `match_id`-hez több piac is
/// tartozhat, ezért az index is része az identitásnak — különben a SwiftUI
/// összeolvasztja a külön fogadási lehetőségeket.
struct ModelValueBetRow: Identifiable, Equatable {
    let index: Int
    let bet: ModelValueBetDTO

    var id: String { "\(index)-\(bet.matchId)-\(bet.market)-\(bet.outcome)" }
}

/// A modell munkájának irányítópultja: állapot, piaci összevetés, kalibráció,
/// napi lefedettség és value betek — a futó `footballd` API `/v1/model/*`
/// végpontjaiból. A dátumformátumot a szerver határozza meg.
///
/// 2026-12-21 (M4): a Kitti Bot oldallal azonos `AppTheme` nyelv, állapot-sáv
/// a mérés eredményével, modell–piac Brier-összevetés, kalibrációs görbe és
/// lefedettségi arány.
struct ModelView: View {
    @State private var overview: ModelOverviewDTO?
    @State private var markets: [ModelMarketDTO] = []
    @State private var calibration: [ModelCalibrationDTO] = []
    @State private var coverage: [ModelCoverageDTO] = []
    @State private var valueBets: [ModelValueBetDTO] = []
    @State private var calibrationMarket = "1x2"
    @State private var isLoading = true
    @State private var message = ""
    @State private var sectionMessage = ""

    /// A lista a legjobb edge-eket mutatja; a teljes napi lista hosszú.
    static let valueBetLimit = 10

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "MM. dd."
        return formatter
    }()

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
                    if isLoading {
                        ProgressView("Modell adatok betöltése…")
                            .font(.appText(12))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 30)
                            .accessibilityIdentifier(ModelAX.loading)
                    }

                    if !message.isEmpty {
                        errorCard
                    }

                    if !sectionMessage.isEmpty {
                        Text(sectionMessage)
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.warning)
                            .accessibilityIdentifier(ModelAX.sectionMessage)
                    }

                    if let overview {
                        statusBanner
                        kpiRow(overview)
                        marketsSection
                        calibrationSection
                        coverageSection
                        valueBetsSection
                        Text("A mérés a lezárt meccsekre készül. A modell több piacra ad predikciót, de csak a mért piacok kapnak verdiktet.")
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if !isLoading && message.isEmpty {
                        emptyState(title: "Nincs megjeleníthető modelladat",
                                   detail: "A futó daemon nem adott áttekintést. Indítsd újra a daemont, majd frissíts.")
                            .accessibilityIdentifier(ModelAX.empty)
                    }
                }
                .padding(AppTheme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(AppTheme.background)
        .accessibilityIdentifier(ModelAX.view)
        .task { await load() }
    }

    // MARK: - Fejléc

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Modell")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(ModelAX.title)
                Text(overview.map {
                    "\($0.modelVersion) · \($0.predictionsTotal) predikció · \($0.markets) mért piac"
                } ?? "Nincs adat")
                    .font(.appText(12))
                    .foregroundStyle(AppTheme.secondaryText)
                    .monospacedDigit()
                    .accessibilityIdentifier(ModelAX.summary)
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
            .accessibilityLabel("Modell újratöltés")
            .accessibilityIdentifier(ModelAX.reload)
        }
        .padding(.horizontal, AppTheme.Spacing.l)
        .padding(.vertical, AppTheme.Spacing.m)
    }

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text(message)
                .font(.appText(12))
                .foregroundStyle(AppTheme.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(ModelAX.error)
            Button {
                Task { await load() }
            } label: {
                Text("Újratöltés")
                    .font(.appText(12, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Modell adatok újrapróbálása")
            .accessibilityIdentifier(ModelAX.retry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    // MARK: - Állapot-sáv

    private static func toneColor(_ tone: ModelPresentation.Tone) -> Color {
        switch tone {
        case .good: return AppTheme.liveGreen
        case .mixed: return AppTheme.accent
        case .bad: return AppTheme.warning
        case .unknown: return AppTheme.secondaryText
        }
    }

    private static func toneIcon(_ tone: ModelPresentation.Tone) -> String {
        switch tone {
        case .good: return "checkmark.seal.fill"
        case .mixed: return "exclamationmark.triangle.fill"
        case .bad: return "xmark.octagon.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    private static func toneChip(_ tone: ModelPresentation.Tone) -> String {
        switch tone {
        case .good: return "A piac felett"
        case .mixed: return "Részben"
        case .bad: return "A piac alatt"
        case .unknown: return "Nincs mérés"
        }
    }

    private var statusBanner: some View {
        let status = ModelPresentation.status(markets: markets)
        let tint = Self.toneColor(status.tone)
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack(spacing: AppTheme.Spacing.s) {
                Image(systemName: Self.toneIcon(status.tone))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                Text(status.title)
                    .font(.appText(14, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Text(Self.toneChip(status.tone).uppercased())
                    .font(.appLabel(9))
                    .tracking(1.2)
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.14), in: Capsule())
                    .accessibilityIdentifier(ModelAX.statusChip)
            }
            Text(status.detail)
                .font(.appText(12))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(ModelAX.statusDetail)
        }
        .padding(AppTheme.Spacing.m)
        .appCard(accent: status.tone == .good)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Modell állapot: \(status.title). \(status.detail)")
        .accessibilityIdentifier(ModelAX.status)
    }

    // MARK: - KPI-k

    private func kpiRow(_ overview: ModelOverviewDTO) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            kpiCard(value: overview.modelVersion, label: "Modellverzió",
                    tint: AppTheme.primaryText, identifier: ModelAX.kpiVersion)
            kpiCard(value: "\(overview.predictionsTotal)", label: "Predikció",
                    tint: AppTheme.accent, identifier: ModelAX.kpiPredictions)
            kpiCard(value: "\(overview.measurementFrom) – \(overview.measurementTo)",
                    label: "Mérési ablak", tint: AppTheme.secondaryText,
                    identifier: ModelAX.kpiWindow)
            kpiCard(value: "\(overview.markets)", label: "Mért piac",
                    tint: AppTheme.primaryText, identifier: ModelAX.kpiMarkets)
        }
    }

    private func kpiCard(value: String, label: String, tint: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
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
        .appCard(elevated: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Piaci összevetés

    private var marketsSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Text("Piaci összevetés").sectionLabel()
                Spacer()
                Text("Brier: kisebb a jobb").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
            }
            .accessibilityIdentifier(ModelAX.marketSection)

            if markets.isEmpty {
                emptyState(title: "Nincs mért piac", detail: "A mérés a lezárt meccsek után jelenik meg.")
            }

            ForEach(Array(ModelPresentation.rankedMarkets(markets).enumerated()), id: \.element.market) { index, row in
                marketCard(row, index: index)
            }
        }
    }

    private func marketCard(_ row: ModelMarketDTO, index: Int) -> some View {
        let maxValue = max(row.brier, row.brierMarket ?? 0, row.brierBaseline)
        let scale = maxValue <= 0 ? 1 : maxValue
        let gap = ModelPresentation.gapToMarket(row)
        let beatMarket = gap < 0
        let beatBaseline = ModelPresentation.gapToBaseline(row) < 0
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack(spacing: AppTheme.Spacing.s) {
                Text(row.market.uppercased())
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Text("n=\(row.sampleSize)")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.tertiaryText)
                Spacer()
                Text(Self.verdictLabel(row.verdict))
                    .font(.appLabel(9))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Self.verdictTint(row.verdict).opacity(0.16), in: Capsule())
                    .foregroundStyle(Self.verdictTint(row.verdict))
                    .accessibilityIdentifier("\(ModelAX.marketVerdict).\(index)")
            }

            barRow(label: "Modell", value: row.brier, scale: scale,
                   color: beatMarket ? AppTheme.liveGreen : AppTheme.accent,
                   identifier: "\(ModelAX.marketBar).model.\(index)")
            barRow(label: "Piac", value: row.brierMarket, scale: scale,
                   color: AppTheme.predictionAway,
                   identifier: "\(ModelAX.marketBar).market.\(index)")
            barRow(label: "Bázis", value: row.brierBaseline, scale: scale,
                   color: AppTheme.tertiaryText,
                   identifier: "\(ModelAX.marketBar).baseline.\(index)")

            Text(gapText(gap: gap, beatBaseline: beatBaseline,
                         ciLow: row.ciLow, ciHigh: row.ciHigh))
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(ModelAX.marketGap).\(index)")

            HStack(spacing: AppTheme.Spacing.m) {
                metric("Top-1", "\(row.top1Hits)")
                metric("Wilson", "\(Self.percent(row.wilsonLow))–\(Self.percent(row.wilsonHigh))")
                metric("Log loss", Self.num(row.logLoss))
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(marketAccessibilityLabel(row, gap: gap))
        .accessibilityIdentifier("\(ModelAX.marketRow).\(index)")
    }

    private func barRow(label: String, value: Double?, scale: Double, color: Color,
                        identifier: String) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Text(label)
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 44, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AppTheme.surfaceSunken)
                    if let value {
                        Capsule()
                            .fill(color)
                            .frame(width: max(3, geo.size.width * CGFloat(min(value / scale, 1))))
                    }
                }
            }
            .frame(height: 7)
            Text(value.map(Self.num) ?? "nincs")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(value == nil ? AppTheme.tertiaryText : AppTheme.primaryText)
                .frame(width: 42, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) Brier: \(value.map(Self.num) ?? "nincs minta")")
        .accessibilityIdentifier(identifier)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.tertiaryText)
                .textCase(.uppercase)
            Text(value)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private func gapText(gap: Double, beatBaseline: Bool, ciLow: Double, ciHigh: Double) -> String {
        let marketPart = gap < 0
            ? "A modell \(Self.num(abs(gap))) Brier-ponttal jobb a piacnál."
            : "A piac \(Self.num(abs(gap))) Brier-ponttal jobb a modellnél."
        let baselinePart = beatBaseline
            ? "A bázist veri (CI \(Self.num(ciLow)) … \(Self.num(ciHigh)))."
            : "A bázist nem veri (CI \(Self.num(ciLow)) … \(Self.num(ciHigh)))."
        return marketPart + " " + baselinePart
    }

    private func marketAccessibilityLabel(_ row: ModelMarketDTO, gap: Double) -> String {
        "\(row.market), \(row.sampleSize) minta, modell Brier \(Self.num(row.brier)), piac \(row.brierMarket.map(Self.num) ?? "nincs minta"), bázis \(Self.num(row.brierBaseline)), különbség \(Self.signed(gap)), \(Self.verdictLabel(row.verdict))"
    }

    // MARK: - Kalibráció

    private var calibrationSummary: ModelPresentation.CalibrationSummary {
        ModelPresentation.calibrationSummary(calibration)
    }

    private var calibrationSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("Kalibráció").sectionLabel()
                .accessibilityIdentifier(ModelAX.calibrationSection)
            Text("Pont = egy valószínűségi sáv. A ferde vonal a tökéletes kalibráció.")
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)

            if !markets.isEmpty {
                Picker("Piac", selection: $calibrationMarket) {
                    ForEach(markets.map(\.market), id: \.self) { market in
                        Text(market.uppercased()).tag(market)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: calibrationMarket) { _, _ in
                    Task { await loadCalibration() }
                }
                .accessibilityLabel("Kalibráció piaca")
                .accessibilityIdentifier(ModelAX.calibrationMarket)
            }

            if calibration.isEmpty {
                emptyState(title: "Nincs kalibrációs adat", detail: "Erre a piacra még nincs lezárt minta.")
            } else {
                calibrationChart
                Text(ModelPresentation.calibrationSentence(calibrationSummary)
                     + " Súlyozott eltérés "
                     + ModelPresentation.signedPercent(calibrationSummary.weightedBias)
                     + ", \(calibrationSummary.samples) minta.")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(ModelAX.calibrationSummary)

                ForEach(Array(calibration.enumerated()), id: \.element.bucket) { index, row in
                    HStack(spacing: AppTheme.Spacing.s) {
                        Text("\(row.bucket).")
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .frame(width: 18, alignment: .leading)
                        Text("n=\(row.n)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(AppTheme.tertiaryText)
                            .frame(width: 46, alignment: .leading)
                        Text("jósolt \(Self.percent(row.predicted))")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                        Spacer()
                        Text("tényleges \(Self.percent(row.actual))")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                        Text(Self.signedPercent(row.bias))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(abs(row.bias) < 0.03 ? AppTheme.secondaryText : AppTheme.accent)
                            .frame(width: 52, alignment: .trailing)
                    }
                    .padding(.vertical, 3)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(row.bucket). sáv, \(row.n) minta, jósolt \(Self.percent(row.predicted)), tényleges \(Self.percent(row.actual)), eltérés \(Self.signedPercent(row.bias))")
                    .accessibilityIdentifier("\(ModelAX.calibrationRow).\(index)")
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    private var calibrationChart: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let biggest = max(calibration.map(\.n).max() ?? 1, 1)
            ZStack(alignment: .topLeading) {
                ForEach([0.25, 0.5, 0.75], id: \.self) { fraction in
                    Rectangle().fill(AppTheme.hairline)
                        .frame(width: size, height: 1)
                        .position(x: size / 2, y: size * fraction)
                    Rectangle().fill(AppTheme.hairline)
                        .frame(width: 1, height: size)
                        .position(x: size * fraction, y: size / 2)
                }
                Path { path in
                    path.move(to: CGPoint(x: 0, y: size))
                    path.addLine(to: CGPoint(x: size, y: 0))
                }
                .stroke(AppTheme.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                ForEach(calibration, id: \.bucket) { row in
                    let radius = 3 + 5 * sqrt(Double(row.n) / Double(biggest))
                    Circle()
                        .fill(abs(row.bias) < 0.03 ? AppTheme.liveGreen : AppTheme.accent)
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: size * CGFloat(min(max(row.predicted, 0), 1)),
                                  y: size * (1 - CGFloat(min(max(row.actual, 0), 1))))
                }
            }
        }
        .frame(height: 170)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kalibrációs görbe, \(calibration.count) sáv, \(calibrationMarket) piac")
        .accessibilityIdentifier(ModelAX.calibrationChart)
    }

    // MARK: - Lefedettség

    private var coverageSection: some View {
        let summary = ModelPresentation.coverageSummary(coverage)
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("Lefedettség").sectionLabel()
                .accessibilityIdentifier(ModelAX.coverageSection)
            Text("Lezárt meccsek és 1X2 predikciók az elmúlt hét napon.")
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)

            if coverage.isEmpty {
                emptyState(title: "Nincs lefedettségi adat", detail: "Erre az időszakra nincs lezárt meccs.")
            } else {
                Text("\(summary.predicted) predikció / \(summary.finished) lezárt meccs · arány \(Self.percent(summary.rate))"
                     + (summary.emptyDays > 0 ? " · \(summary.emptyDays) nap predikció nélkül" : ""))
                    .font(.appText(11, weight: .semibold))
                    .foregroundStyle(summary.rate < 0.5 ? AppTheme.warning : AppTheme.secondaryText)
                    .accessibilityIdentifier(ModelAX.coverageSummary)
                    .accessibilityLabel("Lefedettség: \(summary.predicted) predikció \(summary.finished) lezárt meccsből, arány \(Self.percent(summary.rate))")

                ForEach(Array(coverage.enumerated()), id: \.element.date) { index, row in
                    let rate = ModelPresentation.coverageRate(row)
                    HStack(spacing: AppTheme.Spacing.s) {
                        Text(Self.shortDate(row.date))
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(AppTheme.primaryText)
                            .frame(width: 54, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(AppTheme.surfaceSunken)
                                Capsule()
                                    .fill(rate >= 0.8 ? AppTheme.liveGreen : (rate > 0 ? AppTheme.accent : AppTheme.warning))
                                    .frame(width: max(rate > 0 ? 3 : 0, geo.size.width * CGFloat(rate)))
                            }
                        }
                        .frame(height: 6)
                        .accessibilityHidden(true)
                        Text("\(row.pred1x2)/\(row.finished)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 62, alignment: .trailing)
                        Text(Self.percent(rate))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(rate >= 0.8 ? AppTheme.liveGreen : (rate > 0 ? AppTheme.accent : AppTheme.warning))
                            .frame(width: 46, alignment: .trailing)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(row.date): \(row.pred1x2) predikció \(row.finished) lezárt meccsből, \(Self.percent(rate)). " + (Self.coverageGaps(row).joined(separator: ", ")))
                    .accessibilityIdentifier("\(ModelAX.coverageRow).\(index)")
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    // MARK: - Value betek

    private var valueBetsSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Text("Value betek").sectionLabel()
                    .accessibilityIdentifier(ModelAX.valueSection)
                Spacer()
                Text("Edge ≥ 5%, fair piac").font(.appLabel(9)).foregroundStyle(AppTheme.tertiaryText)
            }
            Text("A modell valószínűsége magasabb, mint a margin nélküli piaci valószínűség. Csak a még el nem kezdődött meccsek.")
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            if valueBets.isEmpty {
                emptyState(title: "Nincs value bet a mai napra",
                           detail: "A modell egy mai kimenetet sem értékel a fair piac fölé 5%-kal.")
            } else if valueBets.count > 1 {
                Text("A \(valueBets.count) jelöltből a \(min(valueBets.count, Self.valueBetLimit)) legnagyobb edge. "
                     + "Nagy edge = a modell és a piac erősen eltér; ez nem garancia nyereségre.")
                    .font(.appText(10))
                    .foregroundStyle(AppTheme.tertiaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(Self.valueBetRows(Array(valueBets.prefix(Self.valueBetLimit)))) { entry in
                let index = entry.index
                let row = entry.bet
                VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
                    HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.s) {
                        Text("\(row.home) – \(row.away)")
                            .font(.appText(12, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text("+\(Self.percent(row.edge))")
                            .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(AppTheme.liveGreen)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(AppTheme.liveGreen.opacity(0.14), in: Capsule())
                            .accessibilityIdentifier("\(ModelAX.valueEdge).\(index)")
                    }
                    HStack(spacing: AppTheme.Spacing.m) {
                        metric("Piac", Self.marketLabel(row.market, row.outcome))
                        metric("Odds", Self.num(row.odds))
                        metric("Modell", Self.percent(row.modelProbability))
                        metric("Fair piac", Self.percent(row.marketProbability))
                        metric("Nyers", row.rawImplied.map(Self.percent) ?? "–")
                    }
                    if let url = URL(string: row.sourceUrl), row.sourceUrl.hasPrefix("http") {
                        Link("Forrás megnyitása", destination: url)
                            .font(.appText(10))
                            .foregroundStyle(AppTheme.accent)
                            .accessibilityLabel("Forrás megnyitása: \(row.sourceUrl)")
                            .accessibilityIdentifier("\(ModelAX.valueSource).\(index)")
                    }
                }
                .padding(AppTheme.Spacing.m)
                .appCard(elevated: false)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(row.home) – \(row.away), \(Self.marketLabel(row.market, row.outcome)), modell \(Self.percent(row.modelProbability)), fair piac \(Self.percent(row.marketProbability)), edge \(Self.percent(row.edge)), odds \(Self.num(row.odds))")
                .accessibilityIdentifier("\(ModelAX.valueRow).\(index)")
            }
        }
    }

    private func emptyState(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text(detail)
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    // MARK: - Megjelenítési segédek (view-tesztből is hívhatók)

    static func verdictLabel(_ verdict: String) -> String {
        switch verdict {
        case "beats_baseline_and_market": return "Jobb bázisnál és piacnál"
        case "beats_baseline_loses_to_market": return "Jobb bázisnál, gyengébb piacnál"
        case "no_skill": return "Nincs kimutatható előny"
        case "worse_than_baseline": return "Rosszabb a bázisnál"
        case "no_market_baseline": return "Nincs piaci minta"
        default: return verdict
        }
    }

    static func verdictTint(_ verdict: String) -> Color {
        switch verdict {
        case "beats_baseline_and_market": return AppTheme.liveGreen
        case "beats_baseline_loses_to_market": return AppTheme.accent
        case "no_skill": return AppTheme.secondaryText
        case "worse_than_baseline": return AppTheme.warning
        default: return AppTheme.secondaryText
        }
    }

    static func valueBetRows(_ bets: [ModelValueBetDTO]) -> [ModelValueBetRow] {
        bets.enumerated().map { ModelValueBetRow(index: $0.offset, bet: $0.element) }
    }

    static func coverageGaps(_ row: ModelCoverageDTO) -> [String] {
        var gaps: [String] = []
        if row.pred1x2 < row.finished { gaps.append("1X2: \(row.finished - row.pred1x2) hiányzik") }
        if row.predOU < row.finished { gaps.append("OU: \(row.finished - row.predOU) hiányzik") }
        if row.predBTTS < row.finished { gaps.append("BTTS: \(row.finished - row.predBTTS) hiányzik") }
        return gaps
    }

    static func marketLabel(_ market: String, _ outcome: String) -> String {
        let labels: [String: [String: String]] = [
            "1x2": ["home": "Hazai", "draw": "Döntetlen", "away": "Vendég"],
            "ou": ["over": "Több gól", "under": "Kevesebb gól"],
            "btts": ["yes": "Mindkét csapat gól", "no": "Nem mindkét csapat gól"],
            "dc": ["home_draw": "Hazai vagy döntetlen", "home_away": "Nem döntetlen",
                   "draw_away": "Vendég vagy döntetlen"],
            "dnb": ["home": "Hazai, döntetlen nélkül", "away": "Vendég, döntetlen nélkül"],
            "odd_even": ["odd": "Páratlan gól", "even": "Páros gól"],
            "home_clean_sheet": ["yes": "Hazai kapott gól nélkül", "no": "Hazai kap gólt"],
            "away_clean_sheet": ["yes": "Vendég kapott gól nélkül", "no": "Vendég kap gólt"]
        ]
        return labels[market]?[outcome] ?? "\(market.uppercased()) \(outcome)"
    }

    static func shortDate(_ isoDate: String) -> String {
        guard let date = Self.isoFormatter.date(from: isoDate) else { return isoDate }
        return Self.monthDay.string(from: date)
    }

    private static let isoFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let monthDay = dayFormatter

    private static func num(_ value: Double) -> String {
        String(format: "%.3f", value)
    }

    private static func signed(_ value: Double) -> String {
        String(format: value >= 0 ? "+%.3f" : "−%.3f", abs(value))
    }

    private static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }

    private static func signedPercent(_ value: Double) -> String {
        String(format: value >= 0 ? "+%.1f%%" : "−%.1f%%", abs(value) * 100)
    }

    // MARK: - Adatbetöltés

    private func load() async {
        message = ""
        sectionMessage = ""
        isLoading = true
        defer { isLoading = false }
        do {
            let info = try RuntimeInfoLoader().load()
            guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
                throw APIError.runtimeMissing
            }
            let service = HTTPModelService(baseURL: baseURL, readToken: info.readToken)
            overview = try await service.overview()

            // A másodlagos végpontok hibája nem üríti ki az áttekintést.
            var problems: [String] = []
            do { markets = try await service.markets() }
            catch { problems.append("Piacok: \(Self.userMessage(error))") }
            do { calibration = try await service.calibration(market: calibrationMarket) }
            catch { problems.append("Kalibráció: \(Self.userMessage(error))") }
            do {
                let weekAgo = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
                coverage = try await service.coverage(from: weekAgo, to: Date())
            } catch { problems.append("Lefedettség: \(Self.userMessage(error))") }
            do {
                valueBets = try await service.valueBets(date: Date(), minEdge: 0.05)
            } catch { problems.append("Value betek: \(Self.userMessage(error))") }
            sectionMessage = problems.joined(separator: " · ")
        } catch {
            overview = nil
            message = "Nem sikerült betölteni a modelladatokat: \(Self.userMessage(error))"
        }
    }

    private func loadCalibration() async {
        do {
            let info = try RuntimeInfoLoader().load()
            guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else { return }
            let service = HTTPModelService(baseURL: baseURL, readToken: info.readToken)
            calibration = try await service.calibration(market: calibrationMarket)
        } catch {
            sectionMessage = "Kalibráció: \(Self.userMessage(error))"
        }
    }

    private static func userMessage(_ error: Error) -> String {
        (error as? APIError)?.userMessage ?? error.localizedDescription
    }
}
