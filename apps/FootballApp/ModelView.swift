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
    static let kpiVersion = "model.kpi.version"
    static let kpiPredictions = "model.kpi.predictions"
    static let kpiWindow = "model.kpi.window"
    static let kpiMarkets = "model.kpi.markets"
    static let marketSection = "model.section.markets"
    static let marketRow = "model.market.row"
    static let marketVerdict = "model.market.verdict"
    static let calibrationSection = "model.section.calibration"
    static let calibrationMarket = "model.calibration.market"
    static let calibrationRow = "model.calibration.row"
    static let coverageSection = "model.section.coverage"
    static let coverageRow = "model.coverage.row"
    static let valueSection = "model.section.valueBets"
    static let valueRow = "model.valueBet.row"
    static let valueSource = "model.valueBet.source"
    static let empty = "model.empty"

    static let all = [
        view, title, summary, reload, loading, error, retry, sectionMessage,
        kpiVersion, kpiPredictions, kpiWindow, kpiMarkets,
        marketSection, marketRow, marketVerdict,
        calibrationSection, calibrationMarket, calibrationRow,
        coverageSection, coverageRow, valueSection, valueRow, valueSource, empty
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

/// A modell munkájának irányítópultja: áttekintés, piaci eredmények,
/// kalibráció, napi lefedettség és value betek — a futó `footballd` API
/// `/v1/model/*` végpontjaiból. A dátumformátumot a szerver határozza meg.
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

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading {
                        ProgressView("Modell adatok betöltése…")
                            .font(.system(size: 12))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 30)
                            .accessibilityIdentifier(ModelAX.loading)
                    }

                    if !message.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(message)
                                .font(.system(size: 12))
                                .foregroundStyle(AppTheme.warning)
                                .accessibilityIdentifier(ModelAX.error)
                            Button {
                                Task { await load() }
                            } label: {
                                Text("Újratöltés")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(AppTheme.accent)
                            .accessibilityLabel("Modell adatok újrapróbálása")
                            .accessibilityIdentifier(ModelAX.retry)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !sectionMessage.isEmpty {
                        Text(sectionMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.warning)
                            .accessibilityIdentifier(ModelAX.sectionMessage)
                    }

                    if let overview {
                        kpiRow(overview)
                        marketsSection
                        calibrationSection
                        coverageSection
                        valueBetsSection
                    } else if !isLoading && message.isEmpty {
                        Text("Nincs megjeleníthető modelladat.")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.secondaryText)
                            .accessibilityIdentifier(ModelAX.empty)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(AppTheme.background.accessibilityIdentifier(ModelAX.view))
        .task { await load() }
    }

    // MARK: - Fejléc

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Modell")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(ModelAX.title)
                Text(overview.map {
                    "\($0.modelVersion) · \($0.predictionsTotal) predikció · \($0.markets) piac"
                } ?? "Nincs adat")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier(ModelAX.summary)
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
            .accessibilityLabel("Modell újratöltés")
            .accessibilityIdentifier(ModelAX.reload)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Áttekintés

    private func kpiRow(_ overview: ModelOverviewDTO) -> some View {
        HStack(spacing: 8) {
            kpiCard(value: overview.modelVersion, label: "Modellverzió",
                    tint: AppTheme.primaryText, identifier: ModelAX.kpiVersion)
            kpiCard(value: "\(overview.predictionsTotal)", label: "Predikciók száma",
                    tint: AppTheme.accent, identifier: ModelAX.kpiPredictions)
            kpiCard(value: "\(overview.measurementFrom) – \(overview.measurementTo)",
                    label: "Mérési ablak", tint: AppTheme.secondaryText,
                    identifier: ModelAX.kpiWindow)
            kpiCard(value: "\(overview.markets)", label: "Vizsgált piacok",
                    tint: AppTheme.primaryText, identifier: ModelAX.kpiMarkets)
        }
    }

    private func kpiCard(value: String, label: String, tint: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 13, weight: .semibold))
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

    // MARK: - Piaci eredmények

    private var marketsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Piaci teljesítmény", identifier: ModelAX.marketSection)
            if markets.isEmpty {
                Text("Nincs piaci adat.")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            ForEach(Array(markets.enumerated()), id: \.element.market) { index, row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.market.uppercased())
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        Spacer()
                        Text(Self.verdictLabel(row.verdict))
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Self.verdictTint(row.verdict).opacity(0.16), in: Capsule())
                            .foregroundStyle(Self.verdictTint(row.verdict))
                            .accessibilityIdentifier("\(ModelAX.marketVerdict).\(index)")
                    }
                    Text("Brier \(Self.num(row.brier)) · bázis \(Self.num(row.brierBaseline)) · piac \(row.brierMarket.map { Self.num($0) } ?? "nincs minta") · minták \(row.sampleSize)")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText)
                    Text("Különbség \(Self.signed(row.difference)) (CI \(Self.num(row.ciLow)) … \(Self.num(row.ciHigh))) · log loss \(Self.num(row.logLoss))")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText)
                    Text("Top-1 találat \(row.top1Hits) · Wilson \(Self.percent(row.wilsonLow)) … \(Self.percent(row.wilsonHigh))")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(10)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(row.market), Brier \(Self.num(row.brier)), bázis \(Self.num(row.brierBaseline)), piac \(row.brierMarket.map { Self.num($0) } ?? "nincs minta"), különbség \(Self.signed(row.difference)), megbízhatósági intervallum \(Self.num(row.ciLow))-tól \(Self.num(row.ciHigh))-ig, top-1 találat \(row.top1Hits), Wilson \(Self.percent(row.wilsonLow))-tól \(Self.percent(row.wilsonHigh))-ig, \(Self.verdictLabel(row.verdict))")
                .accessibilityIdentifier("\(ModelAX.marketRow).\(index)")
            }
        }
    }

    // MARK: - Kalibráció

    private var calibrationSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Kalibráció: prediktált vs tényleges", identifier: ModelAX.calibrationSection)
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
                Text("Nincs kalibrációs adat.")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            ForEach(Array(calibration.enumerated()), id: \.element.bucket) { index, row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(row.bucket). csoport")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.primaryText)
                        Spacer()
                        Text("n=\(row.n) · prediktált \(Self.percent(row.predicted)) · tényleges \(Self.percent(row.actual)) · bias \(Self.signedPercent(row.bias))")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    GeometryReader { geo in
                        VStack(spacing: 3) {
                            bar(width: geo.size.width * Self.fraction(row.predicted), color: AppTheme.accent)
                            bar(width: geo.size.width * Self.fraction(row.actual), color: AppTheme.liveGreen)
                        }
                    }
                    .frame(height: 14)
                }
                .padding(10)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(row.bucket). csoport, \(row.n) minta, prediktált \(Self.percent(row.predicted)), tényleges \(Self.percent(row.actual)), bias \(Self.signedPercent(row.bias))")
                .accessibilityIdentifier("\(ModelAX.calibrationRow).\(index)")
            }
        }
    }

    private func bar(width: CGFloat, color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(width: width, height: 5)
            .clipShape(Capsule())
    }

    // MARK: - Lefedettség

    private var coverageSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Napi lefedettségi hiány", identifier: ModelAX.coverageSection)
            Text("Befejezett meccsek vs predikciók piaconként.")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText)
            if coverage.isEmpty {
                Text("Nincs lefedettségi adat.")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            ForEach(Array(coverage.enumerated()), id: \.element.date) { index, row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.date)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    Text("lezárt \(row.finished) · 1X2 \(row.pred1x2) · OU \(row.predOU) · BTTS \(row.predBTTS)")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(8)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(row.date): \(row.finished) lezárt meccs, \(Self.coverageGaps(row).joined(separator: ", "))")
                .accessibilityIdentifier("\(ModelAX.coverageRow).\(index)")
            }
        }
    }

    // MARK: - Value betek

    private var valueBetsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("Value betek", identifier: ModelAX.valueSection)
            Text("A modell valószínűsége meghaladja a piacét (minimum edge: 5%).")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText)
            if valueBets.isEmpty {
                Text("Nincs value bet a mai napra.")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            ForEach(Self.valueBetRows(valueBets)) { entry in
                let index = entry.index
                let row = entry.bet
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(row.home) – \(row.away) · \(row.market)/\(row.outcome)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text("modell \(Self.percent(row.modelProbability)) · piac \(Self.percent(row.marketProbability)) · edge \(Self.percent(row.edge)) · odds \(Self.num(row.odds))")
                        .font(.system(size: 11))
                        .foregroundStyle(AppTheme.secondaryText)
                    if let url = URL(string: row.sourceUrl) {
                        Link("Forrás megnyitása", destination: url)
                            .font(.system(size: 10))
                            .accessibilityLabel("Forrás megnyitása: \(row.sourceUrl)")
                            .accessibilityIdentifier("\(ModelAX.valueSource).\(index)")
                    }
                }
                .padding(10)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(row.home) – \(row.away), \(row.market)/\(row.outcome), modell \(Self.percent(row.modelProbability)), piac \(Self.percent(row.marketProbability)), edge \(Self.percent(row.edge)), odds \(Self.num(row.odds))")
                .accessibilityIdentifier("\(ModelAX.valueRow).\(index)")
            }
        }
    }

    private func sectionTitle(_ title: String, identifier: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AppTheme.primaryText)
            .padding(.top, 6)
            .accessibilityIdentifier(identifier)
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

    private static func fraction(_ value: Double) -> CGFloat {
        CGFloat(min(max(value, 0), 1))
    }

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
                let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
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
