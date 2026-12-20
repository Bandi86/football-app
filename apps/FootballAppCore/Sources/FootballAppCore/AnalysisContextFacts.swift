import Foundation

public enum AnalysisContextFactKind: String, Equatable, Sendable {
    case elo, table, form, goals, xg, h2h

    public var symbol: String {
        switch self {
        case .elo: return "chart.line.uptrend.xyaxis"
        case .table: return "tablecells"
        case .form: return "circle.grid.3x3"
        case .goals: return "soccerball"
        case .xg: return "scope"
        case .h2h: return "arrow.left.arrow.right"
        }
    }
}

public struct AnalysisContextFact: Equatable, Sendable, Identifiable {
    public let kind: AnalysisContextFactKind
    public let title: String
    public let detail: String
    public var id: String { kind.rawValue }
}

public enum AnalysisContextBuilder {
    public static func facts(from analysis: MatchAnalysisResponseDTO) -> [AnalysisContextFact] {
        var facts: [AnalysisContextFact] = []
        if let home = analysis.homeElo, let away = analysis.awayElo {
            let diff = abs(home - away)
            if diff >= 1 {
                let side = home > away ? analysis.homeName : analysis.awayName
                facts.append(AnalysisContextFact(
                    kind: .elo, title: "Elo-erőviszony",
                    detail: "\(side) +\(Int(diff.rounded())) pont"
                ))
            }
        }
        if let hp = analysis.table.homePosition, let ap = analysis.table.awayPosition {
            facts.append(AnalysisContextFact(
                kind: .table, title: "Tabellahelyzet",
                detail: "\(analysis.homeName) \(hp). · \(analysis.awayName) \(ap). hely"
            ))
        }
        let homeForm = analysis.form.home.map(\.outcome)
        let awayForm = analysis.form.away.map(\.outcome)
        if !homeForm.isEmpty || !awayForm.isEmpty {
            let points: ([String]) -> Int = { list in
                list.reduce(0) { sum, outcome in
                    switch outcome.uppercased() {
                    case "W": return sum + 3
                    case "D": return sum + 1
                    default: return sum
                    }
                }
            }
            facts.append(AnalysisContextFact(
                kind: .form, title: "Forma (utolsó 5)",
                detail: "\(analysis.homeName) \(points(homeForm)) pont · \(analysis.awayName) \(points(awayForm)) pont"
            ))
        }
        let hg = analysis.prematch.home.goalsForAvg
        let ag = analysis.prematch.away.goalsForAvg
        if hg != nil || ag != nil {
            facts.append(AnalysisContextFact(
                kind: .goals, title: "Gólátlag a formában",
                detail: "\(analysis.homeName) \(AnalysisDisplay.optionalDecimal(hg)) · \(analysis.awayName) \(AnalysisDisplay.optionalDecimal(ag))"
            ))
        }
        let hx = analysis.prematch.home.xgForAvg
        let ax = analysis.prematch.away.xgForAvg
        if hx != nil || ax != nil {
            facts.append(AnalysisContextFact(
                kind: .xg, title: "xG-átlag a formában",
                detail: "\(analysis.homeName) \(AnalysisDisplay.optionalDecimal(hx)) · \(analysis.awayName) \(AnalysisDisplay.optionalDecimal(ax))"
            ))
        }
        if let summary = analysis.h2h.summary, summary.matches > 0 {
            var parts = ["\(summary.matches) meccs"]
            if let goals = summary.totalGoals { parts.append("\(goals) gól") }
            if let btts = summary.bttsPct { parts.append("BTTS \(AnalysisDisplay.percentPoints(btts, fractionDigits: 0))") }
            if let over = summary.over25Pct { parts.append("O2.5 \(AnalysisDisplay.percentPoints(over, fractionDigits: 0))") }
            facts.append(AnalysisContextFact(
                kind: .h2h, title: "Egymás ellen",
                detail: parts.joined(separator: " · ")
            ))
        }
        return facts
    }
}
