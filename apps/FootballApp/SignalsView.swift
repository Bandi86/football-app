import SwiftUI
import FootballAppCore

/// A Jelzések oldal akadálymentességi azonosítói — nézet és tesztek közös forrása.
enum SignalsAX {
    static let view = "signals.view"
    static let title = "signals.title"
    static let summary = "signals.summary"
    static let reload = "signals.reload"
    static let loading = "signals.loading"
    static let error = "signals.error"
    static let retry = "signals.retry"
    static let empty = "signals.empty"
    static let upcomingToggle = "signals.upcoming"
    static let prevDay = "signals.day.prev"
    static let nextDay = "signals.day.next"
    static let today = "signals.day.today"
    static let competition = "signals.competition"

    static func market(_ key: String) -> String { "signals.market.\(key)" }
    static func outcome(_ key: String) -> String { "signals.outcome.\(key)" }
    static func limit(_ n: Int) -> String { "signals.limit.\(n)" }
    static func minAvg(_ value: Int?) -> String { "signals.minAvg.\(value.map(String.init) ?? "none")" }
    static func row(_ index: Int) -> String { "signals.row.\(index)" }

    static let all = [
        view, title, summary, reload, loading, error, retry, empty,
        upcomingToggle, prevDay, nextDay, today, competition,
        market("all"), market("cards"), market("corners"),
        outcome("all"), limit(5), limit(10), limit(20),
        minAvg(nil), minAvg(50), minAvg(60), minAvg(70), row(0)
    ]
}

/// Reggeli, meccs előtti „Top jelzések”: a nap el nem kezdődött meccsei közül
/// piac + vonal/kimenet, verseny, Top N és minimum Átlag % szerint szűrhető,
/// Átlag % (saját modell + Forebet) csökkenő sorrendben.
struct SignalsView: View {
    private struct MarketOption: Identifiable {
        let key: String
        let label: String
        var id: String { key }
    }

    private static let markets: [MarketOption] = [
        MarketOption(key: "all", label: "Összes"),
        MarketOption(key: "cards", label: "Kártyák"),
        MarketOption(key: "corners", label: "Szögletek"),
        MarketOption(key: "ou", label: "Gólszám"),
        MarketOption(key: "btts", label: "BTTS"),
        MarketOption(key: "1x2", label: "1X2"),
        MarketOption(key: "dc", label: "Dupla esély"),
        MarketOption(key: "dnb", label: "DNB"),
        MarketOption(key: "home_clean_sheet", label: "Hazai clean sheet"),
        MarketOption(key: "away_clean_sheet", label: "Vendég clean sheet"),
        MarketOption(key: "odd_even", label: "Páratlan/Páros"),
        MarketOption(key: "ht_1x2", label: "Félidő"),
    ]

    @State private var selectedDate = Calendar.current.startOfDay(for: Date())
    @State private var upcomingOnly = true
    @State private var selectedMarket = "all"
    @State private var selectedOutcome = "all"
    @State private var limit = 5
    @State private var minAvg: Int? = nil
    @State private var selectedCompetition: String? = nil
    @State private var response: SignalsResponseDTO?
    @State private var isLoading = true
    @State private var message = ""
    private let serviceFactory: ((RuntimeInfo) -> SignalsServing)?

    init(serviceFactory: ((RuntimeInfo) -> SignalsServing)? = nil) {
        self.serviceFactory = serviceFactory
    }

    private var loadSignature: String {
        "\(DayBoundary.dateKey(for: selectedDate))|\(upcomingOnly)|\(selectedMarket)|\(selectedOutcome)|\(limit)|\(minAvg.map(String.init) ?? "-")|\(selectedCompetition ?? "-")"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
                    filterPanel

                    if isLoading {
                        ProgressView("Jelzések betöltése…")
                            .font(.appText(12))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 20)
                            .accessibilityIdentifier(SignalsAX.loading)
                    }

                    if !message.isEmpty {
                        errorCard
                    }

                    if let response {
                        if response.signals.isEmpty {
                            emptyState
                        } else {
                            ForEach(Array(response.signals.enumerated()), id: \.element.id) { index, row in
                                signalRow(row, index: index)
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
        .accessibilityIdentifier(SignalsAX.view)
        .task(id: loadSignature) { await load() }
    }

    // MARK: - Fejléc

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Jelzések")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(SignalsAX.title)
                Text(response.map(SignalsPresentation.summaryText)
                     ?? "Meccs előtti valószínűségi rangsor")
                    .font(.appText(12))
                    .foregroundStyle(AppTheme.secondaryText)
                    .monospacedDigit()
                    .accessibilityIdentifier(SignalsAX.summary)
            }
            Spacer()
            HStack(spacing: AppTheme.Spacing.s) {
                Button {
                    selectedDate = Calendar.current.date(byAdding: .day, value: -1, to: selectedDate) ?? selectedDate
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityLabel("Előző nap")
                .accessibilityIdentifier(SignalsAX.prevDay)

                Text(SignalsPresentation.dateTitle(DayBoundary.dateKey(for: selectedDate)))
                    .font(.appText(11, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .monospacedDigit()

                Button {
                    selectedDate = Calendar.current.date(byAdding: .day, value: 1, to: selectedDate) ?? selectedDate
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityLabel("Következő nap")
                .accessibilityIdentifier(SignalsAX.nextDay)

                Button {
                    selectedDate = Calendar.current.startOfDay(for: Date())
                } label: {
                    Text("Ma")
                        .font(.appLabel(10))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(SignalsAX.today)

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
                .accessibilityLabel("Jelzések újratöltés")
                .accessibilityIdentifier(SignalsAX.reload)
            }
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
                .accessibilityIdentifier(SignalsAX.error)
            Button {
                Task { await load() }
            } label: {
                Text("Újratöltés")
                    .font(.appText(12, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Jelzések újrapróbálása")
            .accessibilityIdentifier(SignalsAX.retry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AppTheme.Spacing.m)
        .appCard(elevated: false)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("Nincs jelzés ezekre a szűrőkre")
                .font(.appText(14, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text("A kiválasztott naphoz, piachoz és küszöbhöz nincs elég modell- vagy Forebet-valószínűség.")
                .font(.appText(12))
                .foregroundStyle(AppTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(elevated: false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(SignalsAX.empty)
    }

    // MARK: - Szűrők

    private var filterPanel: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            HStack(spacing: AppTheme.Spacing.m) {
                Button {
                    upcomingOnly.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: upcomingOnly ? "clock.badge.checkmark" : "calendar")
                            .font(.system(size: 12))
                        Text(upcomingOnly ? "Csak előre" : "Egész nap")
                            .font(.appText(11, weight: .semibold))
                    }
                    .foregroundStyle(upcomingOnly ? AppTheme.liveGreen : AppTheme.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(upcomingOnly ? AppTheme.liveGreen.opacity(0.5) : AppTheme.hairline))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(SignalsAX.upcomingToggle)

                Spacer()

                Text("Átlag % = modell + Forebet")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.tertiaryText)
            }

            chipRow(Self.markets.map { ($0.key, $0.label, nil) },
                    selected: selectedMarket,
                    identifier: { SignalsAX.market($0) }) { key in
                selectedMarket = key
                selectedOutcome = "all"
            }

            let outcomes = visibleOutcomes
            if !outcomes.isEmpty {
                chipRow([("all", "Minden kimenet", nil)] + outcomes.map { ($0.key, $0.label, $0.count) },
                        selected: selectedOutcome,
                        identifier: { SignalsAX.outcome($0) }) { key in
                    selectedOutcome = key
                }
            }

            HStack(spacing: AppTheme.Spacing.s) {
                Text("TOP").sectionLabel()
                ForEach([5, 10, 20], id: \.self) { value in
                    chipButton("\(value)", active: limit == value,
                               identifier: SignalsAX.limit(value)) { limit = value }
                }
                Text("MIN. %").sectionLabel().padding(.leading, AppTheme.Spacing.s)
                ForEach([nil, 50, 60, 70], id: \.self) { value in
                    chipButton(value.map { "≥\($0)%" } ?? "Nincs",
                               active: minAvg == value,
                               identifier: SignalsAX.minAvg(value)) { minAvg = value }
                }
            }

            if let facets = response?.facets, !facets.competitions.isEmpty {
                Menu {
                    Button("Összes verseny") { selectedCompetition = nil }
                    ForEach(facets.competitions) { comp in
                        Button("\(comp.label) (\(comp.count))") { selectedCompetition = comp.key }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trophy")
                            .font(.system(size: 11))
                        Text(selectedCompetition.flatMap { key in
                            facets.competitions.first { $0.key == key }?.label
                        } ?? "Összes verseny")
                            .font(.appText(11, weight: .medium))
                    }
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(AppTheme.hairline))
                }
                .accessibilityLabel("Verseny szűrő")
                .accessibilityIdentifier(SignalsAX.competition)
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(elevated: false)
    }

    private var visibleOutcomes: [SignalFacetDTO] {
        guard let facets = response?.facets else { return [] }
        let list = selectedMarket == "all"
            ? facets.outcomes
            : facets.outcomes.filter { $0.key.hasPrefix("\(selectedMarket):") }
        return Array(list.prefix(16))
    }

    private func chipRow(_ items: [(String, String, Int?)], selected: String,
                         identifier: @escaping (String) -> String,
                         onSelect: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: AppTheme.Spacing.s) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let (key, label, count) = item
                    chipButton(label, count: count, active: selected == key,
                               identifier: identifier(key)) { onSelect(key) }
                }
            }
        }
    }

    private func chipButton(_ label: String, count: Int? = nil, active: Bool,
                            identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(label)
                    .font(.appText(11, weight: active ? .semibold : .medium))
                    .lineLimit(1)
                if let count {
                    Text("\(count)")
                        .font(.appLabel(9))
                        .monospacedDigit()
                        .foregroundStyle(active ? AppTheme.accent : AppTheme.tertiaryText)
                }
            }
            .foregroundStyle(active ? AppTheme.primaryText : AppTheme.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(active ? AppTheme.surfaceElevated : AppTheme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(active ? AppTheme.accent.opacity(0.6) : AppTheme.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Jelzés-sor

    private func signalRow(_ row: SignalRowDTO, index: Int) -> some View {
        let tone = Self.toneColor(row.avgPct)
        return HStack(alignment: .top, spacing: AppTheme.Spacing.m) {
            Text("\(row.rank)")
                .font(.scoreboard(16))
                .foregroundStyle(AppTheme.tertiaryText)
                .frame(width: 24, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.s) {
                    Text(row.title)
                        .font(.appLabel(10))
                        .foregroundStyle(AppTheme.accent)
                        .lineLimit(1)
                    Spacer()
                    Text(SignalsPresentation.percent(row.avgPct))
                        .font(.scoreboard(20))
                        .foregroundStyle(tone)
                        .monospacedDigit()
                }
                Text(SignalsPresentation.matchTitle(row))
                    .font(.appText(14, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(row.kickoffLocal)
                        .font(.appText(11, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText)
                        .monospacedDigit()
                    Text("· \(row.competitionName)")
                        .font(.appText(10))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                    Spacer()
                }
                HStack(spacing: AppTheme.Spacing.m) {
                    detailChip("Modell", SignalsPresentation.percent(row.modelPct))
                    detailChip("Forebet", SignalsPresentation.percent(row.forebetPct))
                    detailChip("Fair piac", SignalsPresentation.percent(row.fairMarketPct))
                    detailChip("Odds", SignalsPresentation.odds(row.bestOdds))
                }
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SignalsPresentation.rowAccessibilityLabel(row))
        .accessibilityIdentifier(SignalsAX.row(index))
    }

    private func detailChip(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased())
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.tertiaryText)
            Text(value)
                .font(.appText(11, weight: .semibold))
                .foregroundStyle(value == "–" ? AppTheme.tertiaryText : AppTheme.primaryText)
                .monospacedDigit()
        }
    }

    private static func toneColor(_ avg: Double) -> Color {
        if avg >= 65 { return AppTheme.liveGreen }
        if avg >= 50 { return AppTheme.accent }
        return AppTheme.secondaryText
    }

    // MARK: - Betöltés

    private func load() async {
        isLoading = true
        message = ""
        defer { isLoading = false }
        do {
            let info = try RuntimeInfoLoader().load()
            let service: SignalsServing
            if let serviceFactory {
                service = serviceFactory(info)
            } else {
                guard let baseURL = URL(string: "http://127.0.0.1:\(info.port)") else {
                    throw APIError.runtimeMissing
                }
                service = HTTPSignalsService(baseURL: baseURL, readToken: info.readToken)
            }
            let loaded = try await service.signals(
                date: DayBoundary.dateKey(for: selectedDate),
                upcomingOnly: upcomingOnly,
                market: selectedMarket,
                line: nil,
                outcome: selectedOutcome,
                competitionId: selectedCompetition,
                minAvgPct: minAvg.map(Double.init),
                require: nil,
                limit: limit
            )
            response = loaded
            if selectedOutcome != "all",
               !loaded.facets.outcomes.contains(where: { $0.key == selectedOutcome }) {
                selectedOutcome = "all"
            }
        } catch {
            response = nil
            message = "Nem sikerült betölteni a jelzéseket: \(Self.userMessage(error))"
        }
    }

    private static func userMessage(_ error: Error) -> String {
        (error as? APIError)?.userMessage ?? error.localizedDescription
    }
}
