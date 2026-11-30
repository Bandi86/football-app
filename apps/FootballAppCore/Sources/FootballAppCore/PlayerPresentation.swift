import Foundation

/// S245: játékosadatlap számolt összesítői. A rating és az eseményperc a
/// forrásban opcionális — a hiány nem 0, hanem „–". A statisztikákat
/// statKey szerint csoportosítjuk, meccsenkénti értékek nélkül is használva.
public enum PlayerPresentation {
    public struct Metric: Equatable, Sendable {
        public let label: String
        public let value: String
        public init(label: String, value: String) { self.label = label; self.value = value }
    }

    public struct StatGroup: Equatable, Sendable {
        public let key: String
        public let text: String
        public let matches: Int
        public init(key: String, text: String, matches: Int) {
            self.key = key; self.text = text; self.matches = matches
        }
    }

    private static let hu = Locale(identifier: "hu_HU")

    private static func num(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.2f", locale: hu, v)
    }

    public static func metrics(_ feed: PlayerFeed) -> [Metric] {
        let apps = feed.appearances
        let ratings = apps.compactMap { $0.rating }
        let rating: String
        if ratings.isEmpty { rating = "–" }
        else {
            rating = String(format: "%.2f", locale: hu,
                            ratings.reduce(0, +) / Double(ratings.count))
        }
        let goals = feed.incidents.filter {
            $0.incidentType.lowercased().contains("goal") && $0.playerName != nil
        }.count
        let cards = feed.incidents.filter {
            let t = $0.incidentType.lowercased()
            return t.contains("yellow") || t.contains("red") || t.contains("card")
        }.count
        return [
            Metric(label: "Fellépés", value: "\(apps.count)"),
            Metric(label: "Átlag értékelés", value: rating),
            Metric(label: "Rögzített gól", value: "\(goals)"),
            Metric(label: "Lap", value: "\(cards)")
        ]
    }

    /// StatKey szerinti átlag, a rendelkezésre álló meccsek számával.
    public static func statGroups(_ stats: [PlayerStat]) -> [StatGroup] {
        let keys = Array(Set(stats.map(\.statKey))).sorted()
        return keys.compactMap { key in
            let values = stats.filter { $0.statKey == key }.compactMap(\.value)
            guard !values.isEmpty else { return nil }
            let avg = values.reduce(0, +) / Double(values.count)
            return StatGroup(key: key, text: num(avg), matches: values.count)
        }
    }
}
