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
    /// Kiesési okok darabszámban (2026-12-21). Régi napokon nil.
    public let pool: Int?
    public let rejectedEdge: Int?
    public let rejectedOdds: Int?
    public let rejectedMarket: Int?
    public let rejectedNonCore: Int?
    /// Hány láb ment át az edge/odds kapun.
    public let passed: Int?
    public let combos: Int?
    public let bestEdge: Double?

    public init(
        candidates: Int?, portfolio: Double?, lastProfit: Double?, drawdown: Double?,
        stakeMultiplier: Double?, maxSlips: Int?, exposure: Double?, experiment: Bool,
        modelBrier: Double?, marketBrier: Double?, ruleVersion: String?,
        pool: Int? = nil, rejectedEdge: Int? = nil, rejectedOdds: Int? = nil,
        rejectedMarket: Int? = nil, rejectedNonCore: Int? = nil, passed: Int? = nil,
        combos: Int? = nil, bestEdge: Double? = nil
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
        self.pool = pool
        self.rejectedEdge = rejectedEdge
        self.rejectedOdds = rejectedOdds
        self.rejectedMarket = rejectedMarket
        self.rejectedNonCore = rejectedNonCore
        self.passed = passed
        self.combos = combos
        self.bestEdge = bestEdge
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
        self.pool = int("pool")
        self.rejectedEdge = int("rej_edge")
        self.rejectedOdds = int("rej_odds")
        self.rejectedMarket = int("rej_market")
        self.rejectedNonCore = int("rej_non_core")
        self.passed = int("passed")
        self.combos = int("combos")
        self.bestEdge = double("best_edge")
    }

    /// A nap kiesési okai emberi sorrendben, csak a nem nulla darabszámmal.
    /// Üres lista, ha a szerver a régi notes-formátumot küldi.
    public var rejectionFacts: [(label: String, count: Int)] {
        var facts: [(String, Int)] = []
        if let n = rejectedEdge, n > 0 { facts.append(("edge a küszöb alatt", n)) }
        if let n = rejectedOdds, n > 0 { facts.append(("odds a sávon kívül", n)) }
        if let n = rejectedNonCore, n > 0 { facts.append(("nem core piac (kísérleti)", n)) }
        if let n = rejectedMarket, n > 0 { facts.append(("tiltott piac (BTTS)", n)) }
        return facts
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
        // 2026-12-21: a modell által számolt piacok emberi neve.
        if market == "dc" || market.contains("double") {
            switch outcome {
            case "home_draw", "1x": return "Hazai vagy döntetlen (1X)"
            case "draw_away", "x2": return "Döntetlen vagy vendég (X2)"
            case "home_away", "12": return "Hazai vagy vendég (12)"
            default: break
            }
        }
        if market == "dnb" {
            if outcome == "home" { return "Hazai győzelem, döntetlen nélkül" }
            if outcome == "away" { return "Vendég győzelem, döntetlen nélkül" }
        }
        if market == "odd_even" {
            if outcome == "odd" { return "Páratlan számú gól" }
            if outcome == "even" { return "Páros számú gól" }
        }
        if market == "home_clean_sheet" {
            if outcome == "yes" { return "Hazai kapott gól nélkül" }
            if outcome == "no" { return "Hazai kap be gólt" }
        }
        if market == "away_clean_sheet" {
            if outcome == "yes" { return "Vendég kapott gól nélkül" }
            if outcome == "no" { return "Vendég kap be gólt" }
        }
        let base = "\(leg.market) · \(leg.outcome)"
        return leg.line > 0 ? "\(base) \(line)" : base
    }

    /// Egy kiválasztás rövid indoklása a modell és a piac viszonyáról.
    public static func selectionSummary(_ leg: KittiBotLegDTO) -> String {
        let p = percent(leg.modelProbability)
        let edge = leg.edge >= 0 ? "+\(percent(leg.edge))" : percent(leg.edge)
        // A `piac` itt a nyers implied (a bukméker marginját is tartalmazza);
        // az edge már a fair, margin nélküli p-hoz mért érték.
        return "Modell \(p) · nyers implied \(percent(1 / leg.odds)) · edge \(edge)"
    }

    /// A nap állapota emberi címként.
    public static func statusTitle(_ status: String) -> String {
        switch status {
        case "ready": return "Fogadás van"
        case "no_bet": return "Nincs fogadás"
        case "settled": return "Lezárva"
        case "no_day": return "Nincs döntés"
        default: return status
        }
    }

    /// Miért ez a napállapot — a szerver döntési láncából, nem kitalált szöveg.
    public static func statusExplanation(
        status: String,
        decision: KittiBotDecision,
        slips: [KittiBotSlipWithSettlementDTO],
        dayProfit: Double
    ) -> String {
        switch status {
        case "no_bet":
            var text = "A modell a piac alatt van, ezért ma nincs fogadás — ez helyes döntés, nem hiba."
            let facts = decision.rejectionFacts
            let actionable = facts.filter {
                $0.label.hasPrefix("edge") || $0.label.hasPrefix("odds")
            }
            if let passed = decision.passed, passed > 0, decision.combos == 0 {
                // Ez a mai mért eset: van átmenő láb, de nincs érvényes
                // kombináció — a szűk keresztmetszet a kombinált sáv.
                text += " \(passed) láb átment az edge/odds kapun, de nem lett érvényes kombináció (3,00–5,00 sáv)."
            } else if let top = actionable.max(by: { $0.count < $1.count }) {
                text += " A legtöbb jelölt kiesett: \(top.label) (\(top.count) db)."
            }
            if let best = decision.bestEdge {
                text += " A nap legjobb edge-e \(signedPercent(best)) — a küszöb 6%."
            }
            return text
        case "ready":
            let stake = slips.reduce(0.0) { $0 + $1.slip.stake }
            return "\(slips.count) szelvény, össztét \(money(stake)), a nap exponálása a szabályon belül."
        case "settled":
            let settled = slips.filter { $0.status == "settled" }
            let won = settled.filter { $0.payout > 0 }.count
            return "A nap lezárva: \(settled.count) szelvényből \(won) nyert, napi eredmény \(signedMoney(dayProfit))."
        case "no_day":
            return "Erre a napra még nem futott a generálás, ezért nincs döntés."
        default:
            return "A nap állapota: \(status)."
        }
    }

    /// Egy szelvény eredménye szövegesen: nyert / vesztett / nyitott / érvénytelen.
    public static func slipResult(_ item: KittiBotSlipWithSettlementDTO) -> String {
        if item.status != "settled" {
            return "nyitott"
        }
        if item.effectiveOdds == 1.0 && item.payout > 0 {
            return "érvénytelen (tét vissza)"
        }
        return item.payout > 0 ? "nyert" : "vesztett"
    }

    public static func signedMoney(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + money(abs(value))
    }

    public static func signedPercent(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + percent(abs(value))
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
