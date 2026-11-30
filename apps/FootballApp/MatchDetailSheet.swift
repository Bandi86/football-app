import SwiftUI
import FootballAppCore

/// A szerkesztőlap célpontja: a betöltött meccs pillanatképe, hogy a mentés
/// utáni újratöltés ne tüntesse el a lap tartalmát.
private struct ManualEditTarget: Identifiable {
    let detail: MatchDetail
    var id: UUID { detail.id }
}

/// Egyetlen prezentációs pont: több `.sheet` ugyanahhoz a nézethez rendre
/// elveszíti az újonnan beállított értéket (l. S1 UI-teszt tapasztalat).
private enum DetailOverlay: Identifiable {
    case manual(ManualEditTarget)
    case match(SelectedMatch)
    case entity(EntityTarget)
    case player(UUID)

    var id: UUID {
        switch self {
        case .manual(let target): return target.id
        case .match(let target): return target.id
        case .entity(let target): return target.id
        case .player(let id): return id
        }
    }
}

/// A meccs-részletezés közös gazdája: a modalis sheet és a főoldal jobb
/// panelje is ezt rajzolja. Minden szakasz adatvezérelt — ami hiányzik, az
/// nem jelenik meg, hamis értéket nem rajzolunk. Egy helyen marad a betöltés,
/// a hibaállapot és a kapcsolódó lapok (manuális szerkesztés, meccs, csapat,
/// verseny, játékos) kezelése is.
struct MatchDetailPane: View {
    let matchId: UUID
    /// Láncolt meccslapnál a fejléc „Vissza" gombot mutat.
    var isPresentedInChain = false
    /// Bezáró gomb: a sheet a `dismiss`-t, a beágyazott panel a kijelölés
    /// törlését küldi ide. `nil` esetén nincs bezáró gomb.
    var onClose: (() -> Void)? = nil
    var headerTitle = "Meccs"
    /// A tartalom maximális szélessége. A sheet a régi 860 pt-et használja,
    /// a széles jobb panel viszont kihasználja a rendelkezésre álló helyet.
    var contentMaxWidth: CGFloat? = nil

    @State private var model = MatchDetailModel()
    @State private var overlay: DetailOverlay?

    private var accessibilityPrefix: String {
        isPresentedInChain ? "match.detail.\(matchId.uuidString)" : "match.detail"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if isPresentedInChain {
                    Button("Vissza") { overlay = nil }
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.accent)
                        .accessibilityIdentifier("match.detail.back")
                        .onExitCommand { overlay = nil }
                }
                Text(headerTitle)
                    .font(.appLabel(11))
                    .tracking(2.4)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier(accessibilityPrefix)
                Spacer()
                Button {
                    overlay = model.detail.map { .manual(ManualEditTarget(detail: $0)) }
                } label: {
                    Label("Meccs szerkesztése", systemImage: "square.and.pencil")
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.detail == nil ? AppTheme.tertiaryText : AppTheme.accent)
                .disabled(model.detail == nil)
                .help(model.detail == nil
                      ? "A szerkesztés a meccs betöltése után érhető el."
                      : "Kezdés, státusz és eredmény szerkesztése")
                .accessibilityIdentifier("match.detail.manual")
                if let onClose {
                    Button("Bezárás", action: onClose)
                        .buttonStyle(.plain)
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .padding(.horizontal, AppTheme.Spacing.xl)
            .padding(.vertical, AppTheme.Spacing.m)

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            content
        }
        .task(id: matchId) { await model.load(matchId: matchId) }
        .sheet(item: $overlay) { target in
            switch target {
            case .manual(let edit):
                ManualResultSheet(model: model, detail: edit.detail)
            case .match(let match):
                MatchDetailSheet(matchId: match.id, isPresentedInChain: true)
            case .entity(let entity):
                if entity.kind == "competition" {
                    CompetitionSheet(competitionId: entity.id, name: entity.name)
                } else {
                    TeamSheet(teamId: entity.id, name: entity.name)
                }
            case .player(let playerId):
                PlayerView(id: playerId)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: {
                Task { await model.load(matchId: matchId) }
            })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let detail):
            MatchDetailContent(
                detail: detail,
                micro: model.micro,
                markets: model.markets,
                prediction: model.prediction,
                notes: model.notes,
                history: model.history,
                onAddNote: { body, kind in
                    try? await model.addNote(matchId: detail.id, body: body, kind: kind)
                },
                logos: model.logos,
                contentMaxWidth: contentMaxWidth,
                accessibilityPrefix: accessibilityPrefix,
                onSelectMatch: { overlay = .match(SelectedMatch(id: $0)) },
                onSelectTeam: { id, name in
                    overlay = .entity(EntityTarget(id: id, name: name, kind: "team"))
                },
                onSelectCompetition: { id, name in
                    overlay = .entity(EntityTarget(id: id, name: name, kind: "competition"))
                },
                onSelectPlayer: { overlay = .player($0) }
            )
        }
    }
}

/// A régi modalis megjelenítés: mostantól csak vékony burkoló, hogy a
/// tartalom és a sheet/bezárás viselkedése ne ágazzon kétfelé.
struct MatchDetailSheet: View {
    let matchId: UUID
    var isPresentedInChain = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MatchDetailPane(
            matchId: matchId,
            isPresentedInChain: isPresentedInChain,
            onClose: { dismiss() }
        )
        .frame(minWidth: 720, minHeight: 620)
        .background(AppTheme.background)
    }
}

/// Teljes meccsszerkesztő lap: kezdés, státusz, pontosság, eredmény-blokkok
/// és a kötelező indoklás. A payloadot a `ManualEditRules` építi, a lap csak
/// megjelenít és összegyűjt; a kiszolgáló hibaszövegét változtatás nélkül
/// jeleníti meg.
struct ManualResultSheet: View {
    let model: MatchDetailModel
    let detail: MatchDetail
    @Environment(\.dismiss) private var dismiss

    @State private var status: String
    @State private var kickoff: Date
    @State private var precision: String
    @State private var homeFt: String
    @State private var awayFt: String
    @State private var homeHt: String
    @State private var awayHt: String
    @State private var homeEt: String
    @State private var awayEt: String
    @State private var homePens: String
    @State private var awayPens: String
    @State private var note = ""
    @State private var showValidation = false

    init(model: MatchDetailModel, detail: MatchDetail) {
        self.model = model
        self.detail = detail
        let initialPrecision = KickoffPrecision(rawValue: detail.kickoffPrecision) ?? .exact
        let initialStatus = ManualEditRules.statuses.contains(detail.status) ? detail.status : "scheduled"
        let initialKickoff = initialPrecision == .dateOnly
            ? ManualEditRules.dateOnlyPlaceholder(for: detail.kickoffAt)
            : detail.kickoffAt
        _status = State(initialValue: initialStatus)
        _kickoff = State(initialValue: initialKickoff)
        _precision = State(initialValue: initialPrecision.rawValue)
        _homeFt = State(initialValue: Self.scoreText(detail.homeFt))
        _awayFt = State(initialValue: Self.scoreText(detail.awayFt))
        _homeHt = State(initialValue: Self.scoreText(detail.homeHt))
        _awayHt = State(initialValue: Self.scoreText(detail.awayHt))
        _homeEt = State(initialValue: Self.scoreText(detail.homeEt))
        _awayEt = State(initialValue: Self.scoreText(detail.awayEt))
        _homePens = State(initialValue: Self.scoreText(detail.homePens))
        _awayPens = State(initialValue: Self.scoreText(detail.awayPens))
    }

    private static func scoreText(_ value: Int?) -> String {
        value.map(String.init) ?? ""
    }

    private var isDateOnly: Bool {
        precision == KickoffPrecision.dateOnly.rawValue
    }

    /// A pickerek a verseny időzónájában jelennek meg; `date_only` esetén
    /// UTC-ben, mert a naptári nap a 12:00Z helyőrző UTC-dátuma.
    private var displayTimeZone: TimeZone {
        ManualEditRules.kickoffTimeZone(
            competitionTimezone: detail.competitionTimezone,
            precision: precision
        )
    }

    private var ftHome: Int? { ManualEditRules.parseScore(homeFt) }
    private var ftAway: Int? { ManualEditRules.parseScore(awayFt) }
    private var etHome: Int? { ManualEditRules.parseScore(homeEt) }
    private var etAway: Int? { ManualEditRules.parseScore(awayEt) }

    private var currentDecidedBy: String? {
        ManualEditRules.decidedBy(
            status: status,
            homeFt: ftHome,
            awayFt: ftAway,
            homeEt: etHome,
            awayEt: etAway,
            homePens: ManualEditRules.parseScore(homePens),
            awayPens: ManualEditRules.parseScore(awayPens)
        )
    }

    private var validation: ManualEditRules.ManualEditValidation {
        ManualEditRules.validate(
            status: status,
            homeFt: homeFt,
            awayFt: awayFt,
            homeHt: homeHt,
            awayHt: awayHt,
            homeEt: homeEt,
            awayEt: awayEt,
            homePens: homePens,
            awayPens: awayPens,
            note: note
        )
    }

    private var errorMessage: String? {
        if let error = model.submitError {
            return error.userMessage
        }
        guard showValidation, !validation.isValid else { return nil }
        return validation.errors.joined(separator: "\n")
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
            form
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
            footer
        }
        .frame(width: 560)
        .background(AppTheme.background)
        .accessibilityIdentifier("manual.editor")
        .onAppear { model.submitError = nil }
        .onChange(of: precision) { _, newValue in
            guard newValue == KickoffPrecision.dateOnly.rawValue else { return }
            kickoff = ManualEditRules.dateOnlyPlaceholder(for: kickoff)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Meccs szerkesztése")
                    .font(.appText(16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("\(detail.homeName) – \(detail.awayName)")
                    .font(.appLabel(11))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            Spacer()
            Button("Bezárás") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.vertical, AppTheme.Spacing.m)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
            scheduleSection
            if ManualEditRules.allowsResult(for: status) {
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
                resultSection
            }
            Rectangle().fill(AppTheme.hairline).frame(height: 1)
            noteSection
        }
        .padding(AppTheme.Spacing.xl)
    }

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            Text("Kezdés és státusz").sectionLabel()

            HStack(spacing: AppTheme.Spacing.l) {
                Picker("Státusz", selection: $status) {
                    ForEach(ManualEditRules.statuses, id: \.self) { value in
                        Text(ManualEditRules.statusLabel(for: value)).tag(value)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("manual.status")

                Picker("Pontosság", selection: $precision) {
                    ForEach(KickoffPrecision.allCases, id: \.rawValue) { option in
                        Text(option.label).tag(option.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("manual.precision")
            }

            HStack(spacing: AppTheme.Spacing.l) {
                DatePicker("Dátum", selection: $kickoff, displayedComponents: [.date])
                    .environment(\.timeZone, displayTimeZone)
                    .accessibilityIdentifier("manual.kickoff.date")

                DatePicker("Idő", selection: $kickoff, displayedComponents: [.hourAndMinute])
                    .environment(\.timeZone, displayTimeZone)
                    .disabled(isDateOnly)
                    .accessibilityIdentifier("manual.kickoff.time")
            }

            if isDateOnly {
                Text("Csak dátum: a kezdés 12:00 UTC helyőrzővel kerül a rendszerbe, az idő szerkesztése letiltva.")
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
    }

    private var resultSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.m) {
            Text("Eredmény").sectionLabel()

            scoreRow(
                "Rendes játékidő (FT)",
                home: $homeFt,
                away: $awayFt,
                homeID: "manual.home_ft",
                awayID: "manual.away_ft"
            )
            if ManualEditRules.showsHalftime(for: status) {
                scoreRow(
                    "Félidő (HT)",
                    home: $homeHt,
                    away: $awayHt,
                    homeID: "manual.home_ht",
                    awayID: "manual.away_ht"
                )
            }
            if ManualEditRules.showsExtraTime(for: status, homeFt: ftHome, awayFt: ftAway) {
                scoreRow(
                    "Hosszabbítás (ET)",
                    home: $homeEt,
                    away: $awayEt,
                    homeID: "manual.home_et",
                    awayID: "manual.away_et"
                )
            }
            if ManualEditRules.showsPenalties(
                for: status,
                homeFt: ftHome,
                awayFt: ftAway,
                homeEt: etHome,
                awayEt: etAway
            ) {
                scoreRow(
                    "Tizenegyesek (PENS)",
                    home: $homePens,
                    away: $awayPens,
                    homeID: "manual.home_pens",
                    awayID: "manual.away_pens"
                )
            }

            HStack {
                Text("Döntés módja")
                    .font(.appText(13))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Text(ManualEditRules.decidedByLabel(currentDecidedBy))
                    .font(.appText(13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier("manual.decided_by")
            }
            if status == "awarded" {
                Text("Megítélt meccsnél csak a rendes játékidő eredménye szerkeszthető.")
                    .font(.appLabel(10))
                    .foregroundStyle(AppTheme.tertiaryText)
            }
        }
    }

    private func scoreRow(
        _ title: String,
        home: Binding<String>,
        away: Binding<String>,
        homeID: String,
        awayID: String
    ) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Text(title)
                .font(.appText(13))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 190, alignment: .leading)
            TextField("", text: home)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(width: 72)
                .accessibilityLabel("\(title) – hazai")
                .accessibilityIdentifier(homeID)
            Text("–")
                .font(.appText(13))
                .foregroundStyle(AppTheme.tertiaryText)
            TextField("", text: away)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .frame(width: 72)
                .accessibilityLabel("\(title) – vendég")
                .accessibilityIdentifier(awayID)
            Spacer(minLength: 0)
        }
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("Indoklás").sectionLabel()
            TextField("Miért módosítod a meccset? (kötelező)", text: $note, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Indoklás (kötelező)")
                .accessibilityIdentifier("manual.note")
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            if let message = errorMessage {
                Text(message)
                    .font(.appLabel(11))
                    .foregroundStyle(AppTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("manual.error")
            }
            HStack {
                Button("Mégse") { dismiss() }
                    .buttonStyle(.plain)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Button(model.isSubmitting ? "Mentés…" : "Mentés") { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isSubmitting)
                    .accessibilityIdentifier("manual.submit")
            }
        }
        .padding(.horizontal, AppTheme.Spacing.xl)
        .padding(.vertical, AppTheme.Spacing.m)
    }

    private func save() {
        showValidation = true
        guard validation.isValid else { return }
        let request = ManualEditRules.makeRequest(
            status: status,
            kickoffAt: kickoff,
            kickoffPrecision: precision,
            homeFt: homeFt,
            awayFt: awayFt,
            homeHt: homeHt,
            awayHt: awayHt,
            homeEt: homeEt,
            awayEt: awayEt,
            homePens: homePens,
            awayPens: awayPens,
            note: note
        )
        Task {
            await model.submitEdit(matchId: detail.id, request: request)
            if model.submitError == nil { dismiss() }
        }
    }
}

struct MatchDetailContent: View {
    let detail: MatchDetail
    let micro: MatchMicro?
    let markets: MarketsResponseDTO?
    let prediction: ShadowPrediction?
    let notes: [MatchNoteDTO]
    let history: [HistoryEntryDTO]
    let onAddNote: (String, String) async -> Void
    let logos: LogoStore
    /// `nil` = kitölti a rendelkezésre álló szélességet (jobb panel).
    var contentMaxWidth: CGFloat? = 860
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void
    /// Entitáslinkek: a csapat és a verseny azonosítója a `MatchDetail`-ből jön.
    let onSelectTeam: (UUID, String) -> Void
    let onSelectCompetition: (UUID, String) -> Void
    let onSelectPlayer: (UUID) -> Void

    /// A kezdés egységes megjelenítése: `date_only` esetén nincs hamis óra.
    private var kickoffDisplay: DetailPresentation.KickoffDisplay {
        DetailPresentation.kickoffDisplay(
            precision: detail.kickoffPrecision,
            kickoffAt: detail.kickoffAt
        )
    }

    /// Ugyanaz az elavultsági szabály, mint a napi kártyán: a 6 óránál
    /// régebbi `live` sor nem számít élőnek.
    private var isLive: Bool {
        MatchCardModel.isLiveNow(
            status: detail.status,
            kickoffAt: detail.kickoffAt,
            now: Date()
        )
    }

    /// A kijelzett/olvasott státusz a hero szabálya szerint.
    private var effectiveStatus: String {
        MatchCardModel.effectiveStatus(
            status: detail.status,
            kickoffAt: detail.kickoffAt,
            now: Date()
        )
    }

    /// A hero eredménye ugyanabból a szabályból jön, mint a kártyáé: a
    /// hosszabbításos meccsnél nem esik vissza a rendes játékidőre, és a
    /// jelzés a megjelenített számhoz tartozik.
    private var scoreDisplay: ScoreDisplay? {
        ScoreDisplay(
            homeFt: detail.homeFt, awayFt: detail.awayFt,
            homeEt: detail.homeEt, awayEt: detail.awayEt,
            homePens: detail.homePens, awayPens: detail.awayPens
        )
    }

    private var scoreText: String { scoreDisplay?.text ?? "–" }

    private var scoreNote: String? { scoreDisplay?.note }

    private var hasStats: Bool {
        let counters: [Int?] = [
            detail.homeShots, detail.awayShots, detail.homeShotsOnTarget,
            detail.awayShotsOnTarget, detail.homeCorners, detail.awayCorners,
            detail.homeYellow, detail.awayYellow, detail.homeRed, detail.awayRed,
            detail.homeFouls, detail.awayFouls,
        ]
        return counters.contains { $0 != nil } || detail.homeXg != nil || detail.awayXg != nil
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedSection: Section = .overview

    /// A részletező szekciói. A hiány maga is információ: a szekció akkor is
    /// megjelenik a sávban, ha az adata nincs — ilyenkor letiltott, halvány gomb.
    private enum Section: String, CaseIterable {
        case overview
        case prematch
        case events
        case h2h
        case stats
        case lineups
        case shots
        case odds
        case research

        var title: String {
            switch self {
            case .overview: return "Áttekintés"
            case .prematch: return "Pre-match"
            case .events: return "Események"
            case .h2h: return "Egymás ellen"
            case .stats: return "Statisztika"
            case .lineups: return "Felállás"
            case .shots: return "Lövések"
            case .odds: return "Odds"
            case .research: return "Research"
            }
        }

        var symbol: String {
            switch self {
            case .overview: return "rectangle.grid.1x2"
            case .prematch: return "chart.line.uptrend.xyaxis"
            case .events: return "clock.arrow.circlepath"
            case .h2h: return "arrow.left.arrow.right"
            case .stats: return "chart.bar.xaxis"
            case .lineups: return "sportsball"
            case .shots: return "scope"
            case .odds: return "percent"
            case .research: return "sparkles"
            }
        }

        func anchorID(prefix: String) -> String { "\(prefix).anchor.\(rawValue)" }
        func controlID(prefix: String) -> String { "\(prefix).section.\(rawValue)" }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                sectionNavigation(proxy: proxy)
                Rectangle().fill(AppTheme.hairline).frame(height: 1)
                ScrollView {
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.xl) {
                        detailSection(.overview) { overviewContent }
                        if isAvailable(.events) {
                            detailSection(.events) { eventsContent }
                        }
                        if isAvailable(.prematch) {
                            detailSection(.prematch) { prematchContent }
                        }
                        if isAvailable(.h2h) {
                            detailSection(.h2h) { h2hContent }
                        }
                        if isAvailable(.stats) {
                            detailSection(.stats) { statsContent }
                        }
                        if isAvailable(.lineups) {
                            detailSection(.lineups) { lineupsContent }
                        }
                        if isAvailable(.shots) {
                            detailSection(.shots) { shotsContent }
                        }
                        if isAvailable(.odds) {
                            detailSection(.odds) { oddsContent }
                        }
                        if isAvailable(.research) {
                            detailSection(.research) { researchContent }
                        }
                    }
                    .padding(AppTheme.Spacing.xl)
                    .frame(maxWidth: contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func sectionNavigation(proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: AppTheme.Spacing.s) {
            ForEach(Section.allCases, id: \.self) { section in
                Button {
                    selectedSection = section
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        proxy.scrollTo(section.anchorID(prefix: accessibilityPrefix), anchor: .top)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                        Text(section.title)
                            .font(.appLabel(10))
                            .foregroundStyle(AppTheme.primaryText)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 32)
                    .background(
                        selectedSection == section ? AppTheme.accent.opacity(0.18) : AppTheme.surface,
                        in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
                            .stroke(
                                selectedSection == section ? AppTheme.accent.opacity(0.5) : .clear,
                                lineWidth: 1
                            )
                    }
                    .opacity(isAvailable(section) ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(!isAvailable(section))
                .accessibilityIdentifier(section.controlID(prefix: accessibilityPrefix))
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(selectedSection == section ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AppTheme.Spacing.xl)
        .frame(minWidth: .infinity)
        }
        .padding(.vertical, 10)
        .background(AppTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Meccsrészletező szekciók")
        .accessibilityIdentifier("\(accessibilityPrefix).sections")
    }

    private func detailSection<Content: View>(
        _ section: Section,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.l) {
            content()
        }
        .id(section.anchorID(prefix: accessibilityPrefix))
    }

    private func isAvailable(_ section: Section) -> Bool {
        switch section {
        case .overview:
            return true
        case .prematch:
            return detail.homePrematch != nil || detail.awayPrematch != nil
        case .events:
            return !(detail.incidents ?? []).isEmpty
                || TimelineEmptyStateRules.shouldShowTimelineEmptyState(
                    status: detail.status,
                    incidents: detail.incidents
                )
        case .h2h:
            return detail.h2hSummary != nil
                || !(detail.headToHead ?? []).isEmpty
                || !(detail.homeForm ?? []).isEmpty
                || !(detail.awayForm ?? []).isEmpty
                || !(detail.homeNext ?? []).isEmpty
                || !(detail.awayNext ?? []).isEmpty
        case .stats:
            return hasStats || !(detail.tableSlice ?? []).isEmpty
        case .lineups:
            return !(micro?.lineups.isEmpty ?? true) || !(micro?.playerStats.isEmpty ?? true)
        case .shots:
            return !(micro?.shots.isEmpty ?? true)
        case .odds:
            return detail.odds?.hasAnyValue == true || !(markets?.quotes.isEmpty ?? true)
                || prediction != nil
        case .research:
            return detail.insight != nil || !(detail.links ?? []).isEmpty
                || !notes.isEmpty || !history.isEmpty
        }
    }

    @ViewBuilder
    private var overviewContent: some View {
        // S233: a csapatcímeres hero elöl — a bevezető csak utána jön.
        MatchHeroHeader(
            detail: detail,
            scoreText: scoreText,
            scoreNote: scoreNote,
            isLive: isLive,
            logos: logos,
            accessibilityPrefix: accessibilityPrefix,
            onSelectTeam: onSelectTeam,
            onSelectCompetition: onSelectCompetition
        )


        if let note = MatchCardModel.unresolvedPairNote(home: detail.homeName,
                                                        away: detail.awayName) {
            Text(note)
                .font(.appLabel(10))
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("\(accessibilityPrefix).unresolved-pair")
        }

        // Törölt/elhalasztott/félbeszakadt meccsnél a félidő/hosszabbítás/
        // tizenegyes sorok sem érvényes eredményt mutatnak, ezért rejtve vannak.
        if DetailPresentation.voidResultNote(status: detail.status) == nil,
           detail.homeHt != nil || detail.homeEt != nil || detail.homePens != nil {
            periodChips
        }

        VerificationStrip(
            gateState: detail.gateState,
            ruleSetVersion: detail.gateRuleSetVersion,
            evaluatedAt: detail.gateEvaluatedAt,
            blockers: detail.gateBlockers
        )
        .accessibilityIdentifier("\(accessibilityPrefix).verification")

        if detail.insight?.previewHu != nil {
            DetailSectionCard(title: "Bevezető", symbol: "text.alignleft",
                              warning: "Generált — nem ellenőrzött",
                              accessibilityID: "\(accessibilityPrefix).block.intro.card") {
                IntroBlock(
                    preview: detail.insight?.previewHu,
                    competition: detail.competitionName,
                    round: detail.roundLabel,
                    kickoff: kickoffDisplay.fullText,
                    status: MatchRowView.statusLabel(for: effectiveStatus),
                    accessibilityPrefix: accessibilityPrefix
                )
            }
        }

        DetailSectionCard(title: "Hiányzók, sérülések", symbol: "cross.case",
                          note: "Forrás-tény",
                          accessibilityID: "\(accessibilityPrefix).block.availability.card") {
            AvailabilityBlock(
                injuries: detail.insight?.injuries?.items ?? [],
                homeName: detail.homeName,
                awayName: detail.awayName,
                homeLogo: detail.homeLogo,
                awayLogo: detail.awayLogo,
                logos: logos,
                accessibilityPrefix: accessibilityPrefix
            )
        }

        DetailSectionCard(title: "Kulcsjátékosok", symbol: "star",
                          warning: "Forrás szerinti szerep — nem megerősített kezdő",
                          accessibilityID: "\(accessibilityPrefix).block.keyplayers.card") {
            KeyPlayersBlock(
                micro: micro,
                incidents: detail.incidents,
                homeName: detail.homeName,
                awayName: detail.awayName,
                homeLogo: detail.homeLogo,
                awayLogo: detail.awayLogo,
                logos: logos,
                accessibilityPrefix: accessibilityPrefix,
                onSelectPlayer: onSelectPlayer
            )
        }

    }

    @ViewBuilder
    private var prematchContent: some View {
        PrematchMetricsBlock(
            home: detail.homePrematch,
            away: detail.awayPrematch,
            homeName: detail.homeName,
            awayName: detail.awayName,
            accessibilityPrefix: accessibilityPrefix
        )
        if detail.insight?.seasonStats != nil {
            SeasonComparisonBlock(
                stats: detail.insight?.seasonStats,
                homeName: detail.homeName,
                awayName: detail.awayName,
                generatedAt: detail.insight?.capturedAt,
                accessibilityPrefix: accessibilityPrefix
            )
        }
    }

    @ViewBuilder
    private var h2hContent: some View {
        HeadToHeadSummaryBlock(
            summary: detail.h2hSummary,
            accessibilityPrefix: accessibilityPrefix
        )
        if let headToHead = detail.headToHead, !headToHead.isEmpty {
            HeadToHeadList(
                entries: headToHead,
                accessibilityPrefix: accessibilityPrefix,
                onSelectMatch: onSelectMatch
            )
        }
        if !(detail.homeNext ?? []).isEmpty || !(detail.awayNext ?? []).isEmpty {
            NextMatchesStrip(
                homeName: detail.homeName,
                awayName: detail.awayName,
                homeNext: detail.homeNext ?? [],
                awayNext: detail.awayNext ?? [],
                accessibilityPrefix: accessibilityPrefix,
                onSelectMatch: onSelectMatch
            )
        }
    }

    @ViewBuilder
    private var eventsContent: some View {
        if let incidents = detail.incidents, !incidents.isEmpty {
            MatchTimeline(
                homeName: detail.homeName,
                awayName: detail.awayName,
                incidents: incidents
            )
        } else if TimelineEmptyStateRules.shouldShowTimelineEmptyState(
            status: detail.status,
            incidents: detail.incidents
        ) {
            MatchTimelineEmptyState()
        }

    }

    @ViewBuilder
    private var statsContent: some View {
        if let tableSlice = detail.tableSlice, !tableSlice.isEmpty {
            StandingsSlice(
                homeName: detail.homeName,
                awayName: detail.awayName,
                rows: tableSlice,
                store: logos
            )
            .accessibilityIdentifier("\(accessibilityPrefix).table")
        }

        if hasStats {
            StatsDuel(
                homeName: detail.homeName,
                awayName: detail.awayName,
                rows: statRows,
                source: detail.statsSource
            )
            .accessibilityIdentifier("\(accessibilityPrefix).stats")
        }
    }

    @ViewBuilder
    private var lineupsContent: some View {
        if let micro, !micro.lineups.isEmpty {
            LineupPitch(
                lineups: micro.lineups,
                homeName: detail.homeName,
                awayName: detail.awayName,
                onSelectPlayer: onSelectPlayer
            )
        }
        if let micro, !micro.playerStats.isEmpty {
            PlayerStatTable(stats: micro.playerStats)
            PlayerScorecardView(stats: micro.playerStats)
            HeadToHeadScalesView(stats: micro.playerStats)
        }
    }

    @ViewBuilder
    private var shotsContent: some View {
        if let micro, !micro.shots.isEmpty {
            ShotMap(shots: micro.shots)
        }
    }

    @ViewBuilder
    private var oddsContent: some View {
        if let odds = detail.odds, odds.hasAnyValue {
            OddsMatrix(
                home: odds.home,
                draw: odds.draw,
                away: odds.away,
                bttsYes: odds.bttsYes,
                bttsNo: odds.bttsNo,
                over25: odds.over25,
                under25: odds.under25,
                source: detail.oddsSource,
                capturedAt: detail.oddsCapturedAt,
                showOneXTwo: false
            )
            .accessibilityIdentifier("\(accessibilityPrefix).odds")
        }
        if let markets, !markets.quotes.isEmpty {
            MarketOddsList(response: markets)
        }
        if let prediction {
            DetailSectionCard(
                title: "Saját predikció",
                symbol: "brain",
                warning: "NEM ELLENŐRZÖTT · SHADOW MODELL",
                accessibilityID: "\(accessibilityPrefix).block.prediction"
            ) {
                PredictionCard(prediction: prediction, market: detail.odds)
            }
        }
    }

    @ViewBuilder
    private var researchContent: some View {
        if let insight = detail.insight {
            MatchInsightView(insight: insight)
        }
        if let links = detail.links, !links.isEmpty {
            SourceLinkList(links: links)
        }
        NotesPanel(notes: notes, onAdd: onAddNote)
        HistoryPanel(entries: history)
    }

    private var metaGrid: some View {
        VStack(spacing: 0) {
            if let competitionId = detail.competitionId {
                Button {
                    onSelectCompetition(competitionId, detail.competitionName)
                } label: {
                    gridRow("Verseny", "\(detail.competitionName) · \(detail.seasonLabel)")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Verseny megnyitása: \(detail.competitionName)")
                .accessibilityIdentifier("\(accessibilityPrefix).link.competition")
            } else {
                gridRow("Verseny", "\(detail.competitionName) · \(detail.seasonLabel)")
            }
            if let homeId = detail.homeTeamId {
                Button {
                    onSelectTeam(homeId, detail.homeName)
                } label: {
                    gridRow("Hazai csapat", detail.homeName)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Csapat megnyitása: \(detail.homeName)")
                .accessibilityIdentifier("\(accessibilityPrefix).link.home.team")
            }
            if let awayId = detail.awayTeamId {
                Button {
                    onSelectTeam(awayId, detail.awayName)
                } label: {
                    gridRow("Vendég csapat", detail.awayName)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Csapat megnyitása: \(detail.awayName)")
                .accessibilityIdentifier("\(accessibilityPrefix).link.away.team")
            }
            // A `date_only` sorok kickoffAt-je csak ingest-placeholder;
            // óraként olvasni félrevezető, még a „(csak dátum)" toldalékkal is.
            gridRow("Időpont", kickoffDisplay.gridText)
            if let round = detail.roundLabel {
                gridRow("Forduló", MatchCardModel.roundText(for: round) ?? round)
            }
            gridRow("Játékvezető", detail.referee ?? "–")
            if let venue = detail.venue, let venueText = venue.displayText {
                gridRow("Stadion", venueText)
            }
            if let weather = detail.weather, let weatherText = weather.displayText {
                gridRow("Időjárás", weatherText)
            }
            if let source = DetailPresentation.sourceLabel(detail.statsSource) {
                gridRow("Statisztika forrása", source)
            }
        }
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }

    private func gridRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AppTheme.Spacing.m) {
            Text(label)
                .font(.appLabel(9))
                .tracking(1.1)
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 150, alignment: .leading)
            Text(value)
                .font(.appText(12.5))
                .foregroundStyle(AppTheme.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            Divider().overlay(AppTheme.hairline)
        }
        .padding(.horizontal, AppTheme.Spacing.m)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var periodChips: some View {
        HStack(spacing: AppTheme.Spacing.s) {
            if let hh = detail.homeHt, let ah = detail.awayHt {
                chip("Félidő", "\(hh)–\(ah)")
            }
            if let he = detail.homeEt, let ae = detail.awayEt {
                chip("120'", "\(he)–\(ae)")
            }
            if let hp = detail.homePens, let ap = detail.awayPens {
                chip("Büntetők", "\(hp)–\(ap)")
            }
            if detail.homeFt != nil {
                chip("90'", scoreText)
            }
            Spacer()
        }
    }

    private func chip(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.scoreboard(16, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
            Text(label).sectionLabel()
        }
        .padding(.horizontal, AppTheme.Spacing.m)
        .padding(.vertical, 7)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
    }

    private var statRows: [(label: String, home: Double?, away: Double?, format: String)] {
        var rows: [(String, Double?, Double?, String)] = [
            ("Kapura lövés", detail.homeShotsOnTarget.map(Double.init), detail.awayShotsOnTarget.map(Double.init), "%d"),
            ("Lövés", detail.homeShots.map(Double.init), detail.awayShots.map(Double.init), "%d"),
            ("Szöglet", detail.homeCorners.map(Double.init), detail.awayCorners.map(Double.init), "%d"),
            ("Szabálytalanság", detail.homeFouls.map(Double.init), detail.awayFouls.map(Double.init), "%d"),
            ("Sárga", detail.homeYellow.map(Double.init), detail.awayYellow.map(Double.init), "%d"),
            ("Piros", detail.homeRed.map(Double.init), detail.awayRed.map(Double.init), "%d"),
        ]
        if detail.homeXg != nil || detail.awayXg != nil {
            rows.append(("xG", detail.homeXg, detail.awayXg, "%.2f"))
        }
        return rows.filter { $0.1 != nil || $0.2 != nil }
    }
}


/// Utolsó öt meccs W/D/L chipjei csapatonként; minden chip az ellenfelet és
/// az eredményt is kimondja az akadálymentes felolvasásban.

struct StandingsSlice: View {
    let homeName: String
    let awayName: String
    let rows: [CompetitionStanding]
    let store: LogoStore

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("TABELLA · KÖRNYEZET")
                .font(.appLabel(9))
                .tracking(1.4)
                .foregroundStyle(AppTheme.secondaryText)
            header
            ForEach(rows) { row in
                rowView(row: row)
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("#").frame(width: 22, alignment: .leading)
            Text("CSAPAT").frame(maxWidth: .infinity, alignment: .leading)
            Text("M").frame(width: 22, alignment: .trailing)
            Text("GY").frame(width: 22, alignment: .trailing)
            Text("D").frame(width: 22, alignment: .trailing)
            Text("V").frame(width: 22, alignment: .trailing)
            Text("GK").frame(width: 30, alignment: .trailing)
            Text("P").frame(width: 26, alignment: .trailing)
        }
        .font(.appLabel(8))
        .tracking(1.1)
        .foregroundStyle(AppTheme.tertiaryText)
    }

    private func rowView(row: CompetitionStanding) -> some View {
        let isHome = row.name == homeName
        let isAway = row.name == awayName
        return HStack(spacing: 8) {
            Text("\(row.position).")
                .font(.appText(11, weight: .semibold))
                .foregroundStyle(isHome || isAway ? AppTheme.accent : AppTheme.secondaryText)
                .frame(width: 22, alignment: .leading)
            HStack(spacing: 6) {
                CrestLogo(name: row.name, path: row.logo, store: store, size: 14)
                Text(row.name)
                    .font(.appText(11, weight: isHome || isAway ? .semibold : .regular))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            stat("M", row.played)
            stat("GY", row.wins)
            stat("D", row.draws)
            stat("V", row.losses)
            Text(row.goalDiff > 0 ? "+\(row.goalDiff)" : "\(row.goalDiff)")
                .font(.appText(11))
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 30, alignment: .trailing)
            Text("\(row.points)")
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .frame(width: 26, alignment: .trailing)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(
            (isHome || isAway) ? AppTheme.surfaceElevated : Color.clear,
            in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
        )
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        Text("\(value)")
            .font(.appText(11))
            .foregroundStyle(AppTheme.secondaryText)
            .frame(width: 22, alignment: .trailing)
            .accessibilityLabel("\(label) \(value)")
    }
}

struct FormStrip: View {
    let homeName: String
    let awayName: String
    let homeForm: [FormEntry]
    let awayForm: [FormEntry]
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void

    @FocusState private var focusedMatch: UUID?
    @State private var hoveredMatch: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("FORMA · UTOLSÓ 5 MECCS")
                .font(.appLabel(9))
                .tracking(1.4)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("\(accessibilityPrefix).form")
            row(name: homeName, entries: homeForm)
            row(name: awayName, entries: awayForm)
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }

    private func row(name: String, entries: [FormEntry]) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Text(name)
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .frame(width: 190, alignment: .leading)
            if entries.isEmpty {
                Text("nincs korábbi lejátszott meccs")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(entries) { entry in
                    Button {
                        onSelectMatch(entry.matchId)
                    } label: {
                        Text(entry.outcome)
                            .font(.appText(11, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 28, height: 28)
                            .background(chipColor(entry.outcome), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .frame(minWidth: 36, minHeight: 36)
                    .contentShape(Rectangle())
                    .help("\(entry.isHome ? "hazai" : "vendég") \(entry.opponentName) ellen \(entry.teamGoals)–\(entry.opponentGoals)")
                    .accessibilityLabel(AccessibilityLabels.formMatchLabel(teamName: name, entry))
                    .accessibilityIdentifier(AccessibilityLabels.formMatchIdentifier(
                        for: entry.matchId,
                        detailPrefix: accessibilityPrefix
                    ))
                    .focusAccessibility(focusedMatch == entry.matchId)
                    .focusable()
                    .focused($focusedMatch, equals: entry.matchId)
                    .onKeyPress(.return) {
                        onSelectMatch(entry.matchId)
                        return .handled
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                focusedMatch == entry.matchId ? AppTheme.accent
                                    : (hoveredMatch == entry.matchId ? AppTheme.hairlineStrong : Color.clear),
                                lineWidth: focusedMatch == entry.matchId ? 2 : 1
                            )
                    )
                    .onHover { hovering in hoveredMatch = hovering ? entry.matchId : nil }
                }
            }
            Spacer()
        }
    }

    private func chipColor(_ outcome: String) -> Color {
        switch outcome {
        case "W": return AppTheme.predictionHome
        case "L": return AppTheme.warning
        default: return AppTheme.predictionDraw
        }
    }
}

/// Korábbi egymás elleni meccsek tömör listája.
struct HeadToHeadList: View {
    let entries: [HeadToHeadEntry]
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void

    @FocusState private var focusedMatch: UUID?
    @State private var hoveredMatch: UUID?

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "yyyy. MM. dd."
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("EGYMÁS ELLEN")
                .font(.appLabel(9))
                .tracking(1.4)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("\(accessibilityPrefix).h2h")
            ForEach(entries) { entry in
                Button {
                    onSelectMatch(entry.matchId)
                } label: {
                    HStack(spacing: AppTheme.Spacing.m) {
                        Text(Self.dayFormatter.string(from: entry.kickoffAt))
                            .font(.appText(11))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .frame(width: 96, alignment: .leading)
                        Text("\(entry.homeName) – \(entry.awayName)")
                            .font(.appText(12))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)
                        Spacer()
                        Text(scoreText(entry))
                            .font(.scoreboard(13, weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                        Text(entry.competitionName)
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.tertiaryText)
                            .lineLimit(1)
                            .frame(width: 150, alignment: .trailing)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(AppTheme.tertiaryText)
                    }
                    .padding(.horizontal, AppTheme.Spacing.m)
                    .padding(.vertical, 8)
                    .frame(minHeight: 36)
                    .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
                            .strokeBorder(
                                focusedMatch == entry.matchId ? AppTheme.accent
                                    : (hoveredMatch == entry.matchId ? AppTheme.hairlineStrong : Color.clear),
                                lineWidth: focusedMatch == entry.matchId ? 2 : 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .contentShape(Rectangle())
                .accessibilityLabel(AccessibilityLabels.headToHeadMatchLabel(entry))
                .accessibilityIdentifier(AccessibilityLabels.headToHeadMatchIdentifier(
                    for: entry.matchId,
                    detailPrefix: accessibilityPrefix
                ))
                .focusAccessibility(focusedMatch == entry.matchId)
                .focusable()
                .focused($focusedMatch, equals: entry.matchId)
                .onKeyPress(.return) {
                    onSelectMatch(entry.matchId)
                    return .handled
                }
                .onHover { hovering in hoveredMatch = hovering ? entry.matchId : nil }
            }
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }

    private func scoreText(_ entry: HeadToHeadEntry) -> String {
        guard let home = entry.homeGoals, let away = entry.awayGoals else { return "–" }
        return "\(home)–\(away)"
    }
}


/// A két csapat következő meccsei: ki ellen, hol és mikor.
struct NextMatchesStrip: View {
    let homeName: String
    let awayName: String
    let homeNext: [NextMatchEntry]
    let awayNext: [NextMatchEntry]
    let accessibilityPrefix: String
    let onSelectMatch: (UUID) -> Void

    @FocusState private var focusedMatch: UUID?
    @State private var hoveredMatch: UUID?

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateFormat = "MM. dd. HH:mm"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.s) {
            Text("KÖVETKEZŐ MECCS")
                .font(.appLabel(9))
                .tracking(1.4)
                .foregroundStyle(AppTheme.secondaryText)
                .accessibilityIdentifier("\(accessibilityPrefix).next")
            row(name: homeName, entries: homeNext)
            row(name: awayName, entries: awayNext)
        }
        .padding(AppTheme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: AppTheme.Radius.panel, style: .continuous))
    }

    private func row(name: String, entries: [NextMatchEntry]) -> some View {
        HStack(spacing: AppTheme.Spacing.s) {
            Text(name)
                .font(.appText(12, weight: .semibold))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)
                .frame(width: 190, alignment: .leading)
            if entries.isEmpty {
                Text("nincs betárazott következő meccs")
                    .font(.appText(11))
                    .foregroundStyle(AppTheme.tertiaryText)
            } else {
                ForEach(entries) { entry in
                    Button {
                        onSelectMatch(entry.matchId)
                    } label: {
                        HStack(spacing: 5) {
                            Text(Self.formatter.string(from: entry.kickoffAt))
                                .font(.appText(10))
                                .foregroundStyle(AppTheme.tertiaryText)
                            Text(entry.opponentName)
                                .font(.appText(11, weight: .medium))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                            Text(entry.isHome ? "H" : "V")
                                .font(.appLabel(8))
                                .foregroundStyle(AppTheme.secondaryText)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(AppTheme.tertiaryText)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .frame(minHeight: 32)
                        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: AppTheme.Radius.chip, style: .continuous)
                                .strokeBorder(
                                    focusedMatch == entry.matchId ? AppTheme.accent
                                        : (hoveredMatch == entry.matchId ? AppTheme.hairlineStrong : Color.clear),
                                    lineWidth: focusedMatch == entry.matchId ? 2 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .help(entry.competitionName)
                    .accessibilityLabel(AccessibilityLabels.nextMatchLabel(teamName: name, entry))
                    .accessibilityIdentifier(AccessibilityLabels.nextMatchIdentifier(
                        for: entry.matchId,
                        detailPrefix: accessibilityPrefix
                    ))
                    .focusAccessibility(focusedMatch == entry.matchId)
                    .focusable()
                    .focused($focusedMatch, equals: entry.matchId)
                    .onKeyPress(.return) {
                        onSelectMatch(entry.matchId)
                        return .handled
                    }
                    .onHover { hovering in hoveredMatch = hovering ? entry.matchId : nil }
                }
            }
            Spacer()
        }
    }
}
