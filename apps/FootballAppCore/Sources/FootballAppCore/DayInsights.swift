import Foundation

/// Napi áttekintés és determinisztikus „érdekességek” a meglévő DayMatch
/// mezőkből (2026-12-16, app-reform 3a). Nem talál ki adatot: csak azt
/// használja, ami a napi feedben tényleg megvan.
public enum DayInsightKind: String, Equatable, Sendable {
    case liveNow, nextKickoff, eloGap, marketDepth

    public var symbol: String {
        switch self {
        case .liveNow: return "dot.radiowaves.left.and.right"
        case .nextKickoff: return "clock"
        case .eloGap: return "chart.line.uptrend.xyaxis"
        case .marketDepth: return "percent"
        }
    }
}

public struct DayInsight: Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: DayInsightKind
    public let matchId: UUID
    public let title: String
    public let detail: String
}

public struct DayOverview: Equatable, Sendable {
    public let total: Int
    public let live: Int
    public let upcoming: Int
    public let finished: Int
    public let withOdds: Int
    public let withModel: Int
    public let valueCandidates: Int
    public let insights: [DayInsight]
}

public enum DayOverviewBuilder {
    public static func build(matches: [DayMatch], now: Date = Date(),
                             summaries: [UUID: DayMatchPredictionSummaryDTO] = [:]) -> DayOverview {
        let liveStatuses: Set<String> = ["live", "halftime"]
        let upcomingStatuses: Set<String> = ["scheduled", "confirmed"]
        let finishedStatuses: Set<String> = ["finished", "awarded"]
        let upcomingGrace: TimeInterval = 5 * 60

        let liveMatches = matches.filter { liveStatuses.contains($0.status) }
        let upcomingMatches = matches.filter {
            upcomingStatuses.contains($0.status)
                && $0.kickoffAt > now.addingTimeInterval(-upcomingGrace)
        }
        let finishedCount = matches.filter { finishedStatuses.contains($0.status) }.count
        let withOdds = matches.filter { $0.hasOdds }.count
        let withModel = matches.filter { summaries[$0.id] != nil }.count
        let valueCandidates = matches.filter { match in
            guard let summary = summaries[match.id] else { return false }
            let odds = match.odds
            let quotes = DayQuoteSet(home: odds?.home, draw: odds?.draw, away: odds?.away,
                                     bttsYes: odds?.bttsYes, bttsNo: odds?.bttsNo,
                                     over25: odds?.over25, under25: odds?.under25)
            return DayValueSignalBuilder.bestSignal(model: summary, quotes: quotes) != nil
        }.count

        var insights: [DayInsight] = []
        if !liveMatches.isEmpty {
            let first = liveMatches.sorted { ($0.kickoffAt, $0.id) < ($1.kickoffAt, $1.id) }[0]
            insights.append(DayInsight(
                id: "live-\(first.id.uuidString)",
                kind: .liveNow,
                matchId: first.id,
                title: "Élőben most",
                detail: liveMatches.count == 1
                    ? "\(first.home) – \(first.away)"
                    : "\(liveMatches.count) élő meccs · \(first.home) – \(first.away)"
            ))
        }
        if let next = upcomingMatches.sorted(by: { ($0.kickoffAt, $0.id) < ($1.kickoffAt, $1.id) }).first {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "hu_HU")
            formatter.dateFormat = "HH:mm"
            insights.append(DayInsight(
                id: "next-\(next.id.uuidString)",
                kind: .nextKickoff,
                matchId: next.id,
                title: "Következő kezdés",
                detail: "\(formatter.string(from: next.kickoffAt)) · \(next.home) – \(next.away)"
            ))
        }
        let withElo = matches.compactMap { match -> (DayMatch, Double)? in
            guard let h = match.homeElo, let a = match.awayElo else { return nil }
            return (match, abs(h - a))
        }.sorted { ($0.1, $0.0.id.uuidString) > ($1.1, $1.0.id.uuidString) }
        if let (match, gap) = withElo.first, gap > 0 {
            insights.append(DayInsight(
                id: "elo-\(match.id.uuidString)",
                kind: .eloGap,
                matchId: match.id,
                title: "Legnagyobb Elo-különbség",
                detail: "\(match.home) – \(match.away) · \(Int(gap.rounded())) pont"
            ))
        }
        let withMarkets = matches.compactMap { match -> (DayMatch, Int)? in
            guard let count = match.marketCount, count > 0 else { return nil }
            return (match, count)
        }.sorted { ($0.1, $0.0.id.uuidString) > ($1.1, $1.0.id.uuidString) }
        if let (match, count) = withMarkets.first {
            insights.append(DayInsight(
                id: "markets-\(match.id.uuidString)",
                kind: .marketDepth,
                matchId: match.id,
                title: "Legtöbb piac",
                detail: "\(match.home) – \(match.away) · \(count) piac"
            ))
        }
        return DayOverview(
            total: matches.count,
            live: liveMatches.count,
            upcoming: upcomingMatches.count,
            finished: finishedCount,
            withOdds: withOdds,
            withModel: withModel,
            valueCandidates: valueCandidates,
            insights: insights
        )
    }
}
