import SwiftUI
import FootballAppCore

/// A Trendek oldal akadálymentességi azonosítói — a nézet és a UI-teszt
/// ugyanebből dolgozik.
enum TrendsAX {
    static let view = "trends.view"
    static let title = "trends.title"
    static let summary = "trends.summary"
    static let reload = "trends.reload"
    static let loading = "trends.loading"
    static let error = "trends.error"
    static let retry = "trends.retry"
    static let empty = "trends.empty"
    static let boardTitle = "trends.board.title"
    static let boardDescription = "trends.board.description"
    static let boardEmpty = "trends.board.empty"
    static let goalSection = "trends.goal.section"
    static let goalLoading = "trends.goal.loading"
    static let goalError = "trends.goal.error"
    static let goalEmpty = "trends.goal.empty"
    static let goalSummary = "trends.goal.summary"

    static func boardTab(_ key: String) -> String { "trends.board.\(key)" }
    static func row(_ board: String, _ index: Int) -> String { "trends.row.\(board).\(index)" }
    static func goalRow(_ index: Int) -> String { "trends.goal.row.\(index)" }

    static let all = [
        view, title, summary, reload, loading, error, retry, empty,
        boardTitle, boardDescription, boardEmpty,
        goalSection, goalLoading, goalError, goalEmpty, goalSummary
    ]
}

/// Trend-tábla: a következő napokban játszó csapatok aktuális sorozatai a
/// `GET /v1/trends` read-only válaszából. Táblánként (eredmény, gólpiacok,
/// félidő, HT/FT) ranglistás kártyák, a legfrissebb sorozat-chip-ekkel.
struct TrendsView: View {
    @State private var response: TrendsResponseDTO?
    @State private var selectedBoardKey = "result"
    @State private var isLoading = true
    @State private var message = ""
    @State private var goalWindows: GoalWindowsResponseDTO?
    @State private var goalLoading = true
    @State private var goalMessage = ""
    private let serviceFactory: ((RuntimeInfo) -> TrendsServing)?
    private let goalWindowsFactory: ((RuntimeInfo) -> GoalWindowsServing)?

    init(
        serviceFactory: ((RuntimeInfo) -> TrendsServing)? = nil,
        goalWindowsFactory: ((RuntimeInfo) -> GoalWindowsServing)? = nil
    ) {
        self.serviceFactory = serviceFactory
        self.goalWindowsFactory = goalWindowsFactory
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
                    if isLoading {
                        ProgressView("Trendek betöltése…")
                            .font(.appText(12))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 30)
                            .accessibilityIdentifier(TrendsAX.loading)
                    }

                    if !message.isEmpty {
                        errorCard
                    }

                    goalWindowsSection

                    if let response {
                        if response.boards.isEmpty {
                            emptyState
                        } else {
                            boardTabs(response)
                            if let board = Self.board(in: response, key: selectedBoardKey) {
                                boardContent(board)
                            } else {
                                emptyState
                            }
                        }
                    } else if !isLoading && message.isEmpty {
                        emptyState
                    }
                }
                .padding(AppTheme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(AppTheme.background)
        .accessibilityIdentifier(TrendsAX.view)
        .task { await load() }
    }

    static func board(in response: TrendsResponseDTO, key: String) -> TrendBoardDTO? {
        response.boards.first { $0.key == key }
    }

    // MARK: - Fejléc

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Trendek")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(TrendsAX.title)
                Text(response.map(TrendsPresentation.summaryText)
                     ?? "Csapatok aktuális sorozatai a következő napokra")
                    .font(.appText(12))
                    .foregroundStyle(AppTheme.secondaryText)
                    .monospacedDigit()
                    .accessibilityIdentifier(TrendsAX.summary)
            }
            Spacer()
            Button {
                Task { await load() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(width: 28, height: 28)
                    .background(AppTheme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(AppTheme.hairline))
            }
            .buttonStyle(.plain)
            .help("Újratöltés")
            .accessibilityLabel("Trendek újratöltés")
            .accessibilityIdentifier(TrendsAX.reload)
        }
        .padding(.horizontal, AppTheme.Spacing.l)
        .padding(.vertical, AppTheme.Spacing.m)
    }

    private var errorCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text(message)
                .font(.appText(12))
                .foregroundStyle(AppTheme.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(TrendsAX.error)
            Button {
                Task { await load() }
            } label: {
                Text("Újratöltés")
                    .font(.appText(12, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Trendek adatainak újrapróbálása")
            .accessibilityIdentifier(TrendsAX.retry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    // MARK: - Legjobb gólablakok

    private var goalWindowsSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text("Legjobb gólablakok").sectionLabel()
                Spacer()
                Text("következő 24 óra")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.tertiaryText)
            }

            if goalLoading {
                HStack(spacing: AppTheme.Spacing.s) {
                    ProgressView().controlSize(.small)
                    Text("Gólablakok betöltése…")
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(TrendsAX.goalLoading)
            } else if !goalMessage.isEmpty {
                Text(goalMessage)
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(TrendsAX.goalError)
            } else if let goalWindows {
                if goalWindows.windows.isEmpty {
                    Text("Nincs elég mintás meccs a következő 24 órában.")
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier(TrendsAX.goalEmpty)
                } else {
                    Text(GoalWindowsPresentation.summaryText(goalWindows))
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier(TrendsAX.goalSummary)
                    ForEach(Array(goalWindows.windows.prefix(3).enumerated()), id: \.element.matchId) { index, row in
                        goalWindowsRow(row, index: index, asOf: goalWindows.asOf)
                    }
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(elevated: false)
        .accessibilityIdentifier(TrendsAX.goalSection)
    }

    private func goalWindowsRow(_ row: GoalWindowRowDTO, index: Int, asOf: String) -> some View {
        HStack(alignment: .center, spacing: AppTheme.Spacing.m) {
            Text("\(index + 1)")
                .font(.scoreboard(15))
                .foregroundStyle(AppTheme.tertiaryText)
                .frame(width: 20, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(GoalWindowsPresentation.matchTitle(row))
                    .font(.appText(12.5, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                Text("\(row.competitionName) · \(GoalWindowsPresentation.countdownText(from: asOf, to: row.kickoffAt))")
                    .font(.appText(10))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(row.windowLabel)
                    .font(.scoreboard(15))
                    .foregroundStyle(AppTheme.accent)
                Text(GoalWindowsPresentation.liftText(row))
                    .font(.appText(11, weight: .semibold))
                    .foregroundStyle(AppTheme.liveGreen)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GoalWindowsPresentation.rowAccessibilityLabel(row, asOf: asOf))
        .accessibilityIdentifier(TrendsAX.goalRow(index))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("Nincs megjeleníthető sorozat")
                .font(.appText(14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text("A következő napokban nincs olyan csapat, amelynek lezárt meccse lenne az ablakban.")
                .font(.appText(12))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(elevated: false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(TrendsAX.empty)
    }

    // MARK: - Tábla-választó

    private func boardTabs(_ response: TrendsResponseDTO) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.s) {
                ForEach(response.boards) { board in
                    let active = board.key == selectedBoardKey
                    Button {
                        selectedBoardKey = board.key
                    } label: {
                        HStack(spacing: 6) {
                            Text(board.title)
                                .font(.appText(11.5, weight: active ? .semibold : .medium))
                                .lineLimit(1)
                            Text("\(board.rows.count)")
                                .font(.appLabel(9))
                                .monospacedDigit()
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(active ? AppTheme.accentSoft : AppTheme.surfaceSunken,
                                            in: Capsule())
                        }
                        .foregroundStyle(active ? AppTheme.primaryText : AppTheme.secondaryText)
                        .padding(.horizontal, AppTheme.Spacing.m)
                        .padding(.vertical, 7)
                        .background(active ? AppTheme.surfaceElevated : AppTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(active ? AppTheme.accent.opacity(0.6) : AppTheme.hairline))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .accessibilityLabel("\(board.title), \(board.rows.count) csapat")
                    .accessibilityIdentifier(TrendsAX.boardTab(board.key))
                }
            }
        }
    }

    private func boardContent(_ board: TrendBoardDTO) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(board.title)
                    .font(.appText(15, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(TrendsAX.boardTitle)
                Text(board.description)
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(TrendsAX.boardDescription)
            }

            if board.rows.isEmpty {
                Text("Ebben a táblában nincs aktív sorozat.")
                    .font(.appText(12))
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(AppTheme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .appCard(elevated: false)
                    .accessibilityIdentifier(TrendsAX.boardEmpty)
            } else {
                ForEach(Array(board.rows.enumerated()), id: \.element.id) { index, row in
                    rowCard(boardKey: board.key, index: index, row: row)
                }
            }
        }
    }

    private func rowCard(boardKey: String, index: Int, row: TrendRowDTO) -> some View {
        let tone = Self.toneColor(row.value)
        return HStack(alignment: .top, spacing: AppTheme.Spacing.m) {
            Text("\(index + 1)")
                .font(.scoreboard(16))
                .foregroundStyle(AppTheme.tertiaryText)
                .frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.s) {
                    Text(row.teamName)
                        .font(.appText(14, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                    Spacer()
                    Text(TrendsPresentation.streakText(row))
                        .font(.appText(11, weight: .semibold))
                        .foregroundStyle(tone)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(tone.opacity(0.14), in: Capsule())
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(TrendsPresentation.nextMatchText(row))
                        .font(.appText(11, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                    Text("· \(TrendsPresentation.kickoffText(from: row.nextKickoffAt))")
                        .font(.appText(11))
                        .foregroundStyle(AppTheme.secondaryText)
                        .monospacedDigit()
                    Spacer()
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(row.competitionName)
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                    Spacer()
                    Text(TrendsPresentation.sampleText(row))
                        .font(.appLabel(9))
                        .foregroundStyle(row.known < row.sample ? AppTheme.accent : AppTheme.tertiaryText)
                        .monospacedDigit()
                }
                if !row.sequence.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 3) {
                            ForEach(Array(row.sequence.enumerated()), id: \.offset) { _, item in
                                Text(TrendsPresentation.chipText(item))
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(Self.toneColor(item))
                                    .frame(minWidth: 22)
                                    .padding(.vertical, 3)
                                    .padding(.horizontal, 4)
                                    .background(Self.toneColor(item).opacity(0.14),
                                                in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                    }
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TrendsPresentation.rowAccessibilityLabel(row))
        .accessibilityIdentifier(TrendsAX.row(boardKey, index))
    }

    /// A sorozat színe a záró eredmény szerint: győzelem/igen zöld,
    /// vereség piros, döntetlen/nem szürke.
    private static func toneColor(_ symbol: String) -> Color {
        let token = symbol.split(separator: "-").last.map(String.init) ?? symbol
        switch token {
        case "W", "Y":
            return AppTheme.liveGreen
        case "L":
            return AppTheme.warning
        default:
            return AppTheme.secondaryText
        }
    }

    // MARK: - Betöltés

    private func load() async {
        message = ""
        goalMessage = ""
        isLoading = true
        goalLoading = true
        defer {
            isLoading = false
            goalLoading = false
        }
        do {
            let info = try RuntimeInfoLoader().load()
            let trendsService: TrendsServing
            if let serviceFactory {
                trendsService = serviceFactory(info)
            } else {
                guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
                    throw APIError.runtimeMissing
                }
                trendsService = HTTPTrendsService(baseURL: baseURL, readToken: info.readToken)
            }
            let goalService: GoalWindowsServing
            if let goalWindowsFactory {
                goalService = goalWindowsFactory(info)
            } else {
                guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
                    throw APIError.runtimeMissing
                }
                goalService = HTTPGoalWindowsService(baseURL: baseURL, readToken: info.readToken)
            }
            async let trendsLoad = trendsService.trends(date: nil, window: 20, days: 7, limit: 30)
            async let goalsLoad = goalService.goalWindows(at: nil, hours: 24, limit: 14)
            do {
                let loaded = try await trendsLoad
                response = loaded
                if !loaded.boards.contains(where: { $0.key == selectedBoardKey }) {
                    selectedBoardKey = loaded.boards.first?.key ?? "result"
                }
            } catch {
                response = nil
                message = "Nem sikerült betölteni a trendeket: \(Self.userMessage(error))"
            }
            do {
                goalWindows = try await goalsLoad
            } catch {
                goalWindows = nil
                goalMessage = "A gólablakok nem tölthetők be: \(Self.userMessage(error))"
            }
        } catch {
            response = nil
            goalWindows = nil
            message = "Nem sikerült betölteni a trendeket: \(Self.userMessage(error))"
            goalMessage = "A gólablakok nem tölthetők be: \(Self.userMessage(error))"
        }
    }

    private static func userMessage(_ error: Error) -> String {
        (error as? APIError)?.userMessage ?? error.localizedDescription
    }
}
