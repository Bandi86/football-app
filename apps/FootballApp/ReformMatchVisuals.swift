import SwiftUI
import FootballAppCore

/// Továbbfejlesztett lövéskép (4/3): pályarajz, kapu, xG-arányos pontok és
/// összesítő xG. A meglévő `match.shot.<no>` AX-azonosítók megmaradnak.
struct ReformShotMapView: View {
    let shots: [ShotEntry]
    let homeName: String
    let awayName: String

    private var homeXg: Double {
        shots.filter { $0.side == "home" }.compactMap(\.xg).reduce(0, +)
    }
    private var awayXg: Double {
        shots.filter { $0.side == "away" }.compactMap(\.xg).reduce(0, +)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack {
                Text("LÖVÉSEK · \(shots.count)").sectionLabel()
                Spacer()
                Text("xG: \(homeName) \(AnalysisDisplay.optionalDecimal(homeXg)) · \(awayName) \(AnalysisDisplay.optionalDecimal(awayXg))")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(AppTheme.secondaryText)
            }
            if shots.isEmpty {
                Text("Nincs lövésadat").font(.appText(11)).foregroundStyle(AppTheme.secondaryText)
            } else {
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        pitchBackground
                        ForEach(shots) { shot in
                            if let x = shot.x, let y = shot.y {
                                Circle()
                                    .fill(shot.side == "home" ? AppTheme.accent.opacity(0.85) : AppTheme.liveGreen.opacity(0.85))
                                    .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
                                    .frame(width: circleSize(shot.xg), height: circleSize(shot.xg))
                                    .position(
                                        x: max(8, min(geometry.size.width - 8, x * geometry.size.width)),
                                        y: max(8, min(geometry.size.height - 8, y * geometry.size.height))
                                    )
                                    .accessibilityLabel("Lövés: \(shot.minute.map { "\($0). perc" } ?? "–"), \(shot.playerName ?? "ismeretlen játékos"), xG \(shot.xg.map { String(format: "%.2f", $0) } ?? "nincs adat")")
                                    .accessibilityIdentifier("match.shot.\(shot.shotNo)")
                            }
                        }
                    }
                }
                .frame(height: 200)
                HStack(spacing: 14) {
                    legend(color: AppTheme.accent, text: homeName)
                    legend(color: AppTheme.liveGreen, text: awayName)
                    Spacer()
                    Text("a kör mérete = xG")
                        .font(.appLabel(8))
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            }
        }
    }

    private var pitchBackground: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(roundedRect: rect, cornerRadius: AppTheme.Radius.panel),
                         with: .color(AppTheme.surface))
            let line = Color.white.opacity(0.12)
            var border = Path()
            border.addRoundedRect(in: rect.insetBy(dx: 6, dy: 6), cornerSize: CGSize(width: 4, height: 4))
            context.stroke(border, with: .color(line), lineWidth: 1)
            var halfway = Path()
            halfway.move(to: CGPoint(x: size.width / 2, y: 6))
            halfway.addLine(to: CGPoint(x: size.width / 2, y: size.height - 6))
            context.stroke(halfway, with: .color(line), lineWidth: 1)
            let r = min(size.width, size.height) * 0.16
            let circle = Path(ellipseIn: CGRect(x: size.width / 2 - r, y: size.height / 2 - r, width: 2 * r, height: 2 * r))
            context.stroke(circle, with: .color(line), lineWidth: 1)
            for isLeft in [true, false] {
                let boxWidth = size.width * 0.14
                let boxHeight = size.height * 0.46
                let x = isLeft ? 6 : size.width - 6 - boxWidth
                let box = Path(roundedRect: CGRect(x: x, y: (size.height - boxHeight) / 2, width: boxWidth, height: boxHeight), cornerRadius: 2)
                context.stroke(box, with: .color(line), lineWidth: 1)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: AppTheme.Radius.panel).strokeBorder(AppTheme.hairline))
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.appLabel(8)).foregroundStyle(AppTheme.secondaryText).lineLimit(1)
        }
    }

    private func circleSize(_ xg: Double?) -> CGFloat {
        guard let xg else { return 8 }
        return CGFloat(min(28, max(8, 8 + xg * 50)))
    }
}

/// Felállás-pálya (4/3): a kezdők pozíció szerinti sorokban, pályarajzzal;
/// a cserék és a hiányos pozíciójú játékosok a pálya alatt listázva. A
/// meglévő `match.lineup.<side>.<id>` azonosítók és kattintható játékosok
/// változatlanok maradnak.
struct ReformLineupPitchView: View {
    let lineups: [LineupEntry]
    let homeName: String
    let awayName: String
    let onSelectPlayer: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(alignment: .top, spacing: AppTheme.Spacing.m) {
                sideColumn("Hazai · \(homeName)", entries: side("home"), sideKey: "home")
                sideColumn("Vendég · \(awayName)", entries: side("away"), sideKey: "away")
            }
        }
    }

    private func side(_ side: String) -> [LineupEntry] {
        lineups.filter { $0.side == side }.sorted {
            if $0.role != $1.role { return $0.role == "starter" }
            return ($0.shirtNumber ?? 999) < ($1.shirtNumber ?? 999)
        }
    }

    private func groupKey(_ entry: LineupEntry) -> Int {
        let p = (entry.position ?? "").lowercased()
        if p.contains("goal") || p.contains("keeper") || p == "gk" || p.contains("kapus") { return 0 }
        if p.contains("defend") || p.contains("back") || p == "df" { return 1 }
        if p.contains("midfield") || p == "mf" { return 2 }
        if p.contains("forward") || p.contains("striker") || p.contains("attack") || p == "fw" { return 3 }
        return 2
    }

    private func sideColumn(_ title: String, entries: [LineupEntry], sideKey: String) -> some View {
        let starters = entries.filter { $0.role == "starter" }
        let subs = entries.filter { $0.role != "starter" }
        return VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text(title).font(.appLabel(10)).foregroundStyle(AppTheme.accent)
            if entries.isEmpty {
                Text("Nincs felállás").font(.appText(11)).foregroundStyle(AppTheme.secondaryText)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.surface)
                    Canvas { context, size in
                        let line = Color.white.opacity(0.10)
                        var m = Path()
                        m.move(to: CGPoint(x: 8, y: size.height / 2))
                        m.addLine(to: CGPoint(x: size.width - 8, y: size.height / 2))
                        context.stroke(m, with: .color(line), lineWidth: 1)
                        let r = min(size.width, size.height) * 0.13
                        context.stroke(Path(ellipseIn: CGRect(x: size.width / 2 - r, y: size.height / 2 - r, width: 2 * r, height: 2 * r)), with: .color(line), lineWidth: 1)
                    }
                    VStack(spacing: 4) {
                        ForEach(0..<4, id: \.self) { group in
                            let row = starters.filter { groupKey($0) == group }
                            if !row.isEmpty {
                                HStack(spacing: 4) {
                                    ForEach(row) { entry in
                                        playerChip(entry, sideKey: sideKey, compact: true)
                                    }
                                }
                            }
                        }
                    }
                    .padding(6)
                }
                .frame(height: 170)
                if !subs.isEmpty {
                    Text("Cserepad").sectionLabel()
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(subs) { entry in
                            playerChip(entry, sideKey: sideKey, compact: false)
                        }
                    }
                }
                let leftovers = starters.filter { ![0, 1, 2, 3].contains(groupKey($0)) }
                if !leftovers.isEmpty {
                    ForEach(leftovers) { entry in
                        playerChip(entry, sideKey: sideKey, compact: false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func playerChip(_ entry: LineupEntry, sideKey: String, compact: Bool) -> some View {
        let label = "\(entry.shirtNumber.map { "\($0). " } ?? "")\(entry.playerName ?? entry.sourcePlayerId)"
        if let playerId = entry.playerEntityId {
            Button { onSelectPlayer(playerId) } label: {
                Text(label)
                    .font(.system(size: compact ? 9 : 11, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, compact ? 5 : 0)
                    .padding(.vertical, compact ? 2 : 1)
                    .background(compact ? AppTheme.surfaceElevated : Color.clear, in: Capsule())
                    .foregroundStyle(AppTheme.primaryText)
            }
            .buttonStyle(.plain)
            .help(label + (entry.position.map { " · \($0)" } ?? ""))
            .accessibilityLabel("Játékos megnyitása: \(label)\(entry.position.map { " · \($0)" } ?? "")")
            .accessibilityIdentifier("match.lineup.\(sideKey).\(entry.sourcePlayerId)")
        } else {
            Text(label)
                .font(.system(size: compact ? 9 : 11, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, compact ? 5 : 0)
                .padding(.vertical, compact ? 2 : 1)
                .background(compact ? AppTheme.surfaceElevated : Color.clear, in: Capsule())
                .foregroundStyle(AppTheme.primaryText)
                .accessibilityLabel(label + (entry.position.map { " · \($0)" } ?? ""))
                .accessibilityIdentifier("match.lineup.\(sideKey).\(entry.sourcePlayerId)")
        }
    }
}
