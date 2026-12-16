import Foundation

/// Piaci oddsok bemenete a modell–piac értékszámításhoz (1X2, BTTS, O/U 2.5).
public struct DayQuoteSet: Equatable, Sendable {
    public let home: Double?
    public let draw: Double?
    public let away: Double?
    public let bttsYes: Double?
    public let bttsNo: Double?
    public let over25: Double?
    public let under25: Double?

    public init(home: Double? = nil, draw: Double? = nil, away: Double? = nil,
                bttsYes: Double? = nil, bttsNo: Double? = nil,
                over25: Double? = nil, under25: Double? = nil) {
        self.home = home; self.draw = draw; self.away = away
        self.bttsYes = bttsYes; self.bttsNo = bttsNo
        self.over25 = over25; self.under25 = under25
    }
}

/// Egy meccs legerősebb modell–piac eltérése (a napi kártya value jele).
public struct DayValueSignal: Equatable, Sendable {
    public let market: String
    public let outcome: String
    public let edge: Double
    public let expectedValue: Double
    public let modelProbability: Double
    public let marketProbability: Double
}

public enum DayValueSignalBuilder {
    /// A legjobb, legalább `minEdge` küszöböt elérő piac-kimenetel.
    /// Normalizált (overround nélküli) piaci implied esélyhez hasonlít;
    /// ha bármely szükséges adat hiányzik, nem talál ki jelet.
    public static func bestSignal(model: DayMatchPredictionSummaryDTO,
                                  quotes: DayQuoteSet,
                                  minEdge: Double = 0.03) -> DayValueSignal? {
        var best: DayValueSignal?
        func consider(_ signal: DayValueSignal) {
            guard signal.edge.isFinite, signal.edge >= minEdge else { return }
            if let current = best {
                if signal.edge > current.edge { best = signal }
            } else {
                best = signal
            }
        }
        func pair(_ market: String, _ aOutcome: String, _ aModel: Double?, _ aOdds: Double?,
                  _ bOutcome: String, _ bModel: Double?, _ bOdds: Double?) {
            guard let aModel, let bModel, let aOdds, let bOdds,
                  aOdds > 1, bOdds > 1 else { return }
            let sum = 1 / aOdds + 1 / bOdds
            guard sum > 0 else { return }
            let aMarket = (1 / aOdds) / sum
            let bMarket = (1 / bOdds) / sum
            consider(DayValueSignal(market: market, outcome: aOutcome,
                                    edge: aModel - aMarket,
                                    expectedValue: aModel * aOdds - 1,
                                    modelProbability: aModel, marketProbability: aMarket))
            consider(DayValueSignal(market: market, outcome: bOutcome,
                                    edge: bModel - bMarket,
                                    expectedValue: bModel * bOdds - 1,
                                    modelProbability: bModel, marketProbability: bMarket))
        }
        if let h = model.home, let d = model.draw, let a = model.away,
           let oh = quotes.home, let od = quotes.draw, let oa = quotes.away,
           oh > 1, od > 1, oa > 1 {
            let sum = 1 / oh + 1 / od + 1 / oa
            if sum > 0 {
                let candidates = [
                    ("home", h, oh), ("draw", d, od), ("away", a, oa),
                ]
                for (outcome, probability, odds) in candidates {
                    let marketProbability = (1 / odds) / sum
                    consider(DayValueSignal(market: "1x2", outcome: outcome,
                                            edge: probability - marketProbability,
                                            expectedValue: probability * odds - 1,
                                            modelProbability: probability,
                                            marketProbability: marketProbability))
                }
            }
        }
        if let yes = model.bttsYes {
            pair("btts", "yes", yes, quotes.bttsYes,
                 "no", 1 - yes, quotes.bttsNo)
        }
        if let over = model.over25 {
            pair("ou", "over", over, quotes.over25,
                 "under", 1 - over, quotes.under25)
        }
        return best
    }
}

/// Egy meccs értékjele a napi dashboardhoz (meccsnévvel és azonosítóval).
public struct DayValueMatchSignal: Equatable, Sendable, Identifiable {
    public let matchId: UUID
    public let homeName: String
    public let awayName: String
    public let signal: DayValueSignal
    public var id: UUID { matchId }
}

extension DayValueSignalBuilder {
    /// A nap legerősebb értékjelölt meccsei (edge szerint csökkenő sorrendben).
    public static func topSignals(
        matches: [DayMatch],
        summaries: [UUID: DayMatchPredictionSummaryDTO],
        minEdge: Double = 0.03,
        limit: Int = 3
    ) -> [DayValueMatchSignal] {
        let all: [DayValueMatchSignal] = matches.compactMap { match in
            guard let summary = summaries[match.id] else { return nil }
            let odds = match.odds
            let quotes = DayQuoteSet(
                home: odds?.home, draw: odds?.draw, away: odds?.away,
                bttsYes: odds?.bttsYes, bttsNo: odds?.bttsNo,
                over25: odds?.over25, under25: odds?.under25
            )
            guard let signal = bestSignal(model: summary, quotes: quotes, minEdge: minEdge) else {
                return nil
            }
            return DayValueMatchSignal(
                matchId: match.id, homeName: match.home, awayName: match.away, signal: signal
            )
        }
        return Array(all.sorted { $0.signal.edge > $1.signal.edge }.prefix(max(0, limit)))
    }
}
