import Foundation

/// S244: verseny-adatlap számolt mutatói. Csak a már megkapott mezőkből
/// számol; a hiány „–", nem kitalált 0. A csapatmérleg pontja és gólkülönbsége
/// a saját adataiból jön, nem a tabellából (az más ablak).
public enum CompetitionPresentation {
    public struct Metric: Equatable, Sendable {
        public let label: String
        public let value: String
        public init(label: String, value: String) {
            self.label = label; self.value = value
        }
    }

    private static let hu = Locale(identifier: "hu_HU")

    public static func metrics(_ info: CompetitionInfo) -> [Metric] {
        let matches = info.matches
        guard matches > 0 else { return [Metric(label: "Meccs", value: "0")] }
        func per(_ value: Int) -> String {
            guard matches > 0 else { return "–" }
            return String(format: "%.2f", locale: hu, Double(value) / Double(matches))
        }
        func pct(_ value: Int) -> String {
            guard matches > 0 else { return "–" }
            return String(format: "%.0f%%", locale: hu, Double(value) * 100.0 / Double(matches))
        }
        var rows = [
            Metric(label: "Meccs", value: "\(matches)"),
            Metric(label: "Gól", value: "\(info.goals)"),
            Metric(label: "Gól / meccs", value: per(info.goals)),
            Metric(label: "BTTS", value: pct(info.bttsMatches)),
            Metric(label: "Hazai győzelem", value: pct(info.homeWins)),
            Metric(label: "Döntetlen", value: pct(info.draws)),
            Metric(label: "Vendég győzelem", value: pct(info.awayWins))
        ]
        let decided = info.homeWins + info.draws + info.awayWins
        if decided > 0 {
            rows.append(Metric(label: "Eredményes", value: "\(decided)/\(matches)"))
        }
        return rows
    }

    /// A csapat saját mérlege: pont (3/1/0) és gólkülönbség előjelesen.
    public static func teamPoints(_ team: CompetitionTeam) -> Int {
        team.wins * 3 + team.draws
    }

    public static func teamGoalDiff(_ team: CompetitionTeam) -> Int {
        team.goalsFor - team.goalsAgainst
    }

    public static func goalDiffText(_ value: Int) -> String {
        value > 0 ? "+\(value)" : "\(value)"
    }
}
