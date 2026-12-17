//! S216/S229: feloldatlan cross-source duplikátumok rendezése.
//!
//! Nem töröl, nem fuzzy-merge-el: minden változás `ops.audit_event`ben
//! rögzített és visszaállítható. A CLI alapból dry-run.
//!
//! S228: a leállított sorokat `duplicate_placeholder=true`vel is jelöli,
//! hogy a későbbi ingest (`canonicalize::merge_status_guarded`) ne éleszthesse
//! újra a duplikátumot a `canceled -> postponed` forrásjavítással.
//!
//! S229: a `date_only` placeholder csak az egyik eset volt. Ugyanaz a
//! kanonikus csapatpár ugyanazon a napon két külön verseny alatt is
//! duplikátum (pl. Coupe de France FR + XX, Prva Liga + 1st League).
//! A győztes választása determinisztikus, nem név-fuzzy:
//!   1. `date_only` sor sosem győztes;
//!   2. az eredményt hordozó sor nyer;
//!   3. az országkódos verseny nyer az `XX`/ország nélküli felett;
//!   4. végül az alacsonyabb UUID nyer.
//!
//! A vesztesek `canceled`re kerülnek és megjelölésre, az `exact` győztes
//! érintetlen marad.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use serde_json::json;
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DuplicateResolution {
    pub loser_id: Uuid,
    pub winner_id: Uuid,
}

/// id, home, away, nap, precision, status, competition_id, jelölve,
/// van-e eredmény, van-e országkódos verseny.
type RawRow = (
    Uuid,
    Uuid,
    Uuid,
    NaiveDate,
    String,
    String,
    Uuid,
    bool,
    bool,
    bool,
);

/// A rendezendő párok: egy kanonikus csapatpár + UTC-nap, több versennyel.
/// A győztes kiválasztása a fenti S229 szabály; a többi sor vesztes
/// (kivéve a már leállított és jelölt sorok — azok idempotensek).
pub async fn candidates(
    pool: &PgPool,
    from: Option<NaiveDate>,
    to: Option<NaiveDate>,
) -> Result<Vec<DuplicateResolution>> {
    let rows: Vec<RawRow> = sqlx::query_as(
        "SELECT m.id, m.home_team_id, m.away_team_id, (m.kickoff_at AT TIME ZONE 'UTC')::date,
                m.kickoff_precision, m.status, m.competition_id,
                m.duplicate_placeholder,
                EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id),
                EXISTS (SELECT 1 FROM core.competition c
                          JOIN core.country co ON co.id = c.country_id
                         WHERE c.id = m.competition_id AND co.code <> 'XX')
           FROM core.match m
          WHERE ($1::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date >= $1)
            AND ($2::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date <= $2)",
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await
    .context("duplikátum-jelöltek lekérése")?;

    use std::collections::HashMap;
    let mut groups: HashMap<(Uuid, Uuid, NaiveDate), Vec<&RawRow>> = HashMap::new();
    for row in &rows {
        let key = if row.1 <= row.2 {
            (row.1, row.2, row.3)
        } else {
            (row.2, row.1, row.3)
        };
        groups.entry(key).or_default().push(row);
    }

    let mut result = Vec::new();
    for members in groups.values() {
        if members.len() < 2 {
            continue;
        }
        // S229b: a versenyek száma nem feltétel. Az entitás-merge (névvariáns)
        // után ugyanabban a versenyben is megjelenhet a duplikátum — ilyenkor
        // a `duplicate_kickoff_groups`/`duplicate_fixture_groups` kapu jelez.
        // A rendezési kulcs: (eredmény, ország, fordított UUID) — a max
        // így az alacsonyabb UUID-t választja egyenlő eredmény/orzág mellett.
        //
        // S318: csak élő sor lehet győztes. A leállított placeholder archivált
        // sor; ha őt választanánk, a hozzá tartozó élő sor is leállna, és a
        // fixture mindkét sorból eltűnne (mért: KNVB Beker, 2026-12-15,
        // 24 sor). Ha nincs legalább két élő sor, nincs rendeznivaló.
        let live: Vec<&RawRow> = members
            .iter()
            .copied()
            .filter(|r| !(r.5 == "canceled" && r.7))
            .collect();
        if live.len() < 2 {
            continue;
        }
        let winner = live
            .iter()
            .filter(|r| r.4 == "exact")
            .max_by_key(|r| (r.8, r.9, std::cmp::Reverse(r.0)))
            .or_else(|| {
                live.iter()
                    .max_by_key(|r| (r.8, r.9, std::cmp::Reverse(r.0)))
            });
        let Some(winner) = winner else {
            continue;
        };

        for row in members
            .iter()
            // S228: a már leállított és jelölt sorok idempotensek; a még
            // nem jelölt canceled sorokat viszont most védjük (régi S216).
            .filter(|r| r.0 != winner.0 && (r.5 != "canceled" || !r.7))
        {
            result.push(DuplicateResolution {
                loser_id: row.0,
                winner_id: winner.0,
            });
        }
    }
    result.sort_by_key(|r| (r.winner_id, r.loser_id));
    Ok(result)
}

/// A rendezés végrehajtása egy tranzakcióban. Idempotens: második futás 0 sort ír.
pub async fn apply(
    pool: &PgPool,
    from: Option<NaiveDate>,
    to: Option<NaiveDate>,
) -> Result<(usize, usize)> {
    let candidates = candidates(pool, from, to).await?;
    let affected = candidates.len();
    let mut tx = pool.begin().await?;
    for resolution in &candidates {
        let updated = sqlx::query(
            "UPDATE core.match
                SET status='canceled', duplicate_placeholder=true, updated_at=now()
              WHERE id=$1 AND (status<>'canceled' OR NOT duplicate_placeholder)",
        )
        .bind(resolution.loser_id)
        .execute(&mut *tx)
        .await
        .context("duplikátum sor canceledre állítása")?;
        if updated.rows_affected() == 0 {
            continue;
        }
        sqlx::query(
            "INSERT INTO ops.audit_event
             (id, actor, action, subject_kind, subject_id, detail, created_at)
             VALUES ($1,'cli','duplicate_fixture_cancel','match',$2,$3,now())",
        )
        .bind(Uuid::now_v7())
        .bind(resolution.loser_id)
        .bind(json!({
            "reason": "S229: cross-source duplikátum; determinisztikus győztes (eredmény > ország > UUID)",
            "winner_id": resolution.winner_id,
            "policy": "result-country-uuid-rule",
        }))
        .execute(&mut *tx)
        .await
        .context("duplikátum-rendezés audit eventje")?;
    }
    tx.commit().await?;
    let _ = crate::repositories::integrity::mark_integrity_cache_stale(pool).await;
    let groups = candidates
        .iter()
        .map(|r| r.winner_id)
        .collect::<std::collections::HashSet<_>>()
        .len();
    Ok((groups, affected))
}
