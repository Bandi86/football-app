import Foundation

/// A `/v1/match/{id}/analysis` válasz DTO-i (app-reform 2b).
/// Minden mező a szerver által adott érték; hiányzó adat `nil`, nem 0.
public struct MatchAnalysisModelDTO: Decodable, Equatable, Sendable {
    public let modelVersion: String
    public let asOf: Date
    public let quality: String
    public let inputsHash: String
    public let outcomes: Int

    enum CodingKeys: String, CodingKey {
        case modelVersion = "model_version"
        case asOf = "as_of"
        case quality
        case inputsHash = "inputs_hash"
        case outcomes
    }
}

public struct MatchAnalysisPredictionDTO: Decodable, Equatable, Sendable {
    public let modelVersion: String
    public let market: String
    public let outcome: String
    public let line: Double
    public let probability: Double
    public let fairOdds: Double?
    public let edge: Double?
    public let quality: String
    public let inputsHash: String
    public let asOf: Date

    enum CodingKeys: String, CodingKey {
        case modelVersion = "model_version"
        case market, outcome, line, probability, quality
        case fairOdds = "fair_odds"
        case edge
        case inputsHash = "inputs_hash"
        case asOf = "as_of"
    }
}

public struct MatchAnalysisMarketOutcomeDTO: Decodable, Equatable, Sendable, Identifiable {
    public let market: String
    public let outcome: String
    public let line: Double
    public let bestPrice: Double
    public let bookmaker: String
    public let phase: String
    public let sourceCode: String
    public let capturedAt: Date
    public let rawImplied: Double
    public let marketProbability: Double?
    public let modelProbability: Double?
    public let modelFairOdds: Double?
    public let edge: Double?
    public let expectedValue: Double?
    public let groupOverround: Double?

    public var id: String { "\(market)|\(outcome)|\(line)" }

    enum CodingKeys: String, CodingKey {
        case market, outcome, line, bookmaker, phase, edge
        case bestPrice = "best_price"
        case sourceCode = "source_code"
        case capturedAt = "captured_at"
        case rawImplied = "raw_implied"
        case marketProbability = "market_probability"
        case modelProbability = "model_probability"
        case modelFairOdds = "model_fair_odds"
        case expectedValue = "expected_value"
        case groupOverround = "group_overround"
    }
}

public struct MatchAnalysisFormDTO: Decodable, Equatable, Sendable {
    public let home: [FormEntry]
    public let away: [FormEntry]
}

public struct MatchAnalysisH2HDTO: Decodable, Equatable, Sendable {
    public let recent: [HeadToHeadEntry]
    public let summary: H2HSummary?
}

public struct MatchAnalysisPrematchDTO: Decodable, Equatable, Sendable {
    public let home: PrematchStats
    public let away: PrematchStats
}

public struct MatchAnalysisTableDTO: Decodable, Equatable, Sendable {
    public let homePosition: Int?
    public let awayPosition: Int?

    enum CodingKeys: String, CodingKey {
        case homePosition = "home_position"
        case awayPosition = "away_position"
    }
}

public struct MatchAnalysisResponseDTO: Decodable, Equatable, Sendable {
    public let matchId: UUID
    public let kickoffAt: Date
    public let kickoffPrecision: String
    public let status: String
    public let competitionId: UUID
    public let competitionName: String
    public let roundLabel: String?
    public let homeTeamId: UUID
    public let awayTeamId: UUID
    public let homeName: String
    public let awayName: String
    public let homeLogo: String?
    public let awayLogo: String?
    public let homeElo: Double?
    public let awayElo: Double?
    public let homeFt: Int?
    public let awayFt: Int?
    public let homeHt: Int?
    public let awayHt: Int?
    public let referee: String?
    public let model: MatchAnalysisModelDTO?
    public let predictions: [MatchAnalysisPredictionDTO]
    public let marketOutcomes: [MatchAnalysisMarketOutcomeDTO]
    public let form: MatchAnalysisFormDTO
    public let h2h: MatchAnalysisH2HDTO
    public let prematch: MatchAnalysisPrematchDTO
    public let table: MatchAnalysisTableDTO
    public let missing: [String]
    public let generatedAt: Date

    enum CodingKeys: String, CodingKey {
        case matchId = "match_id"
        case kickoffAt = "kickoff_at"
        case kickoffPrecision = "kickoff_precision"
        case status
        case competitionId = "competition_id"
        case competitionName = "competition_name"
        case roundLabel = "round_label"
        case homeTeamId = "home_team_id"
        case awayTeamId = "away_team_id"
        case homeName = "home_name"
        case awayName = "away_name"
        case homeLogo = "home_logo"
        case awayLogo = "away_logo"
        case homeElo = "home_elo"
        case awayElo = "away_elo"
        case homeFt = "home_ft"
        case awayFt = "away_ft"
        case homeHt = "home_ht"
        case awayHt = "away_ht"
        case referee, model, predictions, form, h2h, prematch, table, missing
        case marketOutcomes = "market_outcomes"
        case generatedAt = "generated_at"
    }
}

/// 1X2 modell-összefoglaló a predictions tömbből (hiány esetén nil).
public struct Analysis1X2: Equatable, Sendable {
    public let home: Double
    public let draw: Double
    public let away: Double
    public let fairHome: Double?
    public let fairDraw: Double?
    public let fairAway: Double?
}

public struct AnalysisMarketGroup: Equatable, Sendable, Identifiable {
    public let market: String
    public let line: Double
    public let title: String
    public let outcomes: [MatchAnalysisMarketOutcomeDTO]
    public let overround: Double?
    public var id: String { "\(market)|\(line)" }
}

public enum EdgeStrength: String, Equatable, Sendable {
    case none, negative, neutral, positive, strong
}

public enum AnalysisDisplay {
    public static let marketOrder = [
        "1x2", "dc", "dnb", "btts", "ou", "home_clean_sheet",
        "away_clean_sheet", "odd_even", "exact_score",
    ]

    public static func marketTitle(_ market: String, line: Double? = nil) -> String {
        let base: String
        switch market {
        case "1x2": base = "1X2"
        case "dc": base = "Kétesély"
        case "dnb": base = "Döntetlen nélkül"
        case "btts": base = "Mindkét csapat gólt szerez"
        case "ou": base = "Gólszám"
        case "home_clean_sheet": base = "Hazai kapott gól nélkül"
        case "away_clean_sheet": base = "Vendég kapott gól nélkül"
        case "odd_even": base = "Páros / páratlan"
        case "exact_score": base = "Pontos végeredmény"
        default: base = market
        }
        guard let line, market == "ou" else { return base }
        return "\(base) \(lineText(line))"
    }

    public static func outcomeTitle(_ outcome: String, market: String? = nil) -> String {
        switch outcome {
        case "home": return "Hazai"
        case "draw": return "Döntetlen"
        case "away": return "Vendég"
        case "yes": return "Igen"
        case "no": return "Nem"
        case "over": return "Több"
        case "under": return "Kevesebb"
        case "home_draw": return "1X"
        case "home_away": return "12"
        case "draw_away": return "2X"
        case "odd": return "Páratlan"
        case "even": return "Páros"
        case "other": return "Egyéb"
        default: return outcome
        }
    }

    public static func lineText(_ line: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        return formatter.string(from: NSNumber(value: line)) ?? String(format: "%.1f", line)
    }

    public static func percent(_ value: Double, fractionDigits: Int = 0) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.numberStyle = .percent
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? "\(Int((value * 100).rounded()))%"
    }

    public static func optionalPercent(_ value: Double?) -> String {
        value.map { percent($0) } ?? "—"
    }

    /// Már százalékpontban tárolt érték (pl. H2H BTTS%/O2.5%) formázása.
    /// Nem szorozzuk 100-zal — a `percent` a 0..1 arányokra való.
    public static func percentPoints(_ value: Double, fractionDigits: Int = 0) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return (formatter.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)) + "%"
    }

    public static func decimal(_ value: Double, fractionDigits: Int = 2) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.minimumFractionDigits = fractionDigits
        formatter.maximumFractionDigits = fractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    public static func optionalDecimal(_ value: Double?, fractionDigits: Int = 2) -> String {
        value.map { decimal($0, fractionDigits: fractionDigits) } ?? "—"
    }

    public static func odds(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    public static func signedPercent(_ value: Double, fractionDigits: Int = 1) -> String {
        let text = percent(value, fractionDigits: fractionDigits)
        return value > 0 ? "+\(text)" : text
    }

    public static func edgeText(_ edge: Double?) -> String {
        guard let edge else { return "nincs piaci összevetés" }
        return "\(signedPercent(edge)) edge"
    }

    public static func edgeStrength(_ edge: Double?) -> EdgeStrength {
        guard let edge else { return .none }
        if edge < 0 { return .negative }
        if edge < 0.03 { return .neutral }
        if edge < 0.06 { return .positive }
        return .strong
    }

    public static func missingLabel(_ key: String) -> String {
        switch key {
        case "prediction": return "Modell-előrejelzés"
        case "odds": return "Piaci odds"
        case "form": return "Csapatforma"
        case "h2h": return "Egymás elleni"
        case "prematch": return "Pre-match mutatók"
        case "table": return "Tabella"
        case "insight": return "Research insight"
        default: return key
        }
    }
}

extension MatchAnalysisResponseDTO {
    /// A legfrissebb predikció 1X2 hármasa (csak ha mindhárom megvan).
    public var model1x2: Analysis1X2? {
        guard let version = model?.modelVersion else { return nil }
        func row(_ outcome: String) -> MatchAnalysisPredictionDTO? {
            predictions.first {
                $0.modelVersion == version && $0.market == "1x2" && $0.outcome == outcome
            }
        }
        guard let home = row("home"), let draw = row("draw"), let away = row("away") else {
            return nil
        }
        return Analysis1X2(
            home: home.probability, draw: draw.probability, away: away.probability,
            fairHome: home.fairOdds, fairDraw: draw.fairOdds, fairAway: away.fairOdds
        )
    }

    /// Piaci kimenetelek (market, line) szerint csoportosítva, stabil sorrendben.
    public var marketGroups: [AnalysisMarketGroup] {
        var keys: [(String, Double)] = []
        var byKey: [String: [MatchAnalysisMarketOutcomeDTO]] = [:]
        for outcome in marketOutcomes {
            let key = "\(outcome.market)|\(outcome.line)"
            if byKey[key] == nil { keys.append((outcome.market, outcome.line)) }
            byKey[key, default: []].append(outcome)
        }
        let order = AnalysisDisplay.marketOrder
        keys.sort { a, b in
            let ia = order.firstIndex(of: a.0) ?? order.count
            let ib = order.firstIndex(of: b.0) ?? order.count
            if ia != ib { return ia < ib }
            if a.0 != b.0 { return a.0 < b.0 }
            return a.1 < b.1
        }
        return keys.compactMap { market, line in
            let key = "\(market)|\(line)"
            guard let outcomes = byKey[key] else { return nil }
            return AnalysisMarketGroup(
                market: market,
                line: line,
                title: AnalysisDisplay.marketTitle(market, line: line),
                outcomes: outcomes,
                overround: outcomes.compactMap(\.groupOverround).first
            )
        }
    }

    /// Pozitív edge-pel rendelkező kimenetelek, edge szerint csökkenő sorrendben.
    public func valueOutcomes(minEdge: Double = 0.03) -> [MatchAnalysisMarketOutcomeDTO] {
        marketOutcomes
            .filter { ($0.edge ?? -.infinity) >= minEdge }
            .sorted { ($0.edge ?? 0) > ($1.edge ?? 0) }
    }

    public var missingLabels: [String] {
        missing.map(AnalysisDisplay.missingLabel)
    }
}
