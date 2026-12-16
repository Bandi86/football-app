import SwiftUI
import FootballAppCore

/// A research team_statistics teljes mezőkészlete a meccs részletezőben:
/// birtoklás, lövés, passzok, beadások, hosszú labdák, védelem, kapus,
/// fegyelem — kategóriákra bontva, animált összehasonlító sávokkal.
struct ReformDetailedStatsCard: View {
    let detail: MatchDetail
    let teamStats: MatchTeamStatsPayload
    let accessibilityPrefix: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal: CGFloat = 0

    private enum StatFormat {
        case integer
        case decimal2
        case percentFraction
        case percentPoints
    }

    private struct RawSpec {
        let key: String
        let label: String
        let category: String
        let format: StatFormat
        var requiresPositive: String? = nil
    }

    private struct StatRow: Identifiable {
        let key: String
        let label: String
        let category: String
        let home: Double?
        let away: Double?
        let format: StatFormat
        var id: String { key }
    }

    private static let specs: [RawSpec] = [
        RawSpec(key: "totalShots", label: "Lövés", category: "Támadás", format: .integer),
        RawSpec(key: "shotsOnTarget", label: "Kaput talált", category: "Támadás", format: .integer),
        RawSpec(key: "shotPct", label: "Kaput találati arány", category: "Támadás", format: .percentFraction, requiresPositive: "totalShots"),
        RawSpec(key: "penaltyKickShots", label: "Tizenegyes kísérlet", category: "Támadás", format: .integer),
        RawSpec(key: "penaltyKickGoals", label: "Tizenegyes gól", category: "Támadás", format: .integer),
        RawSpec(key: "wonCorners", label: "Szöglet", category: "Támadás", format: .integer),
        RawSpec(key: "possessionPct", label: "Birtoklás", category: "Birtoklás / passzok", format: .percentPoints),
        RawSpec(key: "totalPasses", label: "Passz", category: "Birtoklás / passzok", format: .integer),
        RawSpec(key: "accuratePasses", label: "Pontos passz", category: "Birtoklás / passzok", format: .integer),
        RawSpec(key: "passPct", label: "Passzpontosság", category: "Birtoklás / passzok", format: .percentFraction, requiresPositive: "totalPasses"),
        RawSpec(key: "totalCrosses", label: "Beadás", category: "Birtoklás / passzok", format: .integer),
        RawSpec(key: "accurateCrosses", label: "Pontos beadás", category: "Birtoklás / passzok", format: .integer),
        RawSpec(key: "crossPct", label: "Beadás pontossága", category: "Birtoklás / passzok", format: .percentFraction, requiresPositive: "totalCrosses"),
        RawSpec(key: "totalLongBalls", label: "Hosszú labda", category: "Birtoklás / passzok", format: .integer),
        RawSpec(key: "accurateLongBalls", label: "Pontos hosszú labda", category: "Birtoklás / passzok", format: .integer),
        RawSpec(key: "longballPct", label: "Hosszú labda pontossága", category: "Birtoklás / passzok", format: .percentFraction, requiresPositive: "totalLongBalls"),
        RawSpec(key: "saves", label: "Védés", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "totalTackles", label: "Szerelés", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "effectiveTackles", label: "Sikeres szerelés", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "tacklePct", label: "Szerelés pontossága", category: "Védelem / kapus", format: .percentFraction, requiresPositive: "totalTackles"),
        RawSpec(key: "interceptions", label: "Labdaszerzés", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "totalClearance", label: "Felszabadítás", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "effectiveClearance", label: "Hatékony felszabadítás", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "blockedShots", label: "Blokkolt lövés", category: "Védelem / kapus", format: .integer),
        RawSpec(key: "foulsCommitted", label: "Szabálytalanság", category: "Fegyelem", format: .integer),
        RawSpec(key: "yellowCards", label: "Sárga lap", category: "Fegyelem", format: .integer),
        RawSpec(key: "redCards", label: "Piros lap", category: "Fegyelem", format: .integer),
        RawSpec(key: "offsides", label: "Les", category: "Fegyelem", format: .integer),
    ]

    private let categoryOrder = ["Támadás", "Birtoklás / passzok", "Védelem / kapus", "Fegyelem"]

    private var homeMap: [String: Double] { teamStats.values(for: "home") }
    private var awayMap: [String: Double] { teamStats.values(for: "away") }

    private var rows: [StatRow] {
        if teamStats.isEmpty {
            return fallbackRows
        }
        var out: [StatRow] = []
        if detail.homeFt != nil || detail.awayFt != nil {
            out.append(StatRow(
                key: "goals", label: "Gól", category: "Támadás",
                home: detail.homeFt.map(Double.init), away: detail.awayFt.map(Double.init), format: .integer
            ))
        }
        for spec in Self.specs {
            if let required = spec.requiresPositive {
                let h = homeMap[required] ?? 0
                let a = awayMap[required] ?? 0
                if h <= 0 && a <= 0 { continue }
            }
            let h = homeMap[spec.key]
            let a = awayMap[spec.key]
            if h == nil && a == nil { continue }
            out.append(StatRow(key: spec.key, label: spec.label, category: spec.category, home: h, away: a, format: spec.format))
        }
        if detail.homeXg != nil || detail.awayXg != nil {
            out.append(StatRow(key: "xg", label: "xG", category: "Támadás", home: detail.homeXg, away: detail.awayXg, format: .decimal2))
        }
        return out
    }

    private var fallbackRows: [StatRow] {
        var out: [StatRow] = []
        func add(_ key: String, _ label: String, _ h: Int?, _ a: Int?) {
            if h != nil || a != nil {
                out.append(StatRow(key: key, label: label, category: "Meccsstatisztika",
                                   home: h.map(Double.init), away: a.map(Double.init), format: .integer))
            }
        }
        add("totalShots", "Lövés", detail.homeShots, detail.awayShots)
        add("shotsOnTarget", "Kaput talált", detail.homeShotsOnTarget, detail.awayShotsOnTarget)
        add("wonCorners", "Szöglet", detail.homeCorners, detail.awayCorners)
        add("foulsCommitted", "Szabálytalanság", detail.homeFouls, detail.awayFouls)
        add("yellowCards", "Sárga lap", detail.homeYellow, detail.awayYellow)
        add("redCards", "Piros lap", detail.homeRed, detail.awayRed)
        if detail.homeXg != nil || detail.awayXg != nil {
            out.append(StatRow(key: "xg", label: "xG", category: "Meccsstatisztika",
                               home: detail.homeXg, away: detail.awayXg, format: .decimal2))
        }
        return out
    }

    private var possession: (home: Double, away: Double)? {
        let h = homeMap["possessionPct"]
        let a = awayMap["possessionPct"]
        if let h, let a, h + a > 0 { return (h, a) }
        return nil
    }

    private var noteText: String {
        if teamStats.isEmpty { return "Alap mezők · részletes research mezők ehhez a meccshez még nincsenek" }
        var parts = ["Részletes mezők"]
        if let source = teamStats.source { parts.insert(source.uppercased(), at: 0) }
        if let at = teamStats.capturedAt {
            parts.append(at.formatted(date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        DetailSectionCard(
            title: "Részletes meccsstatisztika",
            symbol: "chart.bar.xaxis",
            note: noteText,
            accessibilityID: "\(accessibilityPrefix).block.stats"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let possession {
                    possessionHero(home: possession.home, away: possession.away)
                }
                let allRows = rows
                if allRows.isEmpty {
                    Text("Ehhez a meccshez nincs statisztika.")
                        .font(.appText(11)).foregroundStyle(AppTheme.tertiaryText)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], alignment: .leading, spacing: 12) {
                        ForEach(orderedCategories(allRows), id: \.self) { category in
                            let categoryRows = allRows.filter { $0.category == category }
                            if !categoryRows.isEmpty {
                                VStack(alignment: .leading, spacing: 9) {
                                    Text(category.uppercased()).sectionLabel()
                                    ForEach(categoryRows) { row in statRowView(row) }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
                if teamStats.isEmpty {
                    Text("A kisebb lefedettségű ligáknál a research nem szállít részletes csapat-statisztikát; ilyenkor az alap mezők látszanak, hiányzó értéket nem találunk ki.")
                        .font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
                }
            }
            .accessibilityIdentifier("\(accessibilityPrefix).stats")
        }
        .onAppear { animateIn() }
        .onChange(of: detail.id) { _, _ in animateIn() }
    }

    private func orderedCategories(_ rows: [StatRow]) -> [String] {
        var out = categoryOrder.filter { c in rows.contains { $0.category == c } }
        let extra = Set(rows.map(\.category)).subtracting(out)
        out.append(contentsOf: extra.sorted())
        return out
    }

    private func animateIn() {
        if reduceMotion { reveal = 1; return }
        reveal = 0
        withAnimation(.easeOut(duration: 0.65)) { reveal = 1 }
    }

    private func possessionHero(home: Double, away: Double) -> some View {
        let total = max(home + away, 0.001)
        let homeShare = CGFloat(home / total)
        let awayShare = CGFloat(away / total)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(String(format: "%.1f%%", home))
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("BIRTOKLÁS").font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
                    Text(detail.homeName).font(.appLabel(9)).foregroundStyle(AppTheme.accent).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(detail.awayName).font(.appLabel(9)).foregroundStyle(AppTheme.liveGreen).lineLimit(1)
                    Text("BIRTOKLÁS").font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
                }
                Text(String(format: "%.1f%%", away))
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                    .foregroundStyle(AppTheme.liveGreen)
            }
            GeometryReader { geo in
                let gap: CGFloat = 3
                let usable = max(geo.size.width - gap, 0)
                HStack(spacing: gap) {
                    Capsule().fill(AppTheme.accent)
                        .frame(width: max(usable * homeShare * reveal, 4))
                    Capsule().fill(AppTheme.liveGreen)
                        .frame(width: max(usable * awayShare * reveal, 4))
                }
            }
            .frame(height: 10)
        }
        .padding(10)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Birtoklás: \(detail.homeName) \(String(format: "%.1f%%", home)), \(detail.awayName) \(String(format: "%.1f%%", away))")
        .accessibilityIdentifier("\(accessibilityPrefix).stats.possession")
    }

    private func statRowView(_ row: StatRow) -> some View {
        let maxValue = max(abs(row.home ?? 0), abs(row.away ?? 0), 0.0001)
        let homeShare = (row.home ?? 0) / maxValue
        let awayShare = (row.away ?? 0) / maxValue
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(format(row.home, row.format))
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(row.home == nil ? AppTheme.tertiaryText : AppTheme.accent)
                    .frame(width: 58, alignment: .leading)
                Text(row.label)
                    .font(.appText(10, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                Text(format(row.away, row.format))
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(row.away == nil ? AppTheme.tertiaryText : AppTheme.liveGreen)
                    .frame(width: 58, alignment: .trailing)
            }
            GeometryReader { geo in
                let half = geo.size.width / 2
                let hw = half * CGFloat(min(homeShare, 1)) * reveal
                let aw = half * CGFloat(min(awayShare, 1)) * reveal
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.05)).frame(width: max(half - 1, 0))
                    if hw > 0 {
                        Capsule().fill(AppTheme.accent.opacity(0.85))
                            .frame(width: max(hw, 2))
                            .offset(x: max(half - hw, 0))
                    }
                    Capsule().fill(Color.white.opacity(0.05))
                        .frame(width: max(half - 1, 0))
                        .offset(x: half + 2)
                    if aw > 0 {
                        Capsule().fill(AppTheme.liveGreen.opacity(0.85))
                            .frame(width: max(aw, 2))
                            .offset(x: half + 2)
                    }
                }
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.label): \(detail.homeName) \(format(row.home, row.format)), \(detail.awayName) \(format(row.away, row.format))")
        .accessibilityIdentifier("\(accessibilityPrefix).stats.row.\(row.key)")
    }

    private func format(_ value: Double?, _ format: StatFormat) -> String {
        guard let value else { return "–" }
        switch format {
        case .integer: return String(format: "%.0f", value)
        case .decimal2: return String(format: "%.2f", value)
        case .percentFraction: return String(format: "%.0f%%", value * 100)
        case .percentPoints: return String(format: "%.1f%%", value)
        }
    }
}
