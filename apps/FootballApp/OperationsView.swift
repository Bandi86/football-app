import SwiftUI
import FootballAppCore

/// Üzemeltetés: őszinte verdikt, kiemelt teendők, számlálók és részletes
/// fülek (Teendők, Források, Adatminőség, Rendszer, Audit).
struct OperationsView: View {
    /// Az érintett meccs megnyitása a fő navigációban (a HomeView routeStackjébe).
    var onOpenMatch: ((UUID) -> Void)? = nil

    @State private var model = OpsModel()
    @State private var selectedTab: OpsTab = .issues
    @State private var searchText = ""
    @State private var auditRange = "all"

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 900
            VStack(alignment: .leading, spacing: 0) {
                header(compact: compact)
                    .sheet(isPresented: resolveSheetPresented) { resolveSheet }
                Rectangle().fill(AppTheme.hairline).frame(height: 2)
                content(compact: compact)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(AppTheme.background)
        // Csak aktív, látható nézetben pollozunk; háttérben a kör leáll, és
        // aktiváláskor azonnal újra kérünk. Fülváltáskor a modell követi a fület.
        .task(id: scenePhase) {
            model.lifecyclePhase = lifecyclePhase
            guard scenePhase == .active else { return }
            await model.refreshLoop()
        }
        .onChange(of: scenePhase) { _, _ in
            model.lifecyclePhase = lifecyclePhase
        }
        .onChange(of: selectedTab) { oldTab, tab in
            model.activeTab = tab
            if oldTab != tab {
                Task { await model.refreshActiveTab() }
            }
        }
        .sheet(isPresented: Binding(
            get: { model.selectedIssue != nil },
            set: { if !$0 { model.closeIssue() } }
        )) {
            issueDetailSheet
        }
    }

    private var lifecyclePhase: AppLifecyclePhase {
        switch scenePhase {
        case .active: return .active
        case .inactive: return .inactive
        case .background: return .background
        @unknown default: return .inactive
        }
    }

    private var resolveSheetPresented: Binding<Bool> {
        Binding(
            get: { model.pendingResolveIssue != nil },
            set: { if !$0 { model.cancelResolve() } }
        )
    }

    private func header(compact: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 16) {
                headerTitle(compact: compact)
                Spacer(minLength: 8)
                headerControls
            }
            VStack(alignment: .leading, spacing: 10) {
                headerTitle(compact: compact)
                headerControls
            }
        }
        .padding(.horizontal, compact ? 20 : 48)
        .padding(.top, compact ? 16 : 24)
        .padding(.bottom, compact ? 12 : 16)
    }

    private func headerTitle(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Üzemeltetés")
                .font(.scoreboard(compact ? 32 : 40))
                .tracking(-1.2)
                .foregroundStyle(AppTheme.primaryText)
            Text("verdikt · teendők · források")
                .font(.appText(12.5))
                .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private var headerControls: some View {
        HStack(spacing: 10) {
            scopePicker
            refreshButton
        }
    }

    /// Kézi frissítés: azonnal indul, és amíg fut, a gomb letiltott és
    /// vizuálisan is jelzi (reduced motion esetén pörgő ikon nélkül).
    private var refreshButton: some View {
        Button {
            Task { await model.refreshAll() }
        } label: {
            ZStack {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .opacity(model.isRefreshing ? 0.35 : 1)
                if model.isRefreshing && !reduceMotion {
                    ProgressView().controlSize(.mini)
                }
            }
            .frame(width: 32, height: 32)
            .background(AppTheme.surface, in: Circle())
            .overlay(Circle().strokeBorder(AppTheme.hairline))
        }
        .buttonStyle(.plain)
        .focusable()
        .disabled(model.isRefreshing)
        .help(model.isRefreshing ? "Frissítés folyamatban" : "Frissítés")
        .accessibilityLabel(model.isRefreshing ? "Frissítés folyamatban" : "Frissítés")
        .accessibilityIdentifier("ops.refresh")
    }

    private var scopePicker: some View {
        Picker("Nézet hatóköre", selection: Binding(
            get: { model.scope },
            set: { model.setScope($0) }
        )) {
            ForEach(OpsScope.allCases, id: \.self) { scope in
                Text(scope.label).tag(scope)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .focusable()
        .frame(width: 190)
        .accessibilityLabel("Nézet hatóköre")
        .accessibilityIdentifier("ops.scope")
    }

    @ViewBuilder
    private func content(compact: Bool) -> some View {
        switch model.state {
        case .idle, .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: { Task { await model.load() } })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let status):
            // Egyetlen vertikális scroll: a verdict/todo/metrika/fül-sáv és a
            // fül tartalma együtt görög. Korábban a fix fejléc után a belső
            // ScrollView csak ~109 pt magas maradt 680 pt-os ablakban.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let refreshError = model.statusRefreshError {
                        staleStrip(
                            "Az állapot",
                            error: refreshError,
                            identifier: "ops.stale.status"
                        ) { Task { await model.load() } }
                    }
                    verdictHero(status)
                    todoCards(status)
                    metricStrip(status, compact: compact)
                    tabBar
                    VStack(alignment: .leading, spacing: 14) {
                        summaryBanner
                        tabContent(status)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 20)
                }
                .padding(.horizontal, compact ? 20 : 48)
                .padding(.top, compact ? 12 : 14)
            }
            .accessibilityIdentifier("ops.scroll")
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.isStatusStale)
        }
    }

    /// Diszkrét, semleges sáv a megőrzött utolsó jó adat fölött: nem tűnik el
    /// a hiba, de a képernyő nem ürül ki és nem képződik hamis nulla.
    private func staleStrip(
        _ what: String,
        error: APIError,
        identifier: String,
        retry: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.badge.exclamationmark.fill")
                .foregroundStyle(.orange)
            Text("\(what) frissítése nem sikerült: \(error.userMessage) Az utolsó ismert adat látható.")
                .font(.appLabel())
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Újrapróbálás", action: retry)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("\(identifier).retry")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Verdikt-hero

    private func verdictColor(_ verdict: OpsVerdict) -> Color {
        switch verdict {
        case .ok: return AppTheme.liveGreen
        case .fail: return .red
        case .degraded: return .orange
        case .stale: return AppTheme.accent
        }
    }

    private func verdictIcon(_ verdict: OpsVerdict) -> String {
        switch verdict {
        case .ok: return "checkmark.shield.fill"
        case .fail: return "exclamationmark.octagon.fill"
        case .degraded: return "exclamationmark.triangle.fill"
        case .stale: return "clock.badge.exclamationmark.fill"
        }
    }

    private func verdictHero(_ status: OpsStatus) -> some View {
        let verdict = status.verdict
        let color = verdictColor(verdict)
        let updated = OpsFormatting.timestamp(status.asOf ?? Date())
        let computed = status.integrity?.computedAt.map(OpsFormatting.timestamp) ?? "—"
        let staleNote = status.integrity?.isStale == true ? " (elavult cache)" : ""
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: verdictIcon(verdict))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verdict.title)
                        .font(.scoreboard(30))
                        .foregroundStyle(color)
                        .accessibilityIdentifier("ops.verdict")
                    Text("\(verdict.labelHu) · \(model.scope.label) hatókör")
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                }
                Spacer()
            }
            Text(status.verdictExplanationHu)
                .font(.appText(14, weight: .medium))
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("ops.verdict.explanation")
            HStack(spacing: 14) {
                Text("Frissítve: \(updated)")
                    .accessibilityIdentifier("ops.verdict.updated")
                Text("·")
                Text("Integritás számolva: \(computed)\(staleNote)")
                    .accessibilityIdentifier("ops.verdict.computed")
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(color.opacity(0.45))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(verdict.title): \(status.verdictExplanationHu). Frissítve: \(updated). Integritás számolva: \(computed).")
    }

    // MARK: - Kiemelt teendők

    private struct OpsTodo: Identifiable {
        let id: String
        let title: String
        let detail: String
        let icon: String
        let color: Color
        let action: () -> Void
    }

    private func todos(_ status: OpsStatus) -> [OpsTodo] {
        var items: [OpsTodo] = []
        if let integrity = status.integrity, integrity.effectiveVerdict == .fail {
            let checks = integrity.failedCheckDetails
                .map { "\(OpsIntegrity.checkLabel($0.key)): \($0.count)" }
                .joined(separator: ", ")
            items.append(OpsTodo(
                id: "integrity",
                title: "Integritáshiba javítása",
                detail: checks.isEmpty ? integrity.explanationHu : checks,
                icon: "exclamationmark.octagon.fill",
                color: .red,
                action: { selectedTab = .quality }
            ))
        }
        if let integrity = status.integrity, integrity.openBreakers > 0 {
            items.append(OpsTodo(
                id: "breakers",
                title: "\(integrity.openBreakers) nyitott breaker",
                detail: "A forrás kérései átmenetileg blokkolva; nézd meg a forrás-egészséget.",
                icon: "bolt.slash.fill",
                color: .red,
                action: { selectedTab = .sources }
            ))
        }
        if status.pendingReviews > 0 {
            items.append(OpsTodo(
                id: "reviews",
                title: "\(status.pendingReviews) függő identity review",
                detail: "Új megfigyelések várnak név-egyeztetésre.",
                icon: "person.crop.circle.badge.questionmark",
                color: .orange,
                action: {
                    applyFilter(code: "identity_review")
                    selectedTab = .issues
                }
            ))
        }
        if status.quarantined > 0 {
            items.append(OpsTodo(
                id: "quarantine",
                title: "\(status.quarantined) karanténban lévő coverage slot",
                detail: "Ellenőrizd a forrás lefedettségét és az utolsó sikeres futást.",
                icon: "archivebox.fill",
                color: .orange,
                action: { selectedTab = .sources }
            ))
        }
        return Array(items.prefix(3))
    }

    @ViewBuilder
    private func todoCards(_ status: OpsStatus) -> some View {
        let items = todos(status)
        if items.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle").foregroundStyle(AppTheme.liveGreen)
                Text("Nincs kiemelt teendő.")
                    .font(.appText(13, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityIdentifier("ops.todo.none")
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 230), spacing: 12)],
                alignment: .leading,
                spacing: 12
            ) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    Button(action: item.action) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon).foregroundStyle(item.color)
                                Text(item.title)
                                    .font(.appText(13, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(1)
                            }
                            Text(item.detail)
                                .font(.appLabel())
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(item.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(item.color.opacity(0.35))
                        )
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .accessibilityLabel("\(item.title). \(item.detail)")
                    .accessibilityIdentifier("ops.todo.\(index)")
                }
            }
        }
    }

    // MARK: - Számláló sáv

    private var issuesCount: Int {
        if case .loaded(let response) = model.issuesState { return response.total ?? response.count }
        return 0
    }

    private func metricStrip(_ status: OpsStatus, compact: Bool) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: compact ? 110 : 140), spacing: 12)],
            alignment: .leading,
            spacing: 12
        ) {
            metricCard(
                "Függő jobok",
                value: status.pendingJobs,
                subtitle: status.leasedJobs > 0 ? "\(status.leasedJobs) futó lease" : "ütemezett feladat",
                accent: nil,
                identifier: "ops.metric.jobs"
            ) { selectedTab = .system }
            metricCard(
                "Review",
                value: status.pendingReviews,
                subtitle: "függő identity review",
                accent: status.pendingReviews > 0 ? .orange : nil,
                identifier: "ops.metric.review"
            ) {
                applyFilter(code: "identity_review")
                selectedTab = .issues
            }
            metricCard(
                "Karantén",
                value: status.quarantined,
                subtitle: "coverage slot",
                accent: status.quarantined > 0 ? .orange : nil,
                identifier: "ops.metric.quarantine"
            ) { selectedTab = .sources }
            metricCard(
                "Breaker",
                value: status.integrity?.openBreakers ?? 0,
                subtitle: "nyitott forrás-breaker",
                accent: (status.integrity?.openBreakers ?? 0) > 0 ? .red : nil,
                identifier: "ops.metric.breakers"
            ) { selectedTab = .sources }
            metricCard(
                "Withheld",
                value: status.integrity?.withheldGates ?? 0,
                subtitle: "visszatartott publikáció",
                accent: nil,
                identifier: "ops.metric.withheld"
            ) { selectedTab = .quality }
            metricCard(
                "Nyitott jel",
                value: issuesCount,
                subtitle: "megoldatlan hiányjel",
                accent: issuesCount > 0 ? AppTheme.accent : nil,
                identifier: "ops.metric.issues"
            ) {
                applyFilter(code: nil)
                selectedTab = .issues
            }
        }
    }

    private func metricCard(
        _ title: String,
        value: Int,
        subtitle: String,
        accent: Color?,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(value)")
                    .font(.scoreboard(26))
                    .foregroundStyle(accent ?? AppTheme.primaryText)
                Text(title.uppercased())
                    .font(.appLabel(9))
                    .tracking(1.0)
                    .foregroundStyle(AppTheme.secondaryText)
                Text(subtitle)
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.tertiaryText)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .focusable()
        .accessibilityLabel("\(title): \(value). \(subtitle).")
        .accessibilityIdentifier(identifier)
        .padding(14)
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(accent?.opacity(0.4) ?? AppTheme.hairline)
        )
    }

    private func applyFilter(code: String?) {
        var next = IssuesQueryDTO(
            scope: model.scope == .day ? "day" : "all",
            date: model.scope == .day ? OpsFormatting.dateKey(Date()) : nil,
            code: code,
            severity: nil,
            openOnly: true,
            limit: 50,
            offset: nil
        )
        next.severity = nil
        model.query = next
    }

    // MARK: - Fül választó

    private var tabBar: some View {
        ViewThatFits(in: .horizontal) {
            tabBarRow
            ScrollView(.horizontal, showsIndicators: false) {
                tabBarRow.fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var tabBarRow: some View {
        HStack(spacing: 8) {
            ForEach(OpsTab.allCases, id: \.self) { tab in
                Button {
                    selectedTab = tab
                } label: {
                    Text(tab.label)
                        .font(.appLabel(10))
                        .tracking(0.6)
                        .foregroundStyle(selectedTab == tab ? AppTheme.background : AppTheme.secondaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            selectedTab == tab ? AppTheme.accent : AppTheme.surface,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .focusable()
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(selectedTab == tab ? .isSelected : [])
                .accessibilityIdentifier(tab.identifier)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func tabContent(_ status: OpsStatus) -> some View {
        switch selectedTab {
        case .issues: issuesPanel
        case .sources: sourcesPanel
        case .quality: qualityPanel(status)
        case .system: systemPanel(status)
        case .audit: auditSection
        }
    }

    private func systemPanel(_ status: OpsStatus) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("RENDSZER-EGÉSZSÉG")
                    .font(.appLabel())
                    .tracking(1.4)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("ops.system")
                Spacer()
                if case .loaded(let system) = model.systemState {
                    Text("pillanatkép: \(OpsFormatting.timestamp(system.asOf))")
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            switch model.systemState {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("A rendszer-egészség betöltése…")
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                }
                systemStatusFallback(status)
            case .error(let error):
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("A rendszer-egészség részletei nem tölthetők be: \(error.userMessage)")
                        .font(.appText(13))
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    Button("Újrapróbálás") { Task { await model.loadSystem() } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("ops.system.retry")
                }
                systemStatusFallback(status)
            case .loaded(let system):
                if let error = model.systemRefreshError {
                    staleStrip("A rendszer-egészség", error: error, identifier: "ops.stale.system") {
                        Task { await model.loadSystem() }
                    }
                }
                systemDaemonSection(system.daemon)
                systemWorkerSection(system.worker)
                systemDatabaseSection(system.database)
                systemGatesSection(system)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
    }

    private func systemStatusFallback(_ status: OpsStatus) -> some View {
        Text("Függő jobok: \(OpsFormatting.count(status.pendingJobs)) · lefoglalt: \(OpsFormatting.count(status.leasedJobs))")
            .font(.appLabel())
            .foregroundStyle(AppTheme.secondaryText)
    }

    private func systemDaemonSection(_ daemon: OpsDaemonInfoDTO) -> some View {
        let started = OpsFormatting.timestamp(daemon.startedAt)
        let uptime = OpsFormatting.uptime(daemon.uptimeSeconds)
        let label = AccessibilityLabels.systemDaemonLabel(
            pid: daemon.pid, startedAt: started, uptime: uptime
        )
        return VStack(alignment: .leading, spacing: 6) {
            Text("DAEMON")
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.secondaryText)
            HStack(spacing: 8) {
                Circle().fill(AppTheme.liveGreen).frame(width: 7, height: 7)
                Text(verbatim: "Fut · PID \(daemon.pid)")
                    .font(.appText(13, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
            }
            Text("Indult: \(started) · uptime \(uptime)")
                .font(.appLabel())
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityIdentifier(AccessibilityLabels.systemDaemonIdentifier)
    }

    private func systemWorkerSection(_ worker: OpsWorkerInfoDTO) -> some View {
        let lastTick: String = {
            guard let tick = worker.lastTickAt else { return "még nem volt worker-tick" }
            return "\(OpsFormatting.timestamp(tick)) (\(OpsFormatting.relativeAge(tick)))"
        }()
        let nextRun: String = {
            guard let next = worker.nextRunAt else { return "nincs ütemezett futás" }
            return OpsFormatting.timestamp(next)
        }()
        let label = AccessibilityLabels.systemWorkerLabel(
            lastTick: lastTick,
            pending: OpsFormatting.count(worker.pendingJobs),
            leased: OpsFormatting.count(worker.leasedJobs),
            failed: OpsFormatting.count(worker.failedJobs),
            nextRun: nextRun
        )
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("WORKER")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
                Text("Függő job: \(OpsFormatting.count(worker.pendingJobs)) · lefoglalt: \(OpsFormatting.count(worker.leasedJobs)) · hibás: \(OpsFormatting.count(worker.failedJobs))")
                Text("Utolsó worker-tick: \(lastTick)")
                Text("Következő futás: \(nextRun)")
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.primaryText)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityIdentifier(AccessibilityLabels.systemWorkerIdentifier)

            if !worker.nextRuns.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("KÖVETKEZŐ FUTÁSOK")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier(AccessibilityLabels.systemNextRunsIdentifier)
                    ForEach(Array(worker.nextRuns.enumerated()), id: \.element.id) { index, run in
                        HStack {
                            Text(run.sourceSlug)
                            Spacer()
                            Text(OpsFormatting.timestamp(run.dueAt)).font(.scoreboard(12))
                        }
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(run.sourceSlug): \(OpsFormatting.timestamp(run.dueAt))")
                        .accessibilityIdentifier(AccessibilityLabels.systemNextRunIdentifier(index))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func systemDatabaseSection(_ database: OpsDatabaseInfoDTO) -> some View {
        let size = OpsFormatting.bytes(database.sizeBytes)
        let label = AccessibilityLabels.systemDatabaseLabel(
            size: size,
            matches: OpsFormatting.count(database.matches),
            teams: OpsFormatting.count(database.teams),
            issues: OpsFormatting.count(database.issues),
            auditEvents: OpsFormatting.count(database.auditEvents)
        )
        return VStack(alignment: .leading, spacing: 6) {
            Text("ADATBÁZIS")
                .font(.appLabel(9))
                .foregroundStyle(AppTheme.secondaryText)
            Text("Méret: \(size)")
                .font(.appText(13, weight: .medium))
                .foregroundStyle(AppTheme.primaryText)
            Text("Meccs: \(OpsFormatting.count(database.matches)) · Csapat: \(OpsFormatting.count(database.teams)) · Hiányjel: \(OpsFormatting.count(database.issues)) · Audit: \(OpsFormatting.count(database.auditEvents))")
                .font(.appLabel())
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityIdentifier(AccessibilityLabels.systemDatabaseIdentifier)
    }

    private func systemGatesSection(_ system: OpsSystemDTO) -> some View {
        let gates = system.publishGates
        let summary = AccessibilityLabels.systemGatesLabel(
            verified: OpsFormatting.count(gates.verifiedPublish),
            provisional: OpsFormatting.count(gates.provisionalPublish),
            withheld: OpsFormatting.count(gates.withheld),
            quarantined: OpsFormatting.count(gates.quarantined)
        )
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PUBLIKÁLÁSI KAPU")
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.secondaryText)
                Text("Ellenőrzött: \(OpsFormatting.count(gates.verifiedPublish)) · Ideiglenes: \(OpsFormatting.count(gates.provisionalPublish))")
                Text("Visszatartva: \(OpsFormatting.count(gates.withheld)) · Karanténban: \(OpsFormatting.count(gates.quarantined))")
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.primaryText)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(summary)
            .accessibilityIdentifier(AccessibilityLabels.systemGatesIdentifier)

            if gates.withheld > 0 || !system.withheldReasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("WITHHELD OKOK SZERINT")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier(AccessibilityLabels.systemWithheldTitleIdentifier)
                    if system.withheldReasons.isEmpty {
                        Text("Nincs ismert ok a visszatartott kapukhoz.")
                            .font(.appText(13))
                            .foregroundStyle(AppTheme.secondaryText)
                    } else {
                        ForEach(system.withheldReasons) { reason in
                            withheldReasonRow(
                                reason,
                                identifier: AccessibilityLabels.systemWithheldReasonIdentifier(reason.ruleKey)
                            )
                        }
                    }
                    if system.withheldWithoutBlocker > 0 {
                        HStack {
                            Text("Blocker nélküli withheld")
                            Spacer()
                            Text(OpsFormatting.count(system.withheldWithoutBlocker)).font(.scoreboard(12))
                        }
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            AccessibilityLabels.withheldReasonLabel(
                                reason: "Blocker nélküli withheld",
                                count: OpsFormatting.count(system.withheldWithoutBlocker)
                            )
                        )
                        .accessibilityIdentifier(AccessibilityLabels.systemWithheldWithoutBlockerIdentifier)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    /// A withheld okok bontása az Adatminőség panelen (semleges szín: adathiány).
    @ViewBuilder
    private func withheldBreakdown(_ integrity: OpsIntegrity) -> some View {
        let total = integrity.withheldGates
        switch model.systemState {
        case .loaded(let system):
            if system.publishGates.withheld > 0 || !system.withheldReasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let error = model.systemRefreshError {
                        Text("A bontás frissítése nem sikerült: \(error.userMessage) Az utolsó ismert adat látható.")
                            .font(.appLabel())
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("ops.stale.quality")
                    }
                    Text("WITHHELD OKOK SZERINT")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier(AccessibilityLabels.qualityWithheldTitleIdentifier)
                    if system.withheldReasons.isEmpty {
                        Text("Nincs ismert ok a visszatartott kapukhoz.")
                            .font(.appText(13))
                            .foregroundStyle(AppTheme.secondaryText)
                    } else {
                        ForEach(system.withheldReasons) { reason in
                            withheldReasonRow(
                                reason,
                                identifier: AccessibilityLabels.qualityWithheldReasonIdentifier(reason.ruleKey)
                            )
                        }
                    }
                    if system.withheldWithoutBlocker > 0 {
                        HStack {
                            Text("Blocker nélküli withheld")
                            Spacer()
                            Text(OpsFormatting.count(system.withheldWithoutBlocker)).font(.scoreboard(12))
                        }
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(
                            AccessibilityLabels.withheldReasonLabel(
                                reason: "Blocker nélküli withheld",
                                count: OpsFormatting.count(system.withheldWithoutBlocker)
                            )
                        )
                        .accessibilityIdentifier(AccessibilityLabels.qualityWithheldWithoutBlockerIdentifier)
                    }
                }
                .padding(12)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))
            }
        case .idle, .loading:
            if total > 0 {
                Text("A visszatartott okok bontása betöltés alatt…")
                    .font(.appLabel())
                    .foregroundStyle(AppTheme.secondaryText)
            }
        case .error:
            if total > 0 {
                Text("A visszatartott okok bontása nem tölthető be.")
                    .font(.appLabel())
                    .foregroundStyle(.orange)
            }
        }
    }

    private func withheldReasonRow(_ reason: OpsWithheldReasonDTO, identifier: String) -> some View {
        let label = OpsFormatting.withheldReasonLabel(reason.ruleKey)
        let count = OpsFormatting.count(reason.count)
        return HStack {
            Text(label)
            Spacer()
            Text(count).font(.scoreboard(12))
        }
        .font(.appLabel())
        .foregroundStyle(AppTheme.primaryText)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(AccessibilityLabels.withheldReasonLabel(reason: label, count: count))
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Összefoglaló

    private var summaryBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    summaryTitle
                    summaryContent
                    Spacer(minLength: 8)
                    summaryDatePicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        summaryTitle
                        Spacer(minLength: 8)
                        summaryDatePicker
                    }
                    summaryContent
                }
            }
            if let error = model.summaryRefreshError, case .loaded = model.summaryState {
                staleStrip("Az összefoglaló", error: error, identifier: "ops.stale.summary") {
                    Task { await model.loadSummary() }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.hairlineStrong)
        )
    }

    private var summaryTitle: some View {
        Text("ÖSSZEFOGLALÓ")
            .font(.appLabel())
            .tracking(1.4)
            .foregroundStyle(AppTheme.secondaryText)
            .accessibilityIdentifier(AccessibilityLabels.opsSummaryIdentifier)
    }

    private var summaryDatePicker: some View {
        Picker(AccessibilityLabels.opsSummaryDateLabel, selection: Binding(
            get: { model.summaryDate },
            set: { model.summaryDate = $0 }
        )) {
            ForEach(OpsFormatting.summaryDateOptions(), id: \.key) { option in
                Text(option.label).tag(option.key)
            }
        }
        .pickerStyle(.menu)
        .focusable()
        .frame(width: 170)
        .accessibilityLabel(AccessibilityLabels.opsSummaryDateLabel)
        .accessibilityIdentifier(AccessibilityLabels.opsSummaryDateIdentifier)
    }

    @ViewBuilder
    private var summaryContent: some View {
        switch model.summaryState {
        case .idle, .loading:
            EmptyView()
        case .error:
            Text("Az összefoglaló nem tölthető be.")
                .font(.appLabel())
                .foregroundStyle(AppTheme.secondaryText)
        case .loaded(let summary):
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    summaryHeadline(summary)
                    summaryActions(summary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    summaryHeadline(summary)
                    summaryActions(summary)
                }
            }
        }
    }

    private func summaryHeadline(_ summary: OpsSummaryDTO) -> some View {
        HStack(spacing: 10) {
            Text(summary.headlineHu)
                .font(.appText(14, weight: .medium))
                .foregroundStyle(AppTheme.primaryText)
            Text("Előző nap: \(summary.previousDayTotal)")
                .font(.appLabel())
                .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private func summaryActions(_ summary: OpsSummaryDTO) -> some View {
        HStack(spacing: 8) {
            ForEach(summary.topActions.prefix(2)) { action in
                Button(action.labelHu) {
                    if let issue = model.issue(withID: action.issueId) {
                        model.selectIssue(issue)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ops.summary.action.\(action.issueId.uuidString)")
            }
        }
    }

    // MARK: - Teendők panel (hiányjelek)

    private var issuesPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text("TEENDŐK")
                    .font(.appLabel())
                    .tracking(1.4)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer()
                Text("\(issuesCount)")
                    .font(.scoreboard(11, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(AppTheme.surface)

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            filters
            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            issueList
        }
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(AppTheme.secondaryText)
                TextField(AccessibilityLabels.issuesSearchLabel, text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.appText(13))
                    .accessibilityLabel(AccessibilityLabels.issuesSearchLabel)
                    .accessibilityIdentifier(AccessibilityLabels.issuesSearchIdentifier)
                    .onSubmit { applySearch() }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        applySearch()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .help("Keresés törlése")
                    .accessibilityLabel("Keresés törlése")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 8))
            .task(id: searchText) {
                guard searchText != (model.query.q ?? "") else { return }
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                applySearch()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    codeChip(title: "Minden hiány", count: issueTotalForChips, code: nil)
                    ForEach(facetsByCode, id: \.key) { facet in
                        codeChip(
                            title: OpsFormatting.issueCodeLabel(issueCode(from: facet.key)),
                            count: facet.count,
                            code: facet.key
                        )
                    }
                }
            }
            .accessibilityIdentifier(AccessibilityLabels.issuesFilterIdentifier)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    issueSeverityPicker
                    issueSortPicker
                    issueOpenOnlyToggle
                    Spacer()
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        issueSeverityPicker
                        issueSortPicker
                    }
                    issueOpenOnlyToggle
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private var issueSeverityPicker: some View {
        Picker("Súlyosság", selection: Binding(
            get: { model.query.severity ?? "" },
            set: { model.query.severity = $0.isEmpty ? nil : $0 }
        )) {
            Text("Minden súlyosság").tag("")
            ForEach(["info", "warning", "hard"], id: \.self) { value in
                Text(severityText(value)).tag(value)
            }
        }
        .pickerStyle(.menu)
        .focusable()
        .frame(width: 180)
        .accessibilityLabel("Súlyosság")
        .accessibilityIdentifier("ops.issues.severity")
    }

    private var issueSortPicker: some View {
        Picker("Rendezés", selection: Binding(
            get: { model.query.sort ?? "" },
            set: { model.query.sort = $0.isEmpty ? nil : $0 }
        )) {
            Text("Legutóbbi elöl").tag("")
            Text("Legrégebbi elöl").tag("oldest")
            Text("Súlyosság szerint").tag("severity")
        }
        .pickerStyle(.menu)
        .focusable()
        .frame(width: 180)
        .accessibilityLabel(AccessibilityLabels.issuesSortLabel)
        .accessibilityIdentifier(AccessibilityLabels.issuesSortIdentifier)
    }

    private var issueOpenOnlyToggle: some View {
        Toggle("Csak megoldatlan", isOn: Binding(
            get: { model.query.openOnly },
            set: { model.query.openOnly = $0 }
        ))
        .toggleStyle(.switch)
        .focusable()
        .accessibilityIdentifier(AccessibilityLabels.issuesOpenOnlyIdentifier)
    }

    private func applySearch() {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let next: String? = trimmed.isEmpty ? nil : trimmed
        if next != model.query.q { model.query.q = next }
    }

    private var facetsByCode: [(key: String, count: Int)] {
        guard case .loaded(let response) = model.issuesState else { return [] }
        if let facets = response.facets, !facets.byCode.isEmpty {
            return facets.byCode.map { ($0.key, $0.count) }
        }
        var counts: [String: Int] = [:]
        var order: [String] = []
        for issue in response.issues {
            let key = issue.code.key
            if counts[key] == nil { order.append(key) }
            counts[key, default: 0] += 1
        }
        return order.map { ($0, counts[$0] ?? 0) }
    }

    private var issueTotalForChips: Int {
        if case .loaded(let response) = model.issuesState {
            return response.total ?? response.count
        }
        return 0
    }

    private func codeChip(title: String, count: Int, code: String?) -> some View {
        let selected = (model.query.code ?? "") == (code ?? "")
        return Button {
            model.query.code = code
        } label: {
            HStack(spacing: 5) {
                Text(title).font(.appLabel(10))
                Text("\(count)")
                    .font(.scoreboard(10, weight: .medium))
                    .opacity(0.8)
            }
            .foregroundStyle(selected ? AppTheme.background : AppTheme.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(selected ? AppTheme.accent : AppTheme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .focusable()
        .accessibilityLabel("\(title), \(count) jel")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(AccessibilityLabels.issuesChipIdentifier(code ?? "all"))
    }

    @ViewBuilder
    private var issueList: some View {
        switch model.issuesState {
        case .idle, .loading:
            ProgressView().padding(24)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: { Task { await model.loadIssues() } })
        case .loaded(let response):
            VStack(spacing: 0) {
                if let error = model.issuesRefreshError {
                    staleStrip("A hiánylista", error: error, identifier: "ops.stale.issues") {
                        Task { await model.loadIssues() }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            if response.issues.isEmpty {
                VStack(spacing: AppTheme.Spacing.s) {
                    Image(systemName: "checkmark.circle").foregroundStyle(AppTheme.tertiaryText)
                    Text(AccessibilityLabels.issuesEmptyTitle)
                        .font(.appText(13, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                    Text(AccessibilityLabels.issuesEmptySubtitle)
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.tertiaryText)
                }
                .padding(AppTheme.Spacing.xl)
                .accessibilityLabel(AccessibilityLabels.issuesEmptyLabel())
                .accessibilityIdentifier(AccessibilityLabels.issuesEmptyIdentifier)
            } else {
                ForEach(groupedIssues(response.issues)) { group in
                    HStack(spacing: 8) {
                        Text(OpsFormatting.issueCodeLabel(issueCode(from: group.code)))
                            .font(.appLabel(10))
                            .tracking(0.8)
                            .foregroundStyle(AppTheme.secondaryText)
                            .textCase(.uppercase)
                        Spacer()
                        Text("\(group.items.count)")
                            .font(.scoreboard(10, weight: .medium))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                    .background(AppTheme.surface)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(OpsFormatting.issueCodeLabel(issueCode(from: group.code))), \(group.items.count) jel")
                    .accessibilityIdentifier(AccessibilityLabels.issuesGroupHeaderIdentifier(group.code))
                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, issue in
                        issueRow(issue)
                        if index < group.items.count - 1 {
                            Rectangle().fill(AppTheme.hairline).frame(height: 1).padding(.leading, 18)
                        }
                    }
                }
                if response.hasMore ?? ((response.total ?? response.count) > response.issues.count) {
                    Button(AccessibilityLabels.issuesLoadMoreLabel) {
                        Task { await model.loadMoreIssues() }
                    }
                    .buttonStyle(.bordered)
                    .padding(14)
                    .accessibilityIdentifier(AccessibilityLabels.issuesLoadMoreIdentifier)
                }
            }
            }
        }
    }

    private struct IssueGroup: Identifiable {
        let code: String
        let items: [IssueRowDTO]
        var id: String { code }
    }

    /// A hiányok kódonkénti csoportja; a súlyosabb csoport elöl, azon belül kód szerint.
    private func groupedIssues(_ issues: [IssueRowDTO]) -> [IssueGroup] {
        var order: [String] = []
        var buckets: [String: [IssueRowDTO]] = [:]
        for issue in issues {
            let key = issue.code.key
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(issue)
        }
        func rank(_ code: String) -> Int {
            switch buckets[code]?.first?.severity {
            case .hard: return 0
            case .warning: return 1
            case .info: return 2
            default: return 3
            }
        }
        return order.sorted { lhs, rhs in
            let l = rank(lhs), r = rank(rhs)
            return l != r ? l < r : lhs < rhs
        }.map { IssueGroup(code: $0, items: buckets[$0] ?? []) }
    }

    private func issueRow(_ issue: IssueRowDTO) -> some View {
        let code = OpsFormatting.issueCodeLabel(issue.code)
        let severity = OpsFormatting.severityLabel(issue.severity)
        let subject = issue.subjectLabel?.isEmpty == false
            ? issue.subjectLabel!
            : "\(OpsFormatting.subjectLabel(issue.subjectKind)): \(issue.subjectId.uuidString.prefix(8))"
        let first = OpsFormatting.timestamp(issue.firstSeenAt)
        let last = OpsFormatting.timestamp(issue.lastSeenAt)
        let source = OpsFormatting.sourceLabel(issue.source)
        return HStack(spacing: 0) {
            Button { model.selectIssue(issue) } label: {
                HStack(spacing: 14) {
                    Image(systemName: issue.resolvedAt == nil ? "exclamationmark.triangle" : "checkmark.circle")
                        .foregroundStyle(issue.resolvedAt == nil ? AppTheme.accent : AppTheme.liveGreen)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(code).font(.appText(14)).foregroundStyle(AppTheme.primaryText)
                            severityPill(issue.severity, text: severity)
                        }
                        Text("\(subject) · első: \(first) · utolsó: \(last) · \(source)")
                            .font(.appLabel())
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer()
                    if issue.resolvedAt != nil {
                        Text("MEGOLDVA")
                            .font(.appLabel(9))
                            .foregroundStyle(AppTheme.liveGreen)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable()
            .accessibilityLabel(AccessibilityLabels.issueLabel(
                code: code, severity: severity, subject: subject,
                firstSeen: first, lastSeen: last, source: source,
                resolved: issue.resolvedAt != nil
            ))
            .accessibilityIdentifier(AccessibilityLabels.issueIdentifier(for: issue.id))

            if issue.resolvedAt == nil {
                Button {
                    model.beginResolve(issue)
                } label: {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(AppTheme.liveGreen)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .focusable()
                .help(AccessibilityLabels.issueResolveLabel)
                .accessibilityLabel(AccessibilityLabels.issueResolveLabel)
                .accessibilityIdentifier(AccessibilityLabels.issueResolveIdentifier(for: issue.id))
            }
        }
    }

    @ViewBuilder
    private func severityPill(_ severity: IssueSeverity, text: String) -> some View {
        let color: Color = switch severity {
        case .hard: AppTheme.warning
        case .warning: AppTheme.accent
        case .info: AppTheme.secondaryText
        case .unknown: AppTheme.secondaryText
        }
        Text(text.uppercased())
            .font(.appLabel(9))
            .tracking(0.6)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func severityText(_ raw: String) -> String {
        let severity: IssueSeverity = switch raw {
        case "info": .info
        case "warning": .warning
        case "hard": .hard
        default: .unknown
        }
        return OpsFormatting.severityLabel(severity)
    }

    private func issueCode(from raw: String) -> IssueCode {
        switch raw {
        case "missing_logo": return .missingLogo
        case "missing_odds": return .missingOdds
        case "open_past": return .openPast
        case "missing_result": return .missingResult
        case "duplicate_suspect": return .duplicateSuspect
        case "identity_review": return .identityReview
        case "stale_status": return .staleStatus
        case "source_conflict": return .sourceConflict
        case "result_status_conflict": return .resultStatusConflict
        default: return .other(raw)
        }
    }

    // MARK: - Inspector és idővonal

    @ViewBuilder
    private var issueDetailSheet: some View {
        if let issue = model.selectedIssue {
            let code = OpsFormatting.issueCodeLabel(issue.code)
            let severity = OpsFormatting.severityLabel(issue.severity)
            let source = OpsFormatting.sourceLabel(issue.source)
            let subject = issue.subjectLabel?.isEmpty == false
                ? issue.subjectLabel!
                : "\(OpsFormatting.subjectLabel(issue.subjectKind)): \(issue.subjectId.uuidString)"
            let first = OpsFormatting.timestamp(issue.firstSeenAt)
            let last = OpsFormatting.timestamp(issue.lastSeenAt)
            let resolved = issue.resolvedAt != nil
            let details = OpsFormatting.detailItems(issue.detail)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(AccessibilityLabels.issueDetailTitle(code))
                        .font(.appText(17, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)
                    Text(resolved ? "MEGOLDVA" : "NYITOTT")
                        .font(.appLabel(9))
                        .foregroundStyle(resolved ? AppTheme.liveGreen : AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 6) {
                    infoLine("Súlyosság", severity)
                    infoLine("Tárgy", subject)
                    infoLine("Forrás", source)
                    infoLine("Először látva", first)
                    infoLine("Utoljára látva", last)
                    if let resolvedAt = issue.resolvedAt {
                        infoLine("Megoldva", OpsFormatting.timestamp(resolvedAt))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(AccessibilityLabels.issueDetailLabel(
                    code: code, severity: severity, subject: subject, source: source,
                    firstSeen: first, lastSeen: last, resolved: resolved
                ))
                .accessibilityIdentifier(AccessibilityLabels.issueDetailIdentifier)

                if !details.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RÉSZLETEK")
                            .font(.appLabel(9))
                            .tracking(1.0)
                            .foregroundStyle(AppTheme.secondaryText)
                        ForEach(details) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(item.label):")
                                    .font(.appLabel())
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .frame(width: 130, alignment: .leading)
                                Text(item.value)
                                    .font(.appText(12))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineLimit(3)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("ops.issue.\(issue.id.uuidString).detail")
                }

                if issue.subjectKind == .match, let onOpenMatch {
                    Button {
                        model.closeIssue()
                        onOpenMatch(issue.subjectId)
                    } label: {
                        Label(AccessibilityLabels.issueOpenMatchLabel, systemImage: "arrow.up.right.square")
                    }
                    .accessibilityIdentifier(AccessibilityLabels.issueOpenMatchIdentifier)
                }

                Rectangle().fill(AppTheme.hairline).frame(height: 1)

                if issue.subjectKind != .match {
                    Text("A részletes idővonal meccsekhez érhető el.")
                        .foregroundStyle(AppTheme.secondaryText)
                        .accessibilityIdentifier(AccessibilityLabels.historyEmptyIdentifier)
                    Spacer()
                } else {
                    ScrollView { historyContent }
                        .frame(minHeight: 200)
                }

                HStack {
                    Spacer()
                    Button("Bezárás") { model.closeIssue() }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(24)
            .frame(minWidth: 420, minHeight: 320)
            .background(AppTheme.background)
        }
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.appLabel())
                .foregroundStyle(AppTheme.secondaryText)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.appText(13))
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Megerősítő lap a megoldáshoz: kötelező indoklás, busy állapot és
    /// hibaüzenet; a lista csak a szerver visszaigazolt válasza után frissül.
    @ViewBuilder
    private var resolveSheet: some View {
        if let issue = model.pendingResolveIssue {
            let code = OpsFormatting.issueCodeLabel(issue.code)
            let subject = issue.subjectLabel?.isEmpty == false
                ? issue.subjectLabel!
                : "\(OpsFormatting.subjectLabel(issue.subjectKind)): \(issue.subjectId.uuidString)"
            let submitting = model.resolveState == .submitting
            VStack(alignment: .leading, spacing: 14) {
                Text(AccessibilityLabels.resolveTitle(code))
                    .font(.appText(17, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(AccessibilityLabels.resolveSheetIdentifier)
                Text(subject)
                    .font(.appLabel())
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(2)
                Text(AccessibilityLabels.resolveReasonHint)
                    .font(.appLabel())
                    .foregroundStyle(AppTheme.secondaryText)
                TextField(
                    AccessibilityLabels.resolveReasonLabel,
                    text: Binding(
                        get: { model.resolveReason },
                        set: { model.resolveReason = $0 }
                    ),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...5)
                .accessibilityLabel(AccessibilityLabels.resolveReasonLabel)
                .accessibilityIdentifier(AccessibilityLabels.resolveReasonIdentifier)
                .disabled(submitting)

                switch model.resolveState {
                case .failed(let error):
                    Text(error.userMessage)
                        .font(.appText(12))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(AccessibilityLabels.resolveErrorIdentifier)
                case .validation(let message):
                    Text(message)
                        .font(.appText(12))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier(AccessibilityLabels.resolveErrorIdentifier)
                case .submitting:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(AccessibilityLabels.resolveBusyLabel)
                            .font(.appLabel())
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .accessibilityIdentifier("ops.resolve.busy")
                case .idle:
                    EmptyView()
                }

                HStack(spacing: 10) {
                    Spacer()
                    Button(AccessibilityLabels.resolveCancelLabel) { model.cancelResolve() }
                        .keyboardShortcut(.cancelAction)
                        .disabled(submitting)
                        .accessibilityIdentifier(AccessibilityLabels.resolveCancelIdentifier)
                    Button(AccessibilityLabels.resolveConfirmLabel) {
                        Task { await model.submitResolve() }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(submitting)
                    .accessibilityIdentifier(AccessibilityLabels.resolveConfirmIdentifier)
                }
            }
            .padding(24)
            .frame(minWidth: 380)
            .background(AppTheme.background)
        }
    }

    @ViewBuilder
    private var historyContent: some View {
        switch model.historyState {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: {
                if let issue = model.selectedIssue { Task { await model.loadHistory(for: issue) } }
            })
        case .loaded(let response):
            if response.entries.isEmpty {
                Text(AccessibilityLabels.historyEmptyTitle)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityLabel(AccessibilityLabels.historyEmptyLabel())
                    .accessibilityIdentifier(AccessibilityLabels.historyEmptyIdentifier)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(response.entries.enumerated()), id: \.offset) { index, entry in
                            historyRow(index: index, entry: entry)
                            if index < response.entries.count - 1 {
                                Rectangle().fill(AppTheme.hairline).frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func historyRow(index: Int, entry: HistoryEntryDTO) -> some View {
        let time = OpsFormatting.timestamp(entry.at)
        let source = entry.source ?? (entry.origin == .audit ? "kézi bejegyzés" : "forrás")
        return VStack(alignment: .leading, spacing: 4) {
            Text(entry.action).font(.appText(13)).foregroundStyle(AppTheme.primaryText)
            HStack(spacing: 8) {
                Text(time)
                Text("·")
                Text(entry.actor)
                Text("·")
                Text(source)
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.secondaryText)
            if let field = entry.fieldKey {
                Text("mező: \(field)").font(.appLabel()).foregroundStyle(AppTheme.tertiaryText)
            }
            if let before = entry.before, let after = entry.after {
                Text("\(before.displayText) → \(after.displayText)")
                    .font(.appLabel())
                    .foregroundStyle(AppTheme.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .accessibilityLabel(AccessibilityLabels.historyEntryLabel(
            time: time, actor: entry.actor, action: entry.action,
            field: entry.fieldKey, source: entry.source
        ))
        .accessibilityIdentifier(AccessibilityLabels.historyEntryIdentifier(for: index))
    }

    // MARK: - Adatminőség panel

    private func qualityPanel(_ status: OpsStatus) -> some View {
        let integrity = status.integrity
        let verdict = status.verdict
        let color = verdictColor(verdict)
        let computed = integrity?.computedAt.map(OpsFormatting.timestamp) ?? "—"
        let hardRows: [(key: String, count: Int)] = integrity?.failedCheckDetails ?? []
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("ADATMINŐSÉG")
                    .font(.appLabel())
                    .tracking(1.4)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("ops.quality")
                Spacer()
                Text("\(verdict.title) · számolva: \(computed)")
                    .font(.appLabel())
                    .foregroundStyle(color)
            }
            if let integrity {
                if hardRows.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield").foregroundStyle(AppTheme.liveGreen)
                        Text("Nincs kemény integritáshiba.")
                            .font(.appText(13))
                            .foregroundStyle(AppTheme.primaryText)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("KEMÉNY HIBÁK (BLOKKOLÓ)")
                            .font(.appLabel(9))
                            .foregroundStyle(.red)
                        ForEach(Array(hardRows.enumerated()), id: \.offset) { _, row in
                            HStack {
                                Text(OpsIntegrity.checkLabel(row.key))
                                Spacer()
                                Text("\(row.count)").font(.scoreboard(13))
                            }
                            .font(.appText(13))
                            .foregroundStyle(AppTheme.primaryText)
                        }
                    }
                    .padding(12)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("ADATHIÁNY (NEM HIBA)")
                        .font(.appLabel(9))
                        .foregroundStyle(AppTheme.secondaryText)
                    dataGapRow("Lejárt, eredmény nélküli meccs", integrity.staleScheduledWithoutResult)
                    dataGapRow("Lezárt, eredmény nélküli meccs", integrity.missingFinishedResult)
                    dataGapRow("Azonos csapatpár azonos pillanatban", integrity.samePairSameInstantGroups)
                    dataGapRow("Azonos csapatpár azonos napon", integrity.samePairSameDayGroups)
                    dataGapRow("Withheld publikációs kapu", integrity.withheldGates)
                }
                .padding(12)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 10))

                withheldBreakdown(integrity)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 110), spacing: 12)],
                    alignment: .leading,
                    spacing: 12
                ) {
                    qualityCounter("Duplikátum-csoport", (integrity.duplicateKickoffGroups + integrity.duplicateFixtureGroups + (integrity.unresolvedDuplicateFixtureGroups ?? 0)))
                    qualityCounter("Árva bizonyíték", integrity.orphanProvenance)
                    qualityCounter("Árva match-ref", integrity.activeMatchRefsWithoutMatch)
                    qualityCounter("Függő review", integrity.pendingReviews)
                    qualityCounter("Hibás job", integrity.failedJobs)
                }
            } else {
                Text("Az integritás-riport hiányzik; az adatminőség nem ellenőrizhető.")
                    .font(.appText(13))
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
    }

    private func dataGapRow(_ title: String, _ value: Int?) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value.map(String.init) ?? "—")
                .font(.scoreboard(12))
        }
        .font(.appLabel())
        .foregroundStyle(AppTheme.secondaryText)
    }

    private func qualityCounter(_ title: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value.map(String.init) ?? "—")
                .font(.scoreboard(18))
                .foregroundStyle((value ?? 0) > 0 ? .orange : AppTheme.primaryText)
            Text(title.uppercased())
                .font(.appLabel(8))
                .foregroundStyle(AppTheme.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Források panel

    private var sourcesPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Text("FORRÁSOK")
                    .font(.appLabel())
                    .tracking(1.4)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier("ops.sources")
                Spacer()
                Text("\(sourcesCount)")
                    .font(.scoreboard(11, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(AppTheme.surface)

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            sourcesContent
        }
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var sourcesCount: Int {
        if case .loaded(let response) = model.sourcesState { return response.sources.count }
        if case .loaded(let status) = model.state { return status.sources.count }
        return 0
    }

    @ViewBuilder
    private var sourcesContent: some View {
        switch model.sourcesState {
        case .idle, .loading:
            ProgressView().padding(24)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: { Task { await model.loadSources() } })
        case .loaded(let response):
            VStack(spacing: 0) {
                if let error = model.sourcesRefreshError {
                    staleStrip("A forrás-egészség", error: error, identifier: "ops.stale.sources") {
                        Task { await model.loadSources() }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                if response.sources.isEmpty {
                    Text(AccessibilityLabels.sourcesEmptyTitle)
                        .font(.appText(13))
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(20)
                } else {
                    ForEach(Array(response.sources.enumerated()), id: \.element.id) { index, source in
                        sourceHealthRow(source)
                        if index < response.sources.count - 1 {
                            Rectangle().fill(AppTheme.hairline).frame(height: 1).padding(.leading, 18)
                        }
                    }
                }
            }
        }
    }

    private func sourceHealthRow(_ source: OpsSourceHealthDTO) -> some View {
        let quotaText: String = {
            if let budget = source.dailyBudget, let remaining = source.remainingQuota {
                return "\(source.attemptsToday)/\(budget) ma · maradék \(remaining)"
            }
            return "\(source.attemptsToday) ma · nincs napi keret"
        }()
        let breakerText = OpsFormatting.breakerLabel(source.breaker.state)
        let breakerDetail: String? = {
            guard source.breaker.state != "closed" else { return nil }
            var parts = ["\(source.breaker.failureCount) hiba"]
            if let opened = source.breaker.openedAt {
                parts.append("nyitva: \(OpsFormatting.timestamp(opened))")
            }
            if let probe = source.breaker.nextProbeAt {
                parts.append("következő próba: \(OpsFormatting.timestamp(probe))")
            }
            return parts.joined(separator: " · ")
        }()
        let lastSuccessText: String = {
            guard let success = source.lastSuccess else { return "még nincs sikeres kérés" }
            return "\(OpsFormatting.timestamp(success.at)) · \(OpsFormatting.latency(success.latencyMs)) · \(OpsFormatting.bytes(success.byteSize))"
        }()
        let lastErrorText: String = {
            guard let error = source.lastError else { return "nincs hiba" }
            var parts = [OpsFormatting.timestamp(error.at), error.outcome]
            if let http = error.httpStatus { parts.append("HTTP \(http)") }
            return parts.joined(separator: " · ")
        }()
        let coverageText = OpsFormatting.coverageSummary(source.coverage)
        let nextRunText: String = {
            if let next = source.nextJobAt {
                return "\(OpsFormatting.timestamp(next)) (\(source.pendingJobs) függő job)"
            }
            return "nincs ütemezett futás"
        }()
        let quotaColor: Color = {
            if let budget = source.dailyBudget, budget > 0, source.attemptsToday >= budget {
                return .orange
            }
            return AppTheme.secondaryText
        }()
        let summaryLabel = AccessibilityLabels.sourceHealthLabel(
            slug: source.sourceSlug, mode: source.mode, breaker: breakerText,
            quota: quotaText, lastSuccess: lastSuccessText, lastError: lastErrorText,
            coverage: coverageText, nextRun: nextRunText
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(source.enabled ? AppTheme.liveGreen : AppTheme.secondaryText.opacity(0.4))
                    .frame(width: 7, height: 7)
                Text(source.sourceSlug)
                    .font(.appText(14))
                    .foregroundStyle(AppTheme.primaryText)
                modePill(source.mode)
                Text(source.transport)
                    .font(.appLabel(9))
                    .foregroundStyle(AppTheme.tertiaryText)
                Spacer()
                breakerChip(source.breaker.state)
            }
            HStack(spacing: 8) {
                Text("Kvóta: \(quotaText)")
                    .foregroundStyle(quotaColor)
                if source.quotaBlocked24h > 0 {
                    Text("· 24 órás kvóta-blokk: \(source.quotaBlocked24h)")
                }
                if source.breakerOpen24h > 0 {
                    Text("· breaker-nyitás 24 órán belül: \(source.breakerOpen24h)")
                }
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.secondaryText)
            if let breakerDetail {
                Text("Breaker: \(breakerText) · \(breakerDetail)")
                    .font(.appLabel())
                    .foregroundStyle(.red)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    Text("Utolsó siker: \(lastSuccessText)")
                    Text("· Utolsó hiba: \(lastErrorText)")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Utolsó siker: \(lastSuccessText)")
                    Text("Utolsó hiba: \(lastErrorText)")
                }
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.secondaryText)
            Text("Lefedettség: \(coverageText)")
                .font(.appLabel())
                .foregroundStyle(AppTheme.secondaryText)
            HStack(spacing: 14) {
                Text("Következő futás: \(nextRunText)")
                if let quarantined = source.latestQuarantinedAt {
                    Text("· legutóbbi karantén: \(OpsFormatting.timestamp(quarantined))")
                }
            }
            .font(.appLabel())
            .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(summaryLabel)
        .accessibilityIdentifier(AccessibilityLabels.sourceHealthIdentifier(source.sourceSlug))
    }

    private func modePill(_ mode: String) -> some View {
        Text(mode.uppercased())
            .font(.appLabel(9))
            .tracking(0.8)
            .foregroundStyle(modeColor(mode))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(modeColor(mode).opacity(0.14), in: Capsule())
    }

    private func modeColor(_ mode: String) -> Color {
        switch mode {
        case "live": return AppTheme.liveGreen
        case "canary": return AppTheme.accent
        case "shadow": return AppTheme.secondaryText
        default: return AppTheme.secondaryText
        }
    }

    @ViewBuilder
    private func breakerChip(_ state: String) -> some View {
        if state != "closed" {
            Text(state == "open" ? "BREAKER NYITOTT" : "FÉLIG NYITOTT")
                .font(.appLabel(9))
                .tracking(0.8)
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.red.opacity(0.14), in: Capsule())
        } else {
            Text("OK")
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(AppTheme.secondaryText.opacity(0.6))
        }
    }

    // MARK: - Audit panel

    private var auditSection: some View {
        VStack(spacing: 0) {
            HStack {
                Text("AUDIT")
                    .font(.appLabel())
                    .tracking(1.4)
                    .foregroundStyle(AppTheme.secondaryText)
                    .accessibilityIdentifier(AccessibilityLabels.opsAuditIdentifier)
                Spacer()
                Button(AccessibilityLabels.auditResetLabel) {
                    auditRange = "all"
                    model.updateAuditQuery { query in
                        query.actor = nil
                        query.action = nil
                        query.subjectKind = nil
                        query.from = nil
                        query.to = nil
                    }
                }
                .buttonStyle(.plain)
                .focusable()
                .font(.appLabel())
                .foregroundStyle(AppTheme.accent)
                .accessibilityIdentifier(AccessibilityLabels.auditResetIdentifier)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 8)

            auditFilters
                .padding(.horizontal, 18)
                .padding(.bottom, 10)

            Rectangle().fill(AppTheme.hairline).frame(height: 1)

            auditList
        }
        .background(AppTheme.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppTheme.hairline)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var auditFilters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                auditSubjectPicker
                auditActorPicker
                auditActionPicker
                auditRangePicker
                Spacer()
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    auditSubjectPicker
                    auditActorPicker
                }
                HStack(spacing: 10) {
                    auditActionPicker
                    auditRangePicker
                }
            }
        }
    }

    private var auditSubjectPicker: some View {
        Picker("Tárgy", selection: Binding(
            get: { model.auditQuery.subjectKind ?? "" },
            set: { value in
                model.updateAuditQuery { $0.subjectKind = value.isEmpty ? nil : value }
            }
        )) {
            Text("Minden tárgy").tag("")
            ForEach(["match", "team", "competition", "day"], id: \.self) { kind in
                Text(OpsFormatting.subjectKindLabel(kind)).tag(kind)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .focusable()
        .frame(width: 140)
        .accessibilityLabel("Tárgy szűrő")
        .accessibilityIdentifier("ops.audit.filter")
    }

    private var auditActorPicker: some View {
        Picker(AccessibilityLabels.auditActorLabel, selection: Binding(
            get: { model.auditQuery.actor ?? "" },
            set: { value in
                model.updateAuditQuery { $0.actor = value.isEmpty ? nil : value }
            }
        )) {
            Text("Minden actor").tag("")
            ForEach(["ops", "ui", "detect", "cli"], id: \.self) { actor in
                Text(actor).tag(actor)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .focusable()
        .frame(width: 130)
        .accessibilityLabel(AccessibilityLabels.auditActorLabel)
        .accessibilityIdentifier(AccessibilityLabels.auditActorIdentifier)
    }

    private var auditActionPicker: some View {
        Picker(AccessibilityLabels.auditActionLabel, selection: Binding(
            get: { model.auditQuery.action ?? "" },
            set: { value in
                model.updateAuditQuery { $0.action = value.isEmpty ? nil : value }
            }
        )) {
            Text("Minden művelet").tag("")
            ForEach(auditActionOptions, id: \.self) { action in
                Text(OpsFormatting.auditActionLabel(action)).tag(action)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .focusable()
        .frame(maxWidth: 190)
        .accessibilityLabel(AccessibilityLabels.auditActionLabel)
        .accessibilityIdentifier(AccessibilityLabels.auditActionIdentifier)
    }

    private var auditRangePicker: some View {
        Picker(AccessibilityLabels.auditRangeLabel, selection: $auditRange) {
            Text("Minden idő").tag("all")
            Text("24 óra").tag("24h")
            Text("7 nap").tag("7d")
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .focusable()
        .frame(width: 120)
        .onChange(of: auditRange) { _, value in
            model.updateAuditQuery { query in
                switch value {
                case "24h":
                    query.from = Date().addingTimeInterval(-86_400)
                    query.to = nil
                case "7d":
                    query.from = Date().addingTimeInterval(-7 * 86_400)
                    query.to = nil
                default:
                    query.from = nil
                    query.to = nil
                }
            }
        }
        .accessibilityLabel(AccessibilityLabels.auditRangeLabel)
        .accessibilityIdentifier(AccessibilityLabels.auditRangeIdentifier)
    }

    private let auditActionOptions = [
        "issue_resolved", "manual_match_edit", "issues_detected",
        "identity_approve_create", "match_dedupe_merge",
    ]

    @ViewBuilder
    private var auditList: some View {
        switch model.auditState {
        case .idle, .loading:
            ProgressView().padding(20)
        case .error(let error):
            ErrorStateView(message: error.userMessage, retry: { Task { await model.loadAudit() } })
        case .loaded(let response):
            VStack(spacing: 0) {
                if let error = model.auditRefreshError {
                    staleStrip("Az audit", error: error, identifier: "ops.stale.audit") {
                        Task { await model.loadAudit() }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
            if response.entries.isEmpty {
                let filtered = model.auditQuery.actor != nil || model.auditQuery.action != nil
                    || model.auditQuery.subjectKind != nil || model.auditQuery.from != nil
                Text(filtered ? AccessibilityLabels.auditEmptyFilteredTitle : AccessibilityLabels.auditEmptyTitle)
                    .foregroundStyle(AppTheme.secondaryText)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier(AccessibilityLabels.auditEmptyIdentifier)
            } else {
                ForEach(response.entries) { entry in
                    auditRow(entry)
                    Rectangle().fill(AppTheme.hairline).frame(height: 1).padding(.leading, 18)
                }
                let hasMore = response.hasMore ?? ((response.total ?? response.count) > response.entries.count)
                if hasMore, response.nextCursor != nil {
                    Button(AccessibilityLabels.auditLoadMoreLabel) {
                        Task { await model.loadMoreAudit() }
                    }
                    .buttonStyle(.plain)
                    .focusable()
                    .font(.appLabel(11))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .accessibilityIdentifier(AccessibilityLabels.auditLoadMoreIdentifier)
                }
                if let total = response.total {
                    Text("\(response.entries.count) / \(total) esemény")
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            }
        }
    }

    private func auditRow(_ entry: AuditEntryRowDTO) -> some View {
        let time = OpsFormatting.timestamp(entry.createdAt)
        let subjectKind = OpsFormatting.subjectKindLabel(entry.subjectKind)
        let subject = "\(subjectKind): \(entry.subjectId?.uuidString.prefix(8) ?? "—")"
        let action = OpsFormatting.auditActionLabel(entry.action)
        let details = OpsFormatting.detailItems(entry.detail)
        let detailText = details.map { "\($0.label): \($0.value)" }.joined(separator: " · ")
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "clock.arrow.circlepath").foregroundStyle(AppTheme.secondaryText)
            VStack(alignment: .leading, spacing: 3) {
                Text(action)
                    .font(.appText(13))
                    .foregroundStyle(AppTheme.primaryText)
                    .accessibilityIdentifier(AccessibilityLabels.auditEntryIdentifier(for: entry.id))
                Text("\(time) · \(entry.actor) · \(subject)")
                    .font(.appLabel())
                    .foregroundStyle(AppTheme.secondaryText)
                if !details.isEmpty {
                    Text(detailText)
                        .font(.appLabel())
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(3)
                        .accessibilityIdentifier(AccessibilityLabels.auditDetailIdentifier(for: entry.id))
                }
            }
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .accessibilityLabel(AccessibilityLabels.auditEntryLabel(
            time: time, actor: entry.actor, action: action, subject: subject,
            detail: detailText
        ))
    }
}

enum OpsTab: String, CaseIterable, Equatable {
    case issues
    case sources
    case quality
    case system
    case audit

    var label: String {
        switch self {
        case .issues: return "Teendők"
        case .sources: return "Források"
        case .quality: return "Adatminőség"
        case .system: return "Rendszer"
        case .audit: return "Audit"
        }
    }

    var identifier: String {
        "ops.tab.\(rawValue)"
    }
}
