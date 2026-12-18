//! Identitás review- és v1-crosswalk-seed CLI-parancsok, a main.rs-ből kiemelve.

use crate::*;

/// Identitás review-életciklus: lista, jóváhagyás, elutasítás, alias-lista.
/// A döntéseket a football-identity review modulja hajtja végre tranzakcióban,
/// auditálva; a CLI döntője "cli". A hibaüzenetek magyar nyelvűek.
pub(crate) async fn identity_command(pool: &sqlx::PgPool, action: IdentityAction) -> Result<()> {
    match action {
        IdentityAction::Review { status } => {
            if let Some(s) = &status
                && !matches!(s.as_str(), "pending" | "approved" | "rejected")
            {
                anyhow::bail!("Érvénytelen státusz: {s} (lehetséges: pending, approved, rejected)");
            }
            let rows = identity_repo::list_reviews(pool, status.as_deref()).await?;
            let sources = identity_repo::list_sources(pool).await?;
            let source_codes: HashMap<Uuid, String> = sources.into_iter().collect();
            println!("id | forrás | external ID | név | ok | jelöltek száma | létrehozva");
            if rows.is_empty() {
                println!("(nincs felülvizsgálati sor)");
            }
            for r in rows {
                let source = r
                    .source_id
                    .and_then(|id| source_codes.get(&id).cloned())
                    .unwrap_or_else(|| "-".into());
                let candidates = r.candidate_entity_ids.as_array().map_or(0, |a| a.len());
                println!(
                    "{} | {} | {} | {} | {} | {} | {}",
                    r.id,
                    source,
                    r.source_entity_id,
                    r.proposed_name,
                    r.reason,
                    candidates,
                    r.created_at.format("%Y-%m-%d %H:%M:%S UTC")
                );
            }
        }
        IdentityAction::Duplicates => {
            let groups = identity_merge::duplicate_team_groups(pool).await?;
            if groups.is_empty() {
                println!("(nincs duplikált csapat-entitás)");
            }
            for group in groups {
                println!(
                    "{} | ország: {} | nem: {} | korosztály: {} | ág: {}",
                    group.name,
                    group.country_code.as_deref().unwrap_or("-"),
                    group.gender.as_deref().unwrap_or("-"),
                    group.age_group.as_deref().unwrap_or("-"),
                    group.branch.as_deref().unwrap_or("-")
                );
                for team in &group.teams {
                    println!(
                        "  entitás: {} | team: {} | meccsek: {} | létre: {}",
                        team.entity_id,
                        team.team_id,
                        team.matches,
                        team.created_at.format("%Y-%m-%d %H:%M")
                    );
                }
            }
        }
        IdentityAction::MergeTeam {
            from,
            to,
            note,
            apply,
            via_alias,
        } => {
            let preview =
                identity_merge::merge_team_preview(pool, to, from, via_alias.is_none()).await?;
            println!(
                "merge: {} ← {} | meccsek: {} | lehetséges duplikált meccs: {} | alias: {} | ref: {} | tabella: {} | szezon-stat: {} | játékos-spell: {} | asset: {}",
                preview.survivor_name,
                preview.duplicate_name,
                preview.matches_moved,
                preview.potential_duplicate_matches,
                preview.aliases,
                preview.refs,
                preview.standings,
                preview.season_stats,
                preview.player_spells,
                preview.assets
            );
            if !apply {
                println!("dry-run: nincs írás (--apply a merge-hez)");
                return Ok(());
            }
            let report = match via_alias {
                Some(evidence) => {
                    identity_merge::merge_team_via_alias(pool, to, from, &evidence).await?
                }
                None => identity_merge::merge_team(pool, to, from, &note).await?,
            };
            println!(
                "merge kész: meccsek {} | alias {} (eldobva {}) | ref {} | tabella {} (eldobva {}) | szezon-stat {} (eldobva {}) | játékos-spell {} (eldobva {}) | asset {} (eldobva {}) | merge utáni duplikált meccsek: {}",
                report.matches_moved,
                report.aliases_moved,
                report.aliases_dropped,
                report.refs_moved,
                report.standings_moved,
                report.standings_dropped,
                report.season_stats_moved,
                report.season_stats_dropped,
                report.player_spells_moved,
                report.player_spells_dropped,
                report.assets_moved,
                report.assets_dropped,
                report.duplicate_matches
            );
        }
        IdentityAction::MergeReferee {
            from,
            to,
            note,
            apply,
            via_alias,
        } => {
            let preview =
                referee_merge::referee_merge_preview(pool, to, from, via_alias.as_deref()).await?;
            if preview.already_merged {
                println!(
                    "a beolvadó referee már a túlélőbe van merge-elve: {from} → {to} (nincs írás)"
                );
                return Ok(());
            }
            println!(
                "merge: {} ← {} | meccsek: {} | alias: {} (ütköző: {}) | ref: {} | új alias: {} | ország: {} ← {} | bizonyíték kell: {}",
                preview.survivor_name,
                preview.duplicate_name,
                preview.matches_moved,
                preview.aliases,
                preview.aliases_conflict,
                preview.refs,
                if preview.alias_to_create {
                    "igen"
                } else {
                    "nem"
                },
                preview.survivor_country_code.as_deref().unwrap_or("-"),
                preview.duplicate_country_code.as_deref().unwrap_or("-"),
                if preview.alias_evidence_required {
                    "igen"
                } else {
                    "nem"
                }
            );
            if !apply {
                println!("dry-run: nincs írás (--apply a merge-hez)");
                return Ok(());
            }
            match referee_merge::merge_referee(pool, to, from, &note, via_alias.as_deref()).await? {
                referee_merge::RefereeMergeOutcome::AlreadyMerged => {
                    println!("a beolvadó referee már a túlélőbe van merge-elve (nincs írás)");
                }
                referee_merge::RefereeMergeOutcome::Merged(report) => {
                    println!(
                        "referee merge kész: meccsek {} | alias {} (eldobva {}) | új alias: {} | ref {} | archívum: {}",
                        report.matches_moved,
                        report.aliases_moved,
                        report.aliases_dropped,
                        if report.alias_created { "igen" } else { "nem" },
                        report.refs_moved,
                        report.archive_id
                    );
                }
            }
        }
        IdentityAction::MergeCompetition {
            from,
            into,
            note,
            apply,
            force,
        } => {
            let preview =
                competition_merge::competition_merge_preview(pool, into, from, force).await?;
            if preview.already_merged {
                println!(
                    "a beolvadó verseny már a survivorba van merge-elve: {from} → {into} (nincs írás)"
                );
                return Ok(());
            }
            println!(
                "merge: {} ← {} | meccsek: {} (survivor: {}) | season: {} (+{} ütköző) | alias: {} | ref: {}",
                preview.survivor_name,
                preview.duplicate_name,
                preview.matches_to_move,
                preview.survivor_matches,
                preview.seasons_moved,
                preview.seasons_merged,
                preview.aliases,
                preview.refs
            );
            if !apply {
                println!("dry-run: nincs írás (--apply a merge-hez)");
                return Ok(());
            }
            match competition_merge::merge_competition(pool, into, from, &note, force).await? {
                competition_merge::CompetitionMergeOutcome::Merged(report) => {
                    println!(
                        "verseny-merge kész: meccsek {} | season {} (ütköző: {}) | standing {} (eldobva {}) | csapat-stat {} (eldobva {}) | játékos-stat {} (eldobva {}) | alias {} (eldobva {}) | ref {} | merge utáni duplikált meccscsoportok: {}",
                        report.matches_moved,
                        report.seasons_moved,
                        report.seasons_merged,
                        report.standings_moved,
                        report.standings_dropped,
                        report.season_team_stats_moved,
                        report.season_team_stats_dropped,
                        report.season_player_stats_moved,
                        report.season_player_stats_dropped,
                        report.aliases_moved,
                        report.aliases_dropped,
                        report.refs_moved,
                        report.duplicate_match_groups
                    );
                }
                competition_merge::CompetitionMergeOutcome::AlreadyMerged { .. } => {
                    println!("a beolvadó verseny már a survivorba van merge-elve (nincs írás)");
                }
            }
        }
        IdentityAction::RebuildRefs { source, apply } => {
            let report =
                football_identity::repair::rebuild_source_refs(pool, &source, !apply).await?;
            println!(
                "crosswalk-újraépítés [{}]{}: {} kód, {} változatlan, {} átkötés, {} új csapat, {} bizonytalan, {} obs nélkül",
                report.source,
                if apply { "" } else { " (dry-run)" },
                report.codes_seen,
                report.unchanged,
                report.relinked,
                report.teams_created,
                report.ambiguous,
                report.no_obs
            );
            for (code, old, new) in &report.changes {
                println!(
                    "  {}: {} → {}",
                    code,
                    old.as_deref().unwrap_or("(nincs)"),
                    new
                );
            }
            if !apply {
                println!("(nem történt írás; futtasd --apply kapcsolóval)");
            }
        }
        IdentityAction::RepairMatches {
            from,
            to,
            apply,
            withhold_unresolved,
        } => {
            let report = football_identity::repair::repair_soccerway_matches(
                pool,
                from,
                to,
                !apply,
                withhold_unresolved,
            )
            .await?;
            println!(
                "meccs-javítás [{}..{}){}: {} vizsgált, {} már helyes, {} átállítva, {} merge, {} visszatartva, {} feloldhatatlan, {} hiba",
                from,
                to,
                if apply { "" } else { " (dry-run)" },
                report.matches_scanned,
                report.already_correct,
                report.repaired,
                report.merged,
                report.withheld,
                report.unresolved,
                report.errors.len()
            );
            for (match_id, err) in &report.errors {
                println!("  hiba: {match_id} — {err}");
            }
            if !apply {
                println!("(nem történt írás; futtasd --apply kapcsolóval)");
            }
        }
        IdentityAction::CrosswalkCheck => {
            let conflicts = football_identity::crosswalk_conflicts(pool).await?;
            if conflicts.is_empty() {
                println!("crosswalk: nincs konfliktus");
            } else {
                println!("crosswalk konfliktusok:");
                for c in &conflicts {
                    println!(
                        "  {} | {} -> {}",
                        c.left_source,
                        c.left_external_id,
                        c.conflicting_right_external_ids.join(", ")
                    );
                }
                anyhow::bail!(
                    "{} ambiguous crosswalk-kötés (import előtt javítandó)",
                    conflicts.len()
                );
            }
        }
        IdentityAction::Approve { id, entity, note } => {
            football_identity::review::approve(pool, id, entity, "cli", note.as_deref()).await?;
            println!("jóváhagyva: {id} → {entity}");
        }
        IdentityAction::ApproveCreateAll {
            allow_unknown_country,
            reason,
            entity_kind,
            ids_file,
        } => {
            let ids: Option<Vec<Uuid>> = match ids_file {
                Some(path) => {
                    let raw = std::fs::read_to_string(&path)?;
                    let mut out = Vec::new();
                    for line in raw.lines() {
                        let line = line.trim();
                        if line.is_empty() {
                            continue;
                        }
                        out.push(Uuid::parse_str(line).map_err(|_| {
                            anyhow::anyhow!("érvénytelen review-queue UUID a fájlban: {line}")
                        })?);
                    }
                    Some(out)
                }
                None => None,
            };
            let (approved, failed) = football_identity::review::approve_create_pending_with(
                pool,
                "cli",
                allow_unknown_country,
                football_identity::review::ApproveCreateFilters {
                    reason: reason.as_deref(),
                    entity_kind: entity_kind.as_deref(),
                    ids: ids.as_deref(),
                },
            )
            .await?;
            println!(
                "batch approve-create: {} jóváhagyva, {} hiba",
                approved.len(),
                failed.len()
            );
            for (queue_id, err) in &failed {
                println!("  hiba: {queue_id} — {err}");
            }
            if !failed.is_empty() {
                anyhow::bail!("{} sor nem lett jóváhagyva", failed.len());
            }
        }
        IdentityAction::ApproveCreate { id, note } => {
            let entity =
                football_identity::review::approve_create(pool, id, "cli", note.as_deref()).await?;
            println!("létrehozva és jóváhagyva: {id} → {entity}");
        }
        IdentityAction::Reject { id, note } => {
            football_identity::review::reject(pool, id, "cli", &note).await?;
            println!("elutasítva: {id}");
        }
        IdentityAction::RejectAllPending { note } => {
            if note.trim().is_empty() {
                anyhow::bail!("a jegyzet nem lehet üres");
            }
            let rows = identity_repo::list_reviews(pool, Some("pending")).await?;
            let mut rejected = 0usize;
            let mut failed = 0usize;
            for row in rows {
                match football_identity::review::reject(pool, row.id, "cli", &note).await {
                    Ok(()) => rejected += 1,
                    Err(err) => {
                        failed += 1;
                        println!("  hiba: {} — {err}", row.id);
                    }
                }
            }
            println!("batch reject: {rejected} elutasítva, {failed} hiba");
            if failed > 0 {
                anyhow::bail!("{failed} sor nem lett elutasítva");
            }
        }
        IdentityAction::ReviewSummary => {
            let rows = identity_repo::review_summary(pool).await?;
            if rows.is_empty() {
                println!("(nincs függő review)");
            } else {
                println!("nem | ág | verseny | db | országok | minta");
                for row in &rows {
                    println!(
                        "{} | {} | {} | {} | {} | {}",
                        row.gender.as_deref().unwrap_or("-"),
                        row.branch.as_deref().unwrap_or("-"),
                        row.competition.as_deref().unwrap_or("-"),
                        row.count,
                        row.countries.as_deref().unwrap_or("-"),
                        row.sample_names.as_deref().unwrap_or("")
                    );
                }
            }
        }
        IdentityAction::SeedV1 {
            v1_db,
            apply,
            limit,
        } => {
            seed_v1(pool, &v1_db, apply, limit).await?;
        }
        IdentityAction::ListAliases { entity } => {
            let rows = identity_repo::list_aliases(pool, entity).await?;
            println!("entitás | alias | nyelv | ország | státusz");
            if rows.is_empty() {
                println!("(nincs alias)");
            }
            for a in rows {
                println!(
                    "{} | {} | {} | {} | {}",
                    a.entity_id,
                    a.alias,
                    a.lang,
                    a.country_code.as_deref().unwrap_or("-"),
                    a.status
                );
            }
        }
    }
    Ok(())
}

/// v1 crosswalk-seed: a v1 csapatnevek/aliasok → reviewed v2 aliasok.
/// A v1 adatbázis csak olvasott; ismeretlen/többértelmű csapatot nem seedel.
async fn seed_v1(pool: &sqlx::PgPool, v1_db: &str, apply: bool, limit: Option<i64>) -> Result<()> {
    let user = std::env::var("USER").unwrap_or_else(|_| "postgres".into());
    let v1_url = format!("postgres://{user}@127.0.0.1/{v1_db}");
    let v1 = PgPoolOptions::new()
        .max_connections(2)
        .connect(&v1_url)
        .await
        .with_context(|| format!("v1 adatbázis kapcsolat: {v1_db}"))?;

    let iso3_map: HashMap<String, String> = sqlx::query_as::<_, (String, String)>(
        "SELECT iso3, iso2 FROM countries WHERE iso3 IS NOT NULL AND iso2 IS NOT NULL",
    )
    .fetch_all(&v1)
    .await
    .context("v1 ország-iso3 térkép")?
    .into_iter()
    .collect();

    let team_rows: Vec<(i64, String, Option<String>, Option<String>)> = sqlx::query_as(
        "SELECT t.id, t.name, c.iso2, t.gender
         FROM teams t
         LEFT JOIN countries c ON c.id = t.country_id
         ORDER BY t.id
         LIMIT $1",
    )
    .bind(limit.unwrap_or(i64::MAX))
    .fetch_all(&v1)
    .await
    .context("v1 csapatok")?;

    let alias_rows: Vec<(i64, String, Option<String>)> =
        sqlx::query_as("SELECT team_id, alias, language FROM team_aliases ORDER BY id")
            .fetch_all(&v1)
            .await
            .context("v1 csapat-aliasok")?;

    let mut aliases_by_team: HashMap<i64, Vec<(String, String)>> = HashMap::new();
    for (team_id, alias, lang) in alias_rows {
        aliases_by_team
            .entry(team_id)
            .or_default()
            .push((alias, lang.unwrap_or_else(|| "en".into())));
    }

    let mut v1_teams = Vec::with_capacity(team_rows.len());
    for (id, name, iso2, gender) in team_rows {
        let mut names: Vec<(String, String)> = vec![(name, "en".into())];
        names.extend(aliases_by_team.remove(&id).unwrap_or_default());
        let mut seen = std::collections::HashSet::new();
        names.retain(|(n, _)| seen.insert(football_domain::identity::fold_name(n)));
        v1_teams.push(football_identity::v1_seed::V1Team {
            names,
            country_code: iso2,
            gender: gender.map(|g| match g.as_str() {
                "M" => "male".to_string(),
                "F" => "female".to_string(),
                other => other.to_lowercase(),
            }),
        });
    }

    // A v2 országkód néha ISO3 (HUN/GER); az egyezéshez ISO2-re vetítjük.
    let mut v2 = identity_repo::all_team_entities(pool).await?;
    for row in &mut v2 {
        if let Some(code) = &row.country_code
            && code.len() == 3
            && let Some(iso2) = iso3_map.get(code)
        {
            row.country_code = Some(iso2.clone());
        }
    }

    let (seeds, stats) = football_identity::v1_seed::plan_seeds(&v2, &v1_teams);
    println!(
        "v1 csapatok: {} | egyező: {} | többértelmű: {} | nincs találat: {} | alias-nevek: {}",
        stats.v1_teams, stats.matched, stats.ambiguous, stats.unmatched, stats.seeded_names
    );
    for seed in seeds.iter().take(8) {
        println!("  seed: {} → {}", seed.alias, seed.entity_id);
    }
    if !apply {
        println!("dry-run: nincs írás (--apply a beszúráshoz)");
        return Ok(());
    }
    let inserted = identity_repo::insert_alias_seeds(pool, &seeds).await?;
    println!("beszúrt reviewed alias: {inserted}");
    Ok(())
}
