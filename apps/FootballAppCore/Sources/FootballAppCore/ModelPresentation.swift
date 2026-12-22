import Foundation

/// A Modell oldal értelmező rétege: a nyers `/v1/model/*` DTO-kból olyan
/// mondatokat és rangsorokat készít, amelyek a nézetben csak megjelennek.
///
/// 2026-12-21 (M1): a felülvizsgálat kimutatta, hogy az oldal számokat mutat,
/// de nem mondja meg, mit jelentenek. Ez a típus adja az állapot-sáv szövegét,
/// a piacok sorrendjét és a kalibráció/lefedettség összegzését.
public enum ModelPresentation {

    // MARK: - Állapot

    public enum Tone: Equatable, Sendable {
        /// A modell a piacot is veri.
        case good
        /// A modell a bázisnál jobb, de a piacnál nem.
        case mixed
        /// Nincs előny, vagy rosszabb a bázisnál.
        case bad
        /// Nincs mérés.
        case unknown
    }

    public struct Status: Equatable, Sendable {
        public let title: String
        public let detail: String
        public let tone: Tone
        public let beatingMarket: Int
        public let measured: Int
    }

    /// Állapot-mondat a mért piacok verdiktjeiből.
    public static func status(markets: [ModelMarketDTO]) -> Status {
        guard !markets.isEmpty else {
            return Status(
                title: "Nincs mérés",
                detail: "A modellhez még nincs kiértékelt mérés. A mérés a lezárt meccsek után készül.",
                tone: .unknown,
                beatingMarket: 0,
                measured: 0
            )
        }
        let beating = markets.filter { $0.verdict == "beats_baseline_and_market" }
        let beatsBaseline = markets.filter {
            $0.verdict == "beats_baseline_and_market" || $0.verdict == "beats_baseline_loses_to_market"
        }
        let title: String
        let tone: Tone
        if beating.count == markets.count {
            title = "A modell minden mért piacon jobb a piacnál"
            tone = .good
        } else if !beatsBaseline.isEmpty {
            title = beating.isEmpty
                ? "A modell jobb a bázisnál, de a piacnál nem"
                : "A modell a piacot csak részben veri"
            tone = .mixed
        } else {
            title = "A modell nem mutat előnyt a bázishoz képest"
            tone = .bad
        }
        let worst = worstMarket(markets)
        var detail = "\(markets.count) mért piac, ebből \(beating.count) veri a piacot."
        if let worst {
            detail += " A legnagyobb rés a \(worst.market.uppercased()) piacon: a modell Brier-ja "
                + format(worst.brier) + ", a piacé "
                + (worst.brierMarket.map(format) ?? "nincs minta") + "."
        }
        return Status(
            title: title,
            detail: detail,
            tone: tone,
            beatingMarket: beating.count,
            measured: markets.count
        )
    }

    /// Az a mért piac, ahol a modell a legjobban elmarad a piactól.
    public static func worstMarket(_ markets: [ModelMarketDTO]) -> ModelMarketDTO? {
        markets
            .filter { $0.brierMarket != nil }
            .max { gapToMarket($0) < gapToMarket($1) }
    }

    /// A modell Brier-ja mínusz a piacé. Pozitív: a piac jobb (kisebb Brier).
    public static func gapToMarket(_ row: ModelMarketDTO) -> Double {
        guard let market = row.brierMarket else { return 0 }
        return row.brier - market
    }

    /// A modell Brier-ja mínusz a bázisé. Negatív: a modell jobb.
    public static func gapToBaseline(_ row: ModelMarketDTO) -> Double {
        row.brier - row.brierBaseline
    }

    /// Piacok sorrendje: elöl, ahol a modell a legközelebb van a piacéhoz.
    public static func rankedMarkets(_ markets: [ModelMarketDTO]) -> [ModelMarketDTO] {
        markets.sorted { lhs, rhs in
            let left = lhs.brierMarket == nil ? Double.greatestFiniteMagnitude : gapToMarket(lhs)
            let right = rhs.brierMarket == nil ? Double.greatestFiniteMagnitude : gapToMarket(rhs)
            if left == right { return lhs.market < rhs.market }
            return left < right
        }
    }

    // MARK: - Kalibráció

    public struct CalibrationSummary: Equatable, Sendable {
        /// Súlyozott eltérés: tényleges mínusz jósolt, minden mintára.
        public let weightedBias: Double
        /// A legnagyobb abszolút eltérésű sáv (legalább `minSamples` mintával).
        public let worstBucket: ModelCalibrationDTO?
        public let samples: Int
    }

    public static func calibrationSummary(
        _ rows: [ModelCalibrationDTO],
        minSamples: Int = 30
    ) -> CalibrationSummary {
        let samples = rows.reduce(0) { $0 + $1.n }
        let weighted = samples == 0
            ? 0
            : rows.reduce(0.0) { $0 + $1.bias * Double($1.n) } / Double(samples)
        let eligible = rows.filter { $0.n >= minSamples }
        let worst = eligible.max { abs($0.bias) < abs($1.bias) }
        return CalibrationSummary(weightedBias: weighted, worstBucket: worst, samples: samples)
    }

    /// Egy mondat a kalibrációról: melyik sávban téved legtöbbet a modell.
    public static func calibrationSentence(_ summary: CalibrationSummary) -> String {
        guard let worst = summary.worstBucket else {
            return "Nincs elég minta a sávokhoz."
        }
        let direction = worst.bias > 0 ? "alábecsül" : "felülbecsül"
        return "A modell a \(worst.bucket). sávban \(direction): "
            + "jósolt " + percent(worst.predicted) + ", tényleges " + percent(worst.actual)
            + " (n=\(worst.n))."
    }

    // MARK: - Lefedettség

    public struct CoverageSummary: Equatable, Sendable {
        public let finished: Int
        public let predicted: Int
        public let days: Int
        /// Hány napon nincs egyetlen predikció sem.
        public let emptyDays: Int
        public let rate: Double
    }

    public static func coverageSummary(_ rows: [ModelCoverageDTO]) -> CoverageSummary {
        let finished = rows.reduce(0) { $0 + $1.finished }
        let predicted = rows.reduce(0) { $0 + $1.pred1x2 }
        let empty = rows.filter { $0.finished > 0 && $0.pred1x2 == 0 }.count
        let rate = finished == 0 ? 0 : Double(min(predicted, finished)) / Double(finished)
        return CoverageSummary(
            finished: finished,
            predicted: predicted,
            days: rows.count,
            emptyDays: empty,
            rate: rate
        )
    }

    /// Lefedettségi arány egy napra (1X2 predikció / lezárt meccs).
    public static func coverageRate(_ row: ModelCoverageDTO) -> Double {
        guard row.finished > 0 else { return 0 }
        return Double(min(row.pred1x2, row.finished)) / Double(row.finished)
    }

    // MARK: - Formázás

    public static func format(_ value: Double) -> String {
        String(format: "%.3f", value)
    }

    public static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }

    public static func signedPercent(_ value: Double) -> String {
        String(format: value >= 0 ? "+%.1f%%" : "−%.1f%%", abs(value) * 100)
    }
}
