import Foundation

/// S248: a Kitti Bot döntési láncának olvasója. A szerver notes mezőjéből
/// dolgozik — nem számol újra, nem módosít kockázati szabályt. A hiányzó
/// érték nil, nem kitalált 0; a régi napok notes-e Brier nélkül is érvényes.
public struct KittiBotDecision: Equatable, Sendable {
    public let candidates: Int?
    public let portfolio: Double?
    public let lastProfit: Double?
    public let drawdown: Double?
    public let stakeMultiplier: Double?
    public let maxSlips: Int?
    public let exposure: Double?
    public let experiment: Bool
    public let modelBrier: Double?
    public let marketBrier: Double?
    public let ruleVersion: String?

    public init(
        candidates: Int?, portfolio: Double?, lastProfit: Double?, drawdown: Double?,
        stakeMultiplier: Double?, maxSlips: Int?, exposure: Double?, experiment: Bool,
        modelBrier: Double?, marketBrier: Double?, ruleVersion: String?
    ) {
        self.candidates = candidates
        self.portfolio = portfolio
        self.lastProfit = lastProfit
        self.drawdown = drawdown
        self.stakeMultiplier = stakeMultiplier
        self.maxSlips = maxSlips
        self.exposure = exposure
        self.experiment = experiment
        self.modelBrier = modelBrier
        self.marketBrier = marketBrier
        self.ruleVersion = ruleVersion
    }

    public init(notes: String) {
        var fields: [String: String] = [:]
        for part in notes.split(separator: " ") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 {
                fields[String(pair[0])] = String(pair[1])
            }
        }
        func int(_ key: String) -> Int? { fields[key].flatMap(Int.init) }
        func double(_ key: String) -> Double? { fields[key].flatMap(Double.init) }

        self.candidates = int("candidates")
        self.portfolio = double("portfolio")
        self.lastProfit = double("last_profit")
        self.drawdown = double("drawdown")
        self.stakeMultiplier = double("stake_mult")
        self.maxSlips = int("max_slips")
        self.exposure = double("exposure")
        self.experiment = fields["experiment"] == "true"
        self.modelBrier = double("model_brier")
        self.marketBrier = double("market_brier")
        self.ruleVersion = fields["rule"]
    }

    /// Melyik kockázati ág döntött. A drawdown és a mérési kapu megelőzi
    /// a portfólió-növekedési ágat — pontosan úgy, mint a szerveren.
    public var activeBranch: String {
        let dd = drawdown ?? 0
        let mult = stakeMultiplier ?? 1
        if dd >= 0.30 { return "Súlyos drawdown védelem" }
        if dd >= 0.20 { return "Drawdown védelem" }
        if mult < 0.99 { return "Mérési biztonsági kapu" }
        if let p = portfolio, let start = KittiBotPresentation.startPortfolio, p > start {
            if let profit = lastProfit, profit > 0 { return "Nyerés utáni emelés" }
            return "Portfólió növekedés"
        }
        return "Alap szabály"
    }

    /// Magyarázat a felhasználónak — miért pont ez az ág lett választva.
    public var branchExplanation: String {
        switch activeBranch {
        case "Mérési biztonsági kapu":
            var text = "Az 1X2 modell az elmúlt 30 napban rosszabb Brier-pontszámot ért el a piacnál, ezért a szabály fél tétet és egy szelvényt enged — ez felülírja a nyerés utáni emelést."
            if let model = modelBrier, let market = marketBrier {
                text += " Modell \(KittiBotPresentation.num(model, digits: 3)) · piac \(KittiBotPresentation.num(market, digits: 3))."
            }
            return text
        case "Súlyos drawdown védelem":
            return "A portfólió 30%-ot esett a csúcshoz képest: a tét 30%-ra van vágva, új piac nélkül."
        case "Drawdown védelem":
            return "A portfólió 20%-ot esett a csúcshoz képest: a tét felére van vágva, új piac nélkül."
        case "Nyerés utáni emelés":
            return "A portfólió az induló érték felett van és az utolsó szelvény nyert: több szelvény és kísérleti piac engedélyezett."
        case "Portfólió növekedés":
            return "A portfólió az induló érték felett van: két szelvény engedélyezett, kísérlet nélkül."
        default:
            return "A portfólió még az induló értéknél: egy szelvény, alap kockázattal."
        }
    }
}

public enum KittiBotPresentation {
    public static let startPortfolio: Double? = 5_000

    private static let hu = Locale(identifier: "hu_HU")

    public static func num(_ value: Double, digits: Int = 2) -> String {
        String(format: "%.\(digits)f", locale: hu, value)
    }

    public static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", locale: hu, value * 100)
    }

    public static func money(_ value: Double) -> String {
        String(format: "%.0f", locale: hu, value)
    }

    /// A piac és a kiválasztás emberi nyelven, a vonallal együtt.
    /// A „ou under 2.5" így „2,5 gól alatt (under)" lesz — nem rejtélyes kód.
    public static func marketLabel(_ leg: KittiBotLegDTO) -> String {
        let market = leg.market.lowercased()
        let outcome = leg.outcome.lowercased()
        let line = num(leg.line, digits: 1)

        if market.contains("ou") || market.contains("over_under") || market.contains("total") {
            if outcome.contains("under") { return "\(line) gól alatt (under)" }
            if outcome.contains("over") { return "\(line) gól felett (over)" }
        }
        if market.contains("1x2") || market == "ml" {
            switch outcome {
            case "home": return "Hazai győzelem (1)"
            case "draw": return "Döntetlen (X)"
            case "away": return "Vendég győzelem (2)"
            default: break
            }
        }
        if market.contains("btts") || market.contains("both") {
            if outcome.contains("yes") { return "Gól mindkét csapatnál: igen" }
            if outcome.contains("no") { return "Gól mindkét csapatnál: nem" }
        }
        let base = "\(leg.market) · \(leg.outcome)"
        return leg.line > 0 ? "\(base) \(line)" : base
    }

    /// Egy kiválasztás rövid indoklása a modell és a piac viszonyáról.
    public static func selectionSummary(_ leg: KittiBotLegDTO) -> String {
        let p = percent(leg.modelProbability)
        let edge = leg.edge >= 0 ? "+\(percent(leg.edge))" : percent(leg.edge)
        return "Modell \(p) · piac \(percent(1 / leg.odds)) · edge \(edge)"
    }

    public struct StakeStep: Equatable, Sendable {
        public let label: String
        public let value: String
        public let detail: String?
        public init(label: String, value: String, detail: String? = nil) {
            self.label = label; self.value = value; self.detail = detail
        }
    }

    /// A tét számításának lépései a rögzített szelvény és a döntési lánc alapján.
    /// Nem számol új Kelly-t: a szerver által rögzített értékeket mutatja sorrendben.
    public static func stakeSteps(
        slip: KittiBotSlipDTO,
        decision: KittiBotDecision
    ) -> [StakeStep] {
        var steps: [StakeStep] = [
            StakeStep(label: "Nyers Kelly", value: percent(slip.kellyRaw),
                      detail: "modell értéke a piaci odds felett"),
            StakeStep(label: "Kockázati tört", value: percent(slip.kellyFraction),
                      detail: "a nyers Kelly 20%-a")
        ]
        if let portfolio = decision.portfolio {
            let beforeFloor = portfolio * slip.kellyFraction
            steps.append(StakeStep(
                label: "Portfólió × tört",
                value: money(beforeFloor),
                detail: "\(money(portfolio)) × \(percent(slip.kellyFraction))"
            ))
            // 2026-12-01.1: a biztonsági szorzó a minimum ELŐTT lép érvénybe.
            let multiplier = decision.stakeMultiplier ?? 1.0
            let afterGate = beforeFloor * multiplier
            if multiplier < 0.99 {
                steps.append(StakeStep(
                    label: "Biztonsági kapu",
                    value: "×\(num(multiplier, digits: 2))",
                    detail: decision.activeBranch
                ))
            }
            // A minimum max(200, portfólió × 5%), de legfeljebb 10%.
            let floor = min(max(200.0, portfolio * 0.05), portfolio * 0.10)
            let floored = max(afterGate, floor)
            if floored > afterGate {
                steps.append(StakeStep(label: "Szabályi minimum", value: money(floored),
                                       detail: "minimum = max(200, portfólió × 5%), legfeljebb 10%"))
            }
        }
        steps.append(StakeStep(label: "Végeredmény", value: money(slip.stake),
                               detail: "a rögzített tét"))
        return steps
    }

    /// A szerver reason mezőjének strukturált felbontása. A régi napok
    /// rövidebb szövegéből csak a felismerhető mezők kerülnek be.
    public static func selectionFacts(_ reason: String) -> [(label: String, value: String)] {
        var facts: [(String, String)] = []
        let parts = reason.split(separator: ",").map(String.init)
        for raw in parts {
            let part = raw.trimmingCharacters(in: .whitespaces)
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 {
                let key = String(pair[0]).trimmingCharacters(in: .whitespaces)
                let value = String(pair[1]).trimmingCharacters(in: .whitespaces)
                if key.hasPrefix("model ") {
                    let version = key.dropFirst("model ".count).split(separator: " ").first ?? ""
                    facts.append(("Modell", String(version)))
                    continue
                }
                let label: String
                switch key {
                case "p": label = "Nyers p"
                case "p_cal": label = "Kalibrált p"
                case "odds": label = "Odds"
                case "edge": label = "Edge"
                case "sources": label = "Forrás"
                default: label = key
                }
                facts.append((label, value))
            } else if part.hasPrefix("model ") {
                facts.append(("Modell", String(part.dropFirst("model ".count))))
            }
        }
        return facts
    }
}
