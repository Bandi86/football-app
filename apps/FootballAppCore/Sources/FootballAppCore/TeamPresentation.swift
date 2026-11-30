import Foundation

/// S246: csapatadatlap számolt mutatói. A mérleg a forrásban megadott
/// meccsekből jön; a hiány „–", nem kitalált 0. A százalékok a lejátszott
/// meccsekhez viszonyítanak, nem a teljes szezonhoz.
public enum TeamPresentation {
    public struct Metric: Equatable, Sendable {
        public let label: String
        public let value: String
        public init(label: String, value: String) { self.label = label; self.value = value }
    }

    private static let hu = Locale(identifier: "hu_HU")

    private static func num(_ v: Double) -> String {
        String(format: "%.2f", locale: hu, v)
    }

    private static func pct(_ value: Int, _ total: Int) -> String {
        guard total > 0 else { return "–" }
        return String(format: "%.0f%%", locale: hu, Double(value) * 100.0 / Double(total))
    }

    public static func metrics(_ info: TeamInfo) -> [Metric] {
        let played = info.played
        let gd = info.goalsFor - info.goalsAgainst
        return [
            Metric(label: "Mérkőzés", value: "\(played)"),
            Metric(label: "Pont", value: "\(info.wins * 3 + info.draws)"),
            Metric(label: "Győzelem", value: pct(info.wins, played)),
            Metric(label: "Döntetlen", value: pct(info.draws, played)),
            Metric(label: "Vereség", value: pct(info.losses, played)),
            Metric(label: "Gól / meccs", value: played > 0 ? num(Double(info.goalsFor) / Double(played)) : "–"),
            Metric(label: "Kapott gól / meccs", value: played > 0 ? num(Double(info.goalsAgainst) / Double(played)) : "–"),
            Metric(label: "Gólkülönbség", value: gd > 0 ? "+\(gd)" : "\(gd)")
        ]
    }
}
