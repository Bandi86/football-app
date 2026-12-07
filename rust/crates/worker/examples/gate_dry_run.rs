//! Read-only dry-run diff: az aktuális szabálykészlettel újraszámolt gate
//! állapot összevetése a tárolt állapottal. Semmit nem ír az adatbázisba.
//!
//! Használat:
//!   DATABASE_URL=... cargo run -p football-worker --example gate_dry_run
//!
//! Opcionális környezeti változók: `DRY_RUN_LIMIT` (vizsgált gate-ek száma),
//! `DRY_RUN_CONCURRENCY` (párhuzamosság).
//!
//! Kimenet: stdout-ra CSV
//! (`match_id,publish_date,old_state,new_state,old_rule_set,rules,findings`),
//! stderr-re összegzés.

use std::sync::Arc;

use anyhow::{Context, Result};
use football_domain::evaluate_publish_state;
use football_worker::tick::evaluate_match_readonly;
use sqlx::PgPool;
use tokio::sync::Semaphore;
use tokio::task::JoinSet;
use uuid::Uuid;

/// Egy gate, amelynek az újraszámolt állapota eltér a tárolttól.
struct Flip {
    match_id: Uuid,
    publish_date: String,
    old_state: String,
    new_state: String,
    old_rule_set: String,
    blockers: Vec<String>,
    findings: Vec<String>,
}

#[tokio::main]
async fn main() -> Result<()> {
    let url = std::env::var("DATABASE_URL").context("DATABASE_URL hiányzik")?;
    let limit: i64 = std::env::var("DRY_RUN_LIMIT")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(i64::MAX);
    let concurrency: usize = std::env::var("DRY_RUN_CONCURRENCY")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(16);

    // Opcionális szűrés konkrét meccs-azonosítókra (`DRY_RUN_IDS`, vesszővel).
    let ids: Option<Vec<Uuid>> = std::env::var("DRY_RUN_IDS").ok().map(|raw| {
        raw.split(',')
            .filter_map(|part| Uuid::parse_str(part.trim()).ok())
            .collect()
    });

    let pool = PgPool::connect(&url).await?;
    let rows: Vec<(Uuid, String, String, String)> = sqlx::query_as(
        "SELECT g.match_id, g.publish_date::text, g.state, g.rule_set_version
           FROM ops.publish_gate g
          WHERE ($3::bool OR g.state <> 'withheld')
            AND ($2::uuid[] IS NULL OR g.match_id = ANY($2))
          ORDER BY g.publish_date, g.match_id
          LIMIT $1",
    )
    .bind(limit)
    .bind(ids.as_deref())
    .bind(std::env::var("DRY_RUN_INCLUDE_WITHHELD").is_ok())
    .fetch_all(&pool)
    .await
    .context("publikált gate-ek betöltése")?;

    let total = rows.len();
    let semaphore = Arc::new(Semaphore::new(concurrency));
    let mut tasks: JoinSet<Result<Option<Flip>>> = JoinSet::new();

    for (match_id, publish_date, old_state, old_rule_set) in rows {
        let pool = pool.clone();
        let permit = semaphore.clone().acquire_owned().await?;
        tasks.spawn(async move {
            let _permit = permit;
            let (report, _kickoff) = evaluate_match_readonly(&pool, match_id).await?;
            let new_state = evaluate_publish_state(&report).as_db_str().to_string();
            if new_state == old_state {
                return Ok(None);
            }
            let blockers: Vec<String> = report
                .findings
                .iter()
                .filter(|f| f.severity == football_domain::Severity::Blocker)
                .map(|f| f.rule_key.to_string())
                .collect();
            let findings: Vec<String> = report
                .findings
                .iter()
                .map(|f| format!("{:?}:{}", f.severity, f.rule_key))
                .collect();
            Ok(Some(Flip {
                match_id,
                publish_date,
                old_state,
                new_state,
                old_rule_set,
                blockers,
                findings,
            }))
        });
    }

    let mut flips = Vec::new();
    let mut errors = 0usize;
    while let Some(joined) = tasks.join_next().await {
        match joined {
            Ok(Ok(Some(flip))) => flips.push(flip),
            Ok(Ok(None)) => {}
            Ok(Err(err)) => {
                errors += 1;
                if errors <= 10 {
                    eprintln!("hiba: {err:#}");
                }
            }
            Err(join_err) => {
                errors += 1;
                if errors <= 10 {
                    eprintln!("task hiba: {join_err}");
                }
            }
        }
    }

    println!("match_id,publish_date,old_state,new_state,old_rule_set,rules,findings");
    for flip in &flips {
        println!(
            "{},{},{},{},{},{},{}",
            flip.match_id,
            flip.publish_date,
            flip.old_state,
            flip.new_state,
            flip.old_rule_set,
            flip.blockers.join("|"),
            flip.findings.join("|")
        );
    }
    eprintln!(
        "ÖSSZEGZÉS: vizsgált={total} változó={} hiba={errors} párhuzamosság={concurrency}",
        flips.len()
    );
    Ok(())
}
