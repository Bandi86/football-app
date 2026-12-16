//! Backfill / v1-import / v1-pilot / v1-inventory CLI-parancsok
//! (`footballctl backfill ...`), a main.rs match-ágából kiemelve.

use std::collections::HashMap;

use anyhow::{Context, Result};
use chrono::Utc;
use football_storage::object_store::ObjectStore;
use football_storage::repositories::identity as identity_repo;
use football_storage::repositories::worker as worker_repo;
use sqlx::PgPool;
use sqlx::postgres::PgPoolOptions;

use crate::BackfillAction;
use crate::v1_import_runner::run_v1_import;

pub async fn run(pool: &PgPool, store: &ObjectStore, action: BackfillAction) -> Result<()> {
    let pool = PgPool::clone(pool);
    match action {
        BackfillAction::V1Import {
            tournament,
            from_year,
            to_year,
            target_competition,
            apply,
        } => {
            run_v1_import(
                &pool,
                &store,
                tournament,
                from_year,
                to_year,
                target_competition,
                apply,
            )
            .await?;
        }
        BackfillAction::V1Pilot {
            tournament,
            from_year,
            to_year,
        } => {
            let user = std::env::var("USER").unwrap_or_else(|_| "postgres".into());
            let v1_url = format!("postgres://{user}@127.0.0.1/football_app");
            let v1 = PgPoolOptions::new()
                .max_connections(2)
                .connect(&v1_url)
                .await
                .context("v1 adatbázis kapcsolat (football_app)")?;
            let (name, matches, with_odds): (String, i64, i64) = sqlx::query_as(
                "SELECT t.name, count(*)::bigint,
                        count(*) FILTER (WHERE EXISTS (
                            SELECT 1 FROM match_odds o WHERE o.match_id=m.id))::bigint
                 FROM matches m
                 JOIN tournaments t ON t.id=m.tournament_id
                 JOIN seasons s ON s.id=m.season_id
                 WHERE t.id=$1 AND s.year_start BETWEEN $2 AND $3
                 GROUP BY 1",
            )
            .bind(tournament)
            .bind(from_year)
            .bind(to_year)
            .fetch_optional(&v1)
            .await
            .context("v1 tournament összesítés")?
            .unwrap_or(("(nincs ilyen tournament)".into(), 0, 0));
            println!(
                "v1 {}: {} meccs, {} oddsszal ({:.1}%)",
                name,
                matches,
                with_odds,
                if matches > 0 {
                    with_odds as f64 / matches as f64 * 100.0
                } else {
                    0.0
                }
            );

            let v1_teams: Vec<(String, String, String)> = sqlx::query_as(
                "SELECT DISTINCT t.name, coalesce(c.iso2,''), coalesce(t.gender,'M')
                 FROM teams t
                 JOIN matches m ON m.home_team_id=t.id OR m.away_team_id=t.id
                 JOIN seasons s ON s.id=m.season_id
                 LEFT JOIN countries c ON c.id=t.country_id
                 WHERE m.tournament_id=$1 AND s.year_start BETWEEN $2 AND $3",
            )
            .bind(tournament)
            .bind(from_year)
            .bind(to_year)
            .fetch_all(&v1)
            .await
            .context("v1 csapatok")?;

            let v2 = identity_repo::all_team_entities(&pool).await?;
            let mut by_key: HashMap<(String, String), usize> = HashMap::new();
            for row in &v2 {
                let key = (
                    football_domain::identity::fold_name(&row.canonical_name),
                    row.country_code.clone().unwrap_or_default(),
                );
                *by_key.entry(key).or_insert(0) += 1;
            }
            let mut resolved = 0usize;
            let mut unresolved: Vec<String> = Vec::new();
            for (name, iso2, gender) in &v1_teams {
                let key = (football_domain::identity::fold_name(name), iso2.clone());
                if by_key.get(&key) == Some(&1) {
                    resolved += 1;
                } else {
                    let _ = gender;
                    unresolved.push(format!("{name} ({iso2})"));
                }
            }
            println!(
                "csapatok: {} egyedi, v2-ben egyértelműen illeszkedő: {} ({:.1}%)",
                v1_teams.len(),
                resolved,
                if v1_teams.is_empty() {
                    0.0
                } else {
                    resolved as f64 / v1_teams.len() as f64 * 100.0
                }
            );
            if !unresolved.is_empty() {
                println!("illesztetlen minta (max 20):");
                for name in unresolved.iter().take(20) {
                    println!("  {name}");
                }
            }

            let markets: Vec<(String, String, i64)> = sqlx::query_as(
                "SELECT o.market, o.outcome, count(*)::bigint
                 FROM match_odds o
                 JOIN matches m ON m.id=o.match_id
                 JOIN seasons s ON s.id=m.season_id
                 WHERE m.tournament_id=$1 AND s.year_start BETWEEN $2 AND $3
                 GROUP BY 1,2 ORDER BY 3 DESC LIMIT 8",
            )
            .bind(tournament)
            .bind(from_year)
            .bind(to_year)
            .fetch_all(&v1)
            .await
            .context("v1 odds-piacok")?;
            println!("odds-piacok (v1):");
            for (market, outcome, count) in markets {
                println!("  {market} {outcome}: {count}");
            }
        }
        BackfillAction::V1Inventory {
            from_year,
            to_year,
            top,
        } => {
            let user = std::env::var("USER").unwrap_or_else(|_| "postgres".into());
            let v1_url = format!("postgres://{user}@127.0.0.1/football_app");
            let v1 = PgPoolOptions::new()
                .max_connections(2)
                .connect(&v1_url)
                .await
                .context("v1 adatbázis kapcsolat (football_app)")?;
            let v1_rows: Vec<(String, String, i32, i64, i64, i64)> = sqlx::query_as(
                "SELECT t.name, coalesce(c.iso2, ''), s.year_start::int, count(*)::bigint,
                        count(*) FILTER (WHERE m.home_score IS NOT NULL)::bigint,
                        count(*) FILTER (WHERE EXISTS (
                            SELECT 1 FROM match_odds o WHERE o.match_id = m.id))::bigint
                 FROM matches m
                 JOIN tournaments t ON t.id = m.tournament_id
                 JOIN seasons s ON s.id = m.season_id
                 LEFT JOIN countries c ON c.id = t.country_id
                 WHERE s.year_start BETWEEN $1 AND $2
                 GROUP BY 1, 2, 3
                 ORDER BY 4 DESC
                 LIMIT $3",
            )
            .bind(from_year)
            .bind(to_year)
            .bind(top)
            .fetch_all(&v1)
            .await
            .context("v1 lefedettség lekérés")?;

            // v2: foldolt verseny-név + szezon-kezdőév → meccsszám.
            let v2_rows: Vec<(String, String, String, i64)> = sqlx::query_as(
                "SELECT c.name, coalesce(co.code, ''), s.label, count(*)::bigint
                 FROM core.match m
                 JOIN core.competition c ON c.id = m.competition_id
                 JOIN core.season s ON s.id = m.season_id
                 LEFT JOIN core.country co ON co.id = c.country_id
                 GROUP BY 1, 2, 3",
            )
            .fetch_all(&pool)
            .await?;
            let mut v2_map: HashMap<(String, String, i32), i64> = HashMap::new();
            for (name, code, label, matches) in v2_rows {
                let year = label
                    .get(..4)
                    .and_then(|y| y.parse::<i32>().ok())
                    .unwrap_or(0);
                *v2_map
                    .entry((football_domain::identity::fold_name(&name), code, year))
                    .or_insert(0) += matches;
            }

            println!("v1 verseny | ország | szezon | v1 meccs | v1 odds % | v2 meccs | megjegyzés");
            let (mut total, mut matched) = (0i64, 0i64);
            for (name, country, year, matches, with_result, with_odds) in &v1_rows {
                let key = (
                    football_domain::identity::fold_name(name),
                    country.clone(),
                    *year,
                );
                let in_v2 = v2_map.get(&key).copied().unwrap_or(0);
                total += matches;
                matched += (*matches).min(in_v2);
                let note = if in_v2 == 0 {
                    "v2-ben nincs".to_string()
                } else if in_v2 >= *matches {
                    "lefedve".to_string()
                } else {
                    format!("résleges ({} hiány)", matches - in_v2)
                };
                println!(
                    "{} | {} | {}/{} | {} | {:.1}% | {} | {}",
                    name,
                    if country.is_empty() { "-" } else { country },
                    year,
                    year + 1,
                    matches,
                    *with_odds as f64 / *matches as f64 * 100.0,
                    in_v2,
                    note
                );
                let _ = with_result;
            }
            if total > 0 {
                println!(
                    "összesen: v1 {} meccs (top {}), v2-ben visszaigazolt ~{} ({:.1}%)",
                    total,
                    v1_rows.len(),
                    matched,
                    matched as f64 / total as f64 * 100.0
                );
            }
        }

        BackfillAction::Plan {
            source,
            from,
            to,
            leagues,
            new_leagues,
            apply,
        } => {
            if source != "footballdata" {
                anyhow::bail!("a backfill-tervezés egyelőre csak a footballdata forrást támogatja");
            }
            if new_leagues {
                let mut new_jobs = 0usize;
                for code in football_ingest::footballdata::new_league_codes() {
                    if !apply {
                        println!("  terv: new-{code} (minden szezon)");
                        new_jobs += 1;
                        continue;
                    }
                    new_jobs += worker_repo::insert_job_counted(
                        &pool,
                        &worker_repo::NewJob {
                            source_slug: "footballdata".into(),
                            domain: "backfill".into(),
                            entity_key: format!("new-{code}"),
                            event_type: "backfill".into(),
                            time_window: "all".into(),
                            due_at: Utc::now(),
                            priority: 200,
                        },
                    )
                    .await?;
                }
                println!(
                    "new-liga backfill terv: {} job{}{}",
                    new_jobs,
                    if apply {
                        " sorba állítva"
                    } else {
                        " (dry-run)"
                    },
                    if apply {
                        ""
                    } else {
                        " — --apply a sorba állításhoz"
                    }
                );
            }
            let (Some(from), Some(to)) = (from, to) else {
                if new_leagues {
                    return Ok(());
                }
                anyhow::bail!("a szezonos backfillhez --from és --to kell");
            };
            let codes: Vec<String> = if leagues == "all" {
                football_ingest::footballdata::league_codes()
                    .into_iter()
                    .map(str::to_string)
                    .collect()
            } else {
                leagues
                    .split(',')
                    .map(|c| c.trim().to_ascii_lowercase())
                    .filter(|c| !c.is_empty())
                    .collect()
            };
            let mut planned = 0usize;
            let mut skipped = 0usize;
            for code in &codes {
                let first = football_ingest::footballdata::first_season(code)
                    .ok_or_else(|| anyhow::anyhow!("ismeretlen liga-kód: {code}"))?;
                for start in from..=to {
                    if start < first {
                        skipped += 1;
                        continue;
                    }
                    let season = format!("{:02}{:02}", start % 100, (start + 1) % 100);
                    let label = football_ingest::footballdata::season_label_from_code(&season)
                        .expect("érvényes szezonkód");
                    if !apply {
                        if planned < 6 {
                            println!("  terv: {code} {label} ({season})");
                        }
                        planned += 1;
                        continue;
                    }
                    let inserted = worker_repo::insert_job_counted(
                        &pool,
                        &worker_repo::NewJob {
                            source_slug: "footballdata".into(),
                            domain: "backfill".into(),
                            entity_key: code.clone(),
                            event_type: "backfill".into(),
                            time_window: season,
                            due_at: Utc::now(),
                            priority: 200,
                        },
                    )
                    .await?;
                    planned += inserted;
                }
            }
            println!(
                "backfill terv: {} job{}, {} kihagyott (a liga még nem létezett){}",
                planned,
                if apply {
                    " sorba állítva"
                } else {
                    " (dry-run)"
                },
                skipped,
                if apply {
                    ""
                } else {
                    " — --apply a sorba állításhoz"
                }
            );
        }
    }
    Ok(())
}
