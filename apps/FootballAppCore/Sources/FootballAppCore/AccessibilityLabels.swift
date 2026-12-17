import Foundation

/// VoiceOver-címkék és stabil accessibility-identifiers.
///
/// A címkék itt, a `FootballAppCore`-ban élnek, hogy a megjelenített szöveg és az
/// akadálymentes szöveg ugyanabból a forrásból jöjjön, és unit-tesztelhető legyen.
public enum AccessibilityLabels {
    private static let statusLabels: [String: String] = [
        "scheduled": "Ütemezett",
        "confirmed": "Megerősített",
        "live": "Élő",
        "halftime": "Félidő",
        "finished": "Lezárt",
        "postponed": "Elhalasztott",
        "canceled": "Törölt",
        "abandoned": "Félbeszakadt",
        "awarded": "Megítélt",
        "result_pending": "Eredmény várható",
    ]

    private static let kickoffFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    private static let relatedMatchFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "hu_HU")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    /// Ismeretlen státusz esetén a nyers érték marad (nem találunk ki magyarázatot).
    public static func statusLabel(for status: String) -> String {
        statusLabels[status] ?? status
    }

    /// A publikációs állapot kimondása: a szín önmagában nem hordozza az információt.
    public static func publishLabel(_ state: PublishState) -> String {
        switch state {
        case .verifiedPublish: return "Ellenőrzött publikáció"
        case .provisionalPublish: return "Ideiglenes publikáció"
        case .withheld: return "Visszatartott publikáció"
        case .quarantined: return "Karanténban lévő publikáció"
        case .unknown: return "Ismeretlen publikáció"
        }
    }

    /// A részletező fül-sor alatti kompakt kontextus-sáv felolvasása.
    /// A forduló és az eredmény/idő csak akkor szerepel, ha a sávon is látszik.
    public static func matchDetailContextLabel(
        competition: String,
        country: String?,
        round: String?,
        value: String,
        status: String
    ) -> String {
        var parts: [String] = [competition]
        if let country, !country.isEmpty { parts.append(country) }
        if let round, !round.isEmpty { parts.append(round) }
        parts.append(value)
        parts.append(statusLabel(for: status))
        return parts.joined(separator: ", ")
    }

    /// Egy meccssor teljes, felolvasható tartalma. A hiányzó eredményt kimondja,
    /// soha nem olvasja fel 0–0-ként.
    public static func matchRowLabel(
        home: String,
        away: String,
        kickoffAt: Date,
        status: String,
        homeScore: Int?,
        awayScore: Int?,
        publishState: PublishState
    ) -> String {
        let score: String
        if let homeScore, let awayScore {
            score = "\(homeScore) – \(awayScore)"
        } else {
            score = "eredmény még nincs"
        }
        return "\(home) – \(away), kezdés \(kickoffFormatter.string(from: kickoffAt)), "
            + "\(statusLabel(for: status)), \(score), \(publishLabel(publishState))"
    }

    /// A napi lista kártyájának címkéje: a megjelenített dátumot és időt használja
    /// (nem a nyers UTC Date-t). Az odds csak akkor kerül a címkébe, ha a kártyán
    /// is látszik.
    public static func matchCardLabel(
        home: String,
        away: String,
        time: String,
        status: String,
        homeScore: Int?,
        awayScore: Int?,
        publishState: PublishState,
        dayLabel: String? = nil,
        kickoffNote: String? = nil,
        round: String? = nil,
        odds: String? = nil,
        clockText: String? = nil,
        clockIsEstimated: Bool = false
    ) -> String {
        let score: String
        if let homeScore, let awayScore {
            score = "\(homeScore) – \(awayScore)"
        } else {
            score = "eredmény még nincs"
        }
        let hasClock = clockText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        var kickoffParts = [dayLabel]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if hasClock, let clockText {
            let rawClock = clockText.trimmingCharacters(in: .whitespacesAndNewlines)
            let spokenClock: String
            if rawClock == "HT" {
                spokenClock = "félidő"
            } else if rawClock == "90+" {
                spokenClock = "90. perc vagy ráadás"
            } else if rawClock.hasSuffix("'"), let minute = Int(rawClock.dropLast()) {
                spokenClock = "\(minute). perc"
            } else {
                spokenClock = rawClock
            }
            kickoffParts.append(clockIsEstimated ? "becsült \(spokenClock)" : spokenClock)
        } else {
            let trimmed = (kickoffNote ?? time).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { kickoffParts.append(trimmed) }
        }
        let kickoff = kickoffParts.joined(separator: hasClock ? ", " : " ")
        var parts = [home + " – " + away]
        // A ranking-/TBD-helyettesítők nem valódi csapatok: a VoiceOver
        // címkében jelezzük, hogy a pár még eldőltlen.
        if let pairNote = PlaceholderTeamRule.note(home: home, away: away) {
            parts.append(pairNote)
        }
        parts.append(contentsOf: [kickoff, statusLabel(for: status), score,
                                  publishLabel(publishState)].filter { !$0.isEmpty })
        if let round, !round.isEmpty {
            parts.append(round)
        }
        if let odds, !odds.isEmpty {
            parts.append("odds \(odds)")
        }
        return parts.joined(separator: ", ")
    }

    /// Kattintás- és tesztstabil azonosító soronként.
    public static func matchIdentifier(for id: UUID) -> String {
        "match.row.\(id.uuidString)"
    }

    public static func formMatchLabel(teamName: String, _ entry: FormEntry) -> String {
        let venue = entry.isHome ? "hazai" : "vendég"
        let result = entry.outcome == "W" ? "győzelem"
            : (entry.outcome == "L" ? "vereség" : "döntetlen")
        return "Meccs megnyitása: \(teamName), \(venue) \(entry.opponentName) ellen, "
            + "\(result) \(entry.teamGoals)–\(entry.opponentGoals), \(entry.competitionName), "
            + relatedMatchFormatter.string(from: entry.kickoffAt)
    }

    public static func formMatchIdentifier(
        for id: UUID,
        detailPrefix: String = "match.detail"
    ) -> String {
        "\(detailPrefix).form.\(id.uuidString)"
    }

    public static func headToHeadMatchLabel(_ entry: HeadToHeadEntry) -> String {
        let score: String
        if let home = entry.homeGoals, let away = entry.awayGoals {
            score = "\(home)–\(away)"
        } else {
            score = "eredmény még nincs"
        }
        return "Meccs megnyitása: \(entry.homeName) – \(entry.awayName), \(score), "
            + "\(entry.competitionName), \(relatedMatchFormatter.string(from: entry.kickoffAt))"
    }

    public static func headToHeadMatchIdentifier(
        for id: UUID,
        detailPrefix: String = "match.detail"
    ) -> String {
        "\(detailPrefix).h2h.\(id.uuidString)"
    }

    public static func nextMatchLabel(teamName: String, _ entry: NextMatchEntry) -> String {
        let venue = entry.isHome ? "hazai" : "vendég"
        return "Meccs megnyitása: \(teamName), \(venue) \(entry.opponentName) ellen, "
            + "\(entry.competitionName), \(relatedMatchFormatter.string(from: entry.kickoffAt))"
    }

    public static func nextMatchIdentifier(
        for id: UUID,
        detailPrefix: String = "match.detail"
    ) -> String {
        "\(detailPrefix).next.\(id.uuidString)"
    }

    /// Az idővonal üres állapotának stabil accessibility-identifierje.
    public static let timelineEmptyIdentifier = "match.timeline.empty"

    /// Az idővonal üres állapotának megjelenített és felolvasott szövege
    /// ugyanabból a forrásból jön, hogy a kettő ne csússzon el egymástól.
    public static let timelineEmptyTitle = "Az események még nem érkeztek meg."
    public static let timelineEmptySubtitle = "A részletes adatok betöltése folyamatban lehet."

    /// Az üres idővonal felolvasható tartalma: a címet és az alcímet mondja ki.
    public static func timelineEmptyLabel() -> String {
        "\(timelineEmptyTitle) \(timelineEmptySubtitle)"
    }

    /// Az idővonal-esemény típusának magyar, felolvasható neve. Az ismeretlen
    /// forrás-stringet sem hallgatjuk el, hanem egyértelműen "egyéb"-ként mondjuk.
    public static func incidentTypeLabel(_ kind: MatchIncidentKind) -> String {
        switch kind {
        case .goal: return "Gól"
        case .card: return "Kártya"
        case .substitution: return "Csere"
        case .half: return "Félidő"
        case .addedTime: return "Ráadásidő"
        case .varReview: return "VAR-ellenőrzés"
        case .missedPenalty: return "Kihagyott büntető"
        case .penaltyShootout: return "Tizenegyespárbaj"
        case .other(let raw):
            return raw.isEmpty ? "Egyéb esemény" : "Egyéb esemény: \(raw)"
        }
    }

    /// Egy idővonal-sor teljes, felolvasható tartalma. A hiányzó percet
    /// kimondja, a hiányzó oldalt nem találja ki; a gól utáni állást csak
    /// akkor mondja, ha az esemény valóban gól és mindkét érték megvan.
    public static func matchIncidentLabel(
        minute: Int?,
        kind: MatchIncidentKind,
        side: String?,
        playerName: String?,
        relatedPlayerName: String?,
        detail: String?,
        scoreAfterHome: Int?,
        scoreAfterAway: Int?
    ) -> String {
        var parts: [String] = []
        if let minute {
            parts.append("\(minute). perc")
        } else {
            parts.append("perc nélkül")
        }
        switch side {
        case "home": parts.append("hazai")
        case "away": parts.append("vendég")
        default: break
        }
        parts.append(incidentTypeLabel(kind))
        if let playerName, !playerName.isEmpty {
            parts.append(playerName)
        }
        if let relatedPlayerName, !relatedPlayerName.isEmpty {
            parts.append("másik játékos: \(relatedPlayerName)")
        }
        if let detail, !detail.isEmpty {
            parts.append(DetailPresentation.incidentDetailText(detail) ?? detail)
        }
        if kind == .goal, let scoreAfterHome, let scoreAfterAway {
            parts.append("\(scoreAfterHome) – \(scoreAfterAway)")
        }
        return parts.joined(separator: ", ")
    }

    // MARK: - Üzemeltetés: hiányjelek és idővonal

    public static let issuesEmptyIdentifier = "ops.issues.empty"
    public static let issuesEmptyTitle = "Még nincs rögzített hiányjel."
    public static let issuesEmptySubtitle = "A napi ellenőrzés a jeleket ide rögzíti."
    public static func issuesEmptyLabel() -> String {
        "\(issuesEmptyTitle) \(issuesEmptySubtitle)"
    }

    public static let issuesFilterIdentifier = "ops.issues.filter"
    public static let issuesOpenOnlyIdentifier = "ops.issues.openOnly"
    public static let issuesSearchIdentifier = "ops.issues.search"
    public static let issuesSearchLabel = "Keresés csapat, verseny vagy kód szerint"
    public static let issuesSortIdentifier = "ops.issues.sort"
    public static let issuesSortLabel = "Rendezés"
    public static let issuesLoadMoreLabel = "Továbbiak betöltése"
    public static let issuesLoadMoreIdentifier = "ops.issues.loadMore"

    public static func issuesChipIdentifier(_ key: String) -> String {
        "ops.issues.chip.\(key)"
    }

    public static func issuesGroupHeaderIdentifier(_ code: String) -> String {
        "ops.issues.group.\(code)"
    }

    public static func sourceHealthIdentifier(_ sourceSlug: String) -> String {
        "ops.source.\(sourceSlug)"
    }

    public static let sourcesEmptyTitle = "Nincs beállított forrás."

    /// Egy forrás-egészség sor felolvasható magyar összefoglalója.
    public static func sourceHealthLabel(
        slug: String,
        mode: String,
        breaker: String,
        quota: String,
        lastSuccess: String,
        lastError: String,
        coverage: String,
        nextRun: String
    ) -> String {
        "\(slug), mód \(mode), breaker \(breaker), \(quota), utolsó siker: \(lastSuccess), "
            + "utolsó hiba: \(lastError), lefedettség: \(coverage), következő futás: \(nextRun)"
    }

    /// A jel teljes, felolvasható tartalma: mi a hiány, milyen súlyos,
    /// mióta látszik, mikor látták utoljára, és megoldva-e.
    public static func issueLabel(
        code: String,
        severity: String,
        subject: String,
        firstSeen: String,
        lastSeen: String,
        source: String,
        resolved: Bool
    ) -> String {
        let state = resolved ? "megoldva" : "megoldatlan"
        return "\(code), \(severity), \(subject), először \(firstSeen), utoljára \(lastSeen), "
            + "forrás \(source), \(state)"
    }

    public static func issueIdentifier(for id: UUID) -> String {
        "ops.issue.\(id.uuidString)"
    }

    /// Egy idővonal-bejegyzés: ki, mikor, mit írt/módosított, forrással.
    public static func historyEntryLabel(
        time: String,
        actor: String,
        action: String,
        field: String?,
        source: String?
    ) -> String {
        var parts = [time, actor, action]
        if let field, !field.isEmpty { parts.append("mező: \(field)") }
        if let source, !source.isEmpty { parts.append("forrás: \(source)") }
        return parts.joined(separator: ", ")
    }

    public static func historyEntryIdentifier(for index: Int) -> String {
        "ops.history.row.\(index)"
    }

    public static let historyEmptyIdentifier = "ops.history.empty"
    public static let historyEmptyTitle = "Nincs rögzített változás ehhez a jelhez."
    public static func historyEmptyLabel() -> String { historyEmptyTitle }

    public static func issueDetailTitle(_ code: String) -> String {
        "Változástörténet: \(code)"
    }

    // MARK: - Összefoglaló, globális audit és akciók

    public static let opsSummaryIdentifier = "ops.summary"
    public static let opsSummaryDateIdentifier = "ops.summary.date"
    public static let opsSummaryDateLabel = "Összefoglaló dátuma"
    public static let opsAuditIdentifier = "ops.audit"
    public static let auditEmptyIdentifier = "ops.audit.empty"
    public static let auditEmptyTitle = "Még nincs audit-esemény."
    public static let auditEmptyFilteredTitle = "Nincs a szűrőnek megfelelő audit-esemény."

    public static func auditEntryLabel(
        time: String,
        actor: String,
        action: String,
        subject: String,
        detail: String? = nil
    ) -> String {
        var parts = [time, actor, action, subject]
        if let detail, !detail.isEmpty { parts.append(detail) }
        return parts.joined(separator: ", ")
    }

    public static func auditEntryIdentifier(for id: UUID) -> String {
        "ops.audit.\(id.uuidString)"
    }

    public static func auditDetailIdentifier(for id: UUID) -> String {
        "ops.audit.detail.\(id.uuidString)"
    }

    public static let auditActorIdentifier = "ops.audit.actor"
    public static let auditActorLabel = "Actor szűrő"
    public static let auditActionIdentifier = "ops.audit.action"
    public static let auditActionLabel = "Action szűrő"
    public static let auditRangeIdentifier = "ops.audit.range"
    public static let auditRangeLabel = "Időszak"
    public static let auditResetIdentifier = "ops.audit.reset"
    public static let auditResetLabel = "Szűrők törlése"
    public static let auditLoadMoreIdentifier = "ops.audit.loadMore"
    public static let auditLoadMoreLabel = "További audit-események"

    public static let issueDetailIdentifier = "ops.issue.detail"
    public static let issueDetailSectionLabel = "Jel részletei"
    public static let issueOpenMatchIdentifier = "ops.issue.openMatch"
    public static let issueOpenMatchLabel = "Meccs megnyitása"

    public static let issueResolveLabel = "Jel megoldottnak jelölése"

    public static func issueResolveIdentifier(for id: UUID) -> String {
        "ops.issue.resolve.\(id.uuidString)"
    }

    public static let resolveSheetIdentifier = "ops.resolve.sheet"
    public static let resolveReasonIdentifier = "ops.resolve.reason"
    public static let resolveReasonLabel = "Megoldás indoklása"
    public static let resolveReasonHint = "Kötelező, rövid indoklás (pl. miért tekinthető megoldottnak)."
    public static let resolveConfirmIdentifier = "ops.resolve.confirm"
    public static let resolveConfirmLabel = "Megoldottnak jelölöm"
    public static let resolveCancelIdentifier = "ops.resolve.cancel"
    public static let resolveCancelLabel = "Mégse"
    public static let resolveBusyLabel = "Megoldás folyamatban…"
    public static let resolveErrorIdentifier = "ops.resolve.error"
    public static let resolveReasonRequiredMessage = "Az indoklás megadása kötelező."

    public static func resolveTitle(_ code: String) -> String {
        "Jel megoldottnak jelölése: \(code)"
    }

    public static func issueDetailLabel(
        code: String,
        severity: String,
        subject: String,
        source: String,
        firstSeen: String,
        lastSeen: String,
        resolved: Bool
    ) -> String {
        let state = resolved ? "megoldva" : "megoldatlan"
        return "\(code), \(severity), \(subject), forrás \(source), először \(firstSeen), "
            + "utoljára \(lastSeen), \(state)"
    }

    // MARK: - Rendszer-egészség és adatminőség (U4)

    public static let systemIdentifier = "ops.system"
    public static let systemDaemonIdentifier = "ops.system.daemon"
    public static let systemWorkerIdentifier = "ops.system.worker"
    public static let systemDatabaseIdentifier = "ops.system.database"
    public static let systemGatesIdentifier = "ops.system.gates"
    public static let systemNextRunsIdentifier = "ops.system.nextRuns"
    public static let systemWithheldTitleIdentifier = "ops.system.withheld.title"

    public static func systemNextRunIdentifier(_ index: Int) -> String {
        "ops.system.nextRun.\(index)"
    }

    public static func systemWithheldReasonIdentifier(_ ruleKey: String) -> String {
        "ops.system.withheld.\(ruleKey)"
    }

    public static let systemWithheldWithoutBlockerIdentifier = "ops.system.withheld.without-blocker"

    public static let qualityWithheldTitleIdentifier = "ops.quality.withheld.title"

    public static func qualityWithheldReasonIdentifier(_ ruleKey: String) -> String {
        "ops.quality.withheld.\(ruleKey)"
    }

    public static let qualityWithheldWithoutBlockerIdentifier = "ops.quality.withheld.without-blocker"

    public static func systemDaemonLabel(pid: Int, startedAt: String, uptime: String) -> String {
        "Daemon fut, PID \(pid), indult \(startedAt), uptime \(uptime)"
    }

    public static func systemWorkerLabel(
        lastTick: String,
        pending: String,
        leased: String,
        failed: String,
        nextRun: String
    ) -> String {
        "Worker: függő job \(pending), lefoglalt \(leased), hibás \(failed), "
            + "utolsó tick: \(lastTick), következő futás: \(nextRun)"
    }

    public static func systemDatabaseLabel(
        size: String,
        matches: String,
        teams: String,
        issues: String,
        auditEvents: String
    ) -> String {
        "Adatbázis \(size), meccs \(matches), csapat \(teams), hiányjel \(issues), "
            + "audit esemény \(auditEvents)"
    }

    public static func systemGatesLabel(
        verified: String,
        provisional: String,
        withheld: String,
        quarantined: String
    ) -> String {
        "Publikálási kapu: ellenőrzött \(verified), ideiglenes \(provisional), "
            + "visszatartva \(withheld), karanténban \(quarantined)"
    }

    public static func withheldReasonLabel(reason: String, count: String) -> String {
        "\(reason): \(count)"
    }
}
