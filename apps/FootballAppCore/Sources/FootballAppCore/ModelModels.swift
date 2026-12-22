import Foundation

/// A modell-értékelő API DTO-i. A dátumokat szövegként tartjuk: a szerver
/// `NaiveDate`-et küld (`YYYY-MM-DD`), amit a kliens nem módosít.
public struct ModelOverviewDTO: Codable, Equatable, Sendable {
    public let modelVersion: String
    public let predictionsTotal: Int
    public let measurementFrom: String
    public let measurementTo: String
    public let markets: Int

    enum CodingKeys: String, CodingKey {
        case modelVersion = "model_version"
        case predictionsTotal = "predictions_total"
        case measurementFrom = "measurement_from"
        case measurementTo = "measurement_to"
        case markets
    }
}

public struct ModelMarketDTO: Codable, Equatable, Sendable {
    public let market: String
    public let sampleSize: Int
    public let brier: Double
    public let brierBaseline: Double
    public let brierMarket: Double?
    public let difference: Double
    public let ciLow: Double
    public let ciHigh: Double
    public let top1Hits: Int
    public let wilsonLow: Double
    public let wilsonHigh: Double
    public let logLoss: Double
    public let verdict: String

    enum CodingKeys: String, CodingKey {
        case market
        case sampleSize = "sample_size"
        case brier
        case brierBaseline = "brier_baseline"
        case brierMarket = "brier_market"
        case difference
        case ciLow = "ci_low"
        case ciHigh = "ci_high"
        case top1Hits = "top1_hits"
        case wilsonLow = "wilson_low"
        case wilsonHigh = "wilson_high"
        case logLoss = "log_loss"
        case verdict
    }
}

public struct ModelCalibrationDTO: Codable, Equatable, Sendable {
    public let bucket: Int
    public let n: Int
    public let predicted: Double
    public let actual: Double
    public let bias: Double

    enum CodingKeys: String, CodingKey {
        case bucket, n, predicted, actual, bias
    }
}

public struct ModelValueBetDTO: Codable, Equatable, Sendable {
    public let matchId: String
    public let home: String
    public let away: String
    public let market: String
    public let outcome: String
    public let modelProbability: Double
    /// Margin nélküli (de-vig) piaci valószínűség: az edge ehhez mér.
    public let marketProbability: Double
    /// Nyers implied valószínűség (`1/odds`), csak összehasonlításhoz.
    public let rawImplied: Double?
    public let edge: Double
    public let odds: Double
    /// Üres, ha a meccshez nincs forrás-rekord.
    public let sourceUrl: String

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case home, away, market, outcome
        case modelProbability = "model_probability"
        case marketProbability = "market_probability"
        case rawImplied = "raw_implied"
        case edge, odds
        case sourceUrl = "source_url"
    }
}

public struct ModelCoverageDTO: Codable, Equatable, Sendable {
    public let date: String
    public let finished: Int
    public let pred1x2: Int
    public let predOU: Int
    public let predBTTS: Int

    enum CodingKeys: String, CodingKey {
        case date, finished
        case pred1x2 = "pred_1x2"
        case predOU = "pred_ou"
        case predBTTS = "pred_btts"
    }
}
