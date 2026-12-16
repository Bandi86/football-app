import SwiftUI
import FootballAppCore

/// Csapat-radar (4/4): a meccs statisztikai mutatóit hasonlítja össze
/// ötszögletű rádiumon; minden tengelyen a két csapat aránya látszik.
struct ReformTeamRadarView: View {
    let detail: MatchDetail
    var teamStats: MatchTeamStatsPayload = .empty
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0

    private struct Metric {
        let label: String
        let home: Double
        let away: Double
    }

    private var metrics: [Metric] {
        let homeRaw = teamStats.values(for: "home")
        let awayRaw = teamStats.values(for: "away")
        var out: [Metric] = []
        func addRaw(_ label: String, _ key: String, scale: Double = 1) {
            guard let h = homeRaw[key], let a = awayRaw[key] else { return }
            out.append(Metric(label: label, home: h * scale, away: a * scale))
        }
        func addBasic(_ label: String, _ h: Int?, _ a: Int?) {
            guard let h, let a else { return }
            out.append(Metric(label: label, home: Double(h), away: Double(a)))
        }
        addRaw("Birtoklás", "possessionPct")
        if homeRaw["totalShots"] != nil || awayRaw["totalShots"] != nil {
            addRaw("Lövés", "totalShots")
        } else {
            addBasic("Lövés", detail.homeShots, detail.awayShots)
        }
        if homeRaw["shotsOnTarget"] != nil || awayRaw["shotsOnTarget"] != nil {
            addRaw("Kaput talált", "shotsOnTarget")
        } else {
            addBasic("Kaput talált", detail.homeShotsOnTarget, detail.awayShotsOnTarget)
        }
        addRaw("Passzpontosság", "passPct", scale: 100)
        if homeRaw["wonCorners"] != nil || awayRaw["wonCorners"] != nil {
            addRaw("Szöglet", "wonCorners")
        } else {
            addBasic("Szöglet", detail.homeCorners, detail.awayCorners)
        }
        if let h = detail.homeXg, let a = detail.awayXg {
            out.append(Metric(label: "xG", home: h, away: a))
        } else {
            addRaw("Védés", "saves")
        }
        if out.count < 5 {
            if homeRaw["foulsCommitted"] != nil || awayRaw["foulsCommitted"] != nil {
                addRaw("Szabálytalanság", "foulsCommitted")
            } else {
                addBasic("Szabálytalanság", detail.homeFouls, detail.awayFouls)
            }
        }
        return Array(out.prefix(6))
    }

    var body: some View {
        if metrics.count >= 3 {
            VStack(alignment: .leading, spacing: 10) {
                Canvas { context, size in
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = min(size.width, size.height) * 0.36
                    let count = metrics.count
                    func point(_ index: Int, _ value: CGFloat) -> CGPoint {
                        let angle = -CGFloat.pi / 2 + CGFloat(index) * 2 * .pi / CGFloat(count)
                        return CGPoint(x: center.x + cos(angle) * radius * value,
                                       y: center.y + sin(angle) * radius * value)
                    }
                    for ring in [0.25, 0.5, 0.75, 1.0] as [CGFloat] {
                        var path = Path()
                        for i in 0..<count {
                            let p = point(i, ring)
                            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        path.closeSubpath()
                        context.stroke(path, with: .color(.white.opacity(0.10)), lineWidth: 1)
                    }
                    for i in 0..<count {
                        var axis = Path()
                        axis.move(to: center)
                        axis.addLine(to: point(i, 1.0))
                        context.stroke(axis, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    }
                    func polygon(_ values: [CGFloat], color: Color) {
                        var path = Path()
                        for (i, value) in values.enumerated() {
                            let p = point(i, value * progress)
                            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        path.closeSubpath()
                        context.fill(path, with: .color(color.opacity(0.22)))
                        context.stroke(path, with: .color(color), lineWidth: 1.5)
                    }
                    let homeShares = metrics.map { m -> CGFloat in
                        let total = m.home + m.away
                        return total > 0 ? CGFloat(m.home / total) : 0.5
                    }
                    let awayShares = homeShares.map { 1 - $0 }
                    polygon(homeShares, color: AppTheme.accent)
                    polygon(awayShares, color: AppTheme.liveGreen)
                }
                .frame(height: 190)
                .onAppear {
                    if reduceMotion { progress = 1 } else {
                        withAnimation(.easeOut(duration: 0.55)) { progress = 1 }
                    }
                }
                HStack(spacing: 14) {
                    legend(color: AppTheme.accent, text: detail.homeName)
                    legend(color: AppTheme.liveGreen, text: detail.awayName)
                }
                VStack(spacing: 3) {
                    ForEach(metrics, id: \.label) { m in
                        HStack {
                            Text(format(m.home)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(AppTheme.accent)
                            Spacer()
                            Text(m.label).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText)
                            Spacer()
                            Text(format(m.away)).font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(AppTheme.liveGreen)
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
        } else {
            Text("Nincs elég statisztika a radarhoz.")
                .font(.appText(11))
                .foregroundStyle(AppTheme.tertiaryText)
        }
    }

    private func format(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))" : String(format: "%.2f", value)
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).lineLimit(1)
        }
    }

    private var accessibilityText: String {
        let parts = metrics.map { "\($0.label): \(detail.homeName) \(format($0.home)), \(detail.awayName) \(format($0.away))" }
        return "Csapat-radar. " + parts.joined(separator: "; ")
    }
}

/// Kumulatív xG-idővonal a lövésekből (4/4).
struct ReformXgTimelineView: View {
    let shots: [ShotEntry]

    private struct Point { let minute: Int; let value: Double }

    private func series(side: String) -> [Point] {
        var total = 0.0
        let rows = shots.filter { $0.side == side && $0.minute != nil }.sorted {
            ($0.minute ?? 0, $0.shotNo) < ($1.minute ?? 0, $1.shotNo)
        }
        var out: [Point] = [Point(minute: 0, value: 0)]
        for shot in rows {
            total += shot.xg ?? 0
            out.append(Point(minute: shot.minute ?? 0, value: total))
        }
        return out
    }

    var body: some View {
        let home = series(side: "home")
        let away = series(side: "away")
        if home.count > 1 || away.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                Canvas { context, size in
                    let maxMinute = max(90, home.last?.minute ?? 90, away.last?.minute ?? 90)
                    let maxValue = max(0.1, home.last?.value ?? 0, away.last?.value ?? 0)
                    let inset: CGFloat = 8
                    let w = size.width - 2 * inset
                    let h = size.height - 2 * inset
                    for i in 1...3 {
                        let y = inset + h * CGFloat(i) / 4
                        var grid = Path()
                        grid.move(to: CGPoint(x: inset, y: y))
                        grid.addLine(to: CGPoint(x: size.width - inset, y: y))
                        context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)
                    }
                    func draw(_ points: [Point], color: Color) {
                        guard points.count > 1 else { return }
                        var path = Path()
                        for (i, p) in points.enumerated() {
                            let x = inset + w * CGFloat(p.minute) / CGFloat(maxMinute)
                            let y = inset + h * (1 - CGFloat(p.value / maxValue))
                            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                            else { path.addLine(to: CGPoint(x: x, y: y)) }
                        }
                        context.stroke(path, with: .color(color), lineWidth: 1.5)
                    }
                    draw(home, color: AppTheme.accent)
                    draw(away, color: AppTheme.liveGreen)
                }
                .frame(height: 120)
                HStack(spacing: 14) {
                    legend("\(detailHome)", color: AppTheme.accent)
                    legend("\(detailAway)", color: AppTheme.liveGreen)
                    Spacer()
                    Text("90+").font(.appLabel(8)).foregroundStyle(AppTheme.tertiaryText)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Kumulatív xG-idővonal: hazai \(String(format: "%.2f", home.last?.value ?? 0)), vendég \(String(format: "%.2f", away.last?.value ?? 0))")
        } else {
            Text("Nincs percekre bontott lövésadat az xG-idővonalhoz.")
                .font(.appText(11))
                .foregroundStyle(AppTheme.tertiaryText)
        }
    }

    private let detailHome = "Hazai"
    private let detailAway = "Vendég"

    private func legend(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).lineLimit(1)
        }
    }
}

/// Lövés-zóna hőtérkép (4/4): 3 oszlop × 2 sor, a kapu előtti és távoli
/// zónák darabszámával; a színintenzitás a darabszám aránya.
struct ReformShotZoneHeatmap: View {
    let shots: [ShotEntry]

    private var cells: [[Int]] {
        var grid = [[0, 0, 0], [0, 0, 0]]
        for shot in shots {
            guard let x = shot.x, let y = shot.y else { continue }
            let col = x < 0.33 ? 0 : (x < 0.66 ? 1 : 2)
            let row = y < 0.5 ? 0 : 1
            grid[row][col] += 1
        }
        return grid
    }

    var body: some View {
        let grid = cells
        let maxCount = max(1, grid.flatMap { $0 }.max() ?? 1)
        if !shots.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { col in
                            let count = grid[row][col]
                            let strength = Double(count) / Double(maxCount)
                            VStack(spacing: 2) {
                                Text("\(count)")
                                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                                    .foregroundStyle(count > 0 ? AppTheme.primaryText : AppTheme.tertiaryText)
                                Text(zoneLabel(row: row, col: col))
                                    .font(.appLabel(7))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(
                                AppTheme.accent.opacity(0.06 + strength * 0.42),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(AppTheme.hairline))
                            .accessibilityLabel("\(zoneLabel(row: row, col: col)): \(count) lövés")
                        }
                    }
                }
                Text("felső sor: kapu előtt · alsó sor: távolabb").font(.appLabel(7)).foregroundStyle(AppTheme.tertiaryText)
            }
        }
    }

    private func zoneLabel(row: Int, col: Int) -> String {
        let side = ["bal", "közép", "jobb"][col]
        return row == 0 ? "\(side) · közel" : "\(side) · távol"
    }
}
