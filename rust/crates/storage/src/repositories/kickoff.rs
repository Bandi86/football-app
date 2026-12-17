//! Kickoff-kiválasztás: egy meccs kezdésének tudatos revíziója.
//!
//! A `verification::conflict::resolve_conflict` csak a döntést rögzíti; ez a
//! modul a nyertes megfigyelés értékét a meccs sorára is alkalmazza, átállítja
//! a kiválasztott provenance-sort, lezárja a nyitott kickoff-konfliktust és
//! auditál. A művelet idempotens: ugyanarra a megfigyelésre újra futtatva nem
//! ír új állapotot, csak a döntést erősíti meg.
//!
//! Mért eset: Győri ETO–Nyíregyháza, ahol a v1 `date_only` 12:00Z helyőrzője
//! volt kiválasztva a research pontos 15:30Z kickoffja helyett.

use anyhow::{Context, Result, bail};
use chrono::{DateTime, Utc};
use football_domain::KickoffPrecision;
use sqlx::PgPool;
use uuid::Uuid;

/// A kiválasztás előtti és utáni állapot (auditálható diff).
#[derive(Debug, Clone)]
pub struct KickoffSelection {
    pub old_kickoff_at: DateTime<Utc>,
    pub old_precision: String,
    pub new_kickoff_at: DateTime<Utc>,
    pub new_precision: String,
}

/// A `manual-kickoff` policy verzió a provenance-soron.
pub const KICKOFF_POLICY_VERSION: &str = "manual-kickoff-1.0";

/// A megfigyelés kickoff- és precíziós értéke a payloadból.
fn parse_kickoff(payload: &serde_json::Value) -> Result<(DateTime<Utc>, KickoffPrecision)> {
    let kickoff = payload
        .get("kickoff_at")
        .and_then(serde_json::Value::as_str)
        .context("a megfigyelés payloadjában nincs kickoff_at")?
        .parse::<DateTime<Utc>>()
        .context("a megfigyelés kickoff_at nem UTC időbélyeg")?;
    let precision = payload
        .get("kickoff_precision")
        .and_then(serde_json::Value::as_str)
        .and_then(KickoffPrecision::parse)
        // Hiányzó jelölés = pontos idő (a `date_only` minden adapterben explicit).
        .unwrap_or(KickoffPrecision::Exact);
    Ok((kickoff, precision))
}

/// A megfigyelés kezdésének kiválasztása a meccsre, auditáltan.
pub async fn select_kickoff(
    pool: &PgPool,
    match_id: Uuid,
    observation_id: Uuid,
    reason: &str,
) -> Result<KickoffSelection> {
    if reason.trim().is_empty() {
        bail!("a kickoff kiválasztásához kötelező indoklás");
    }
    let mut tx = pool.begin().await?;

    let linked: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1 FROM fact.provenance p
             WHERE p.subject_kind='match' AND p.subject_id=$1
               AND p.field_key='kickoff_at' AND p.observation_id=$2
         )",
    )
    .bind(match_id)
    .bind(observation_id)
    .fetch_one(&mut *tx)
    .await
    .context("a megfigyelés kickoff-provenance ellenőrzése")?;
    if !linked {
        bail!("a megfigyelés nem tartozik a meccs kickoff-provenance-láncához");
    }

    let payload: serde_json::Value =
        sqlx::query_scalar("SELECT normalized_payload FROM stage.observation WHERE id=$1")
            .bind(observation_id)
            .fetch_one(&mut *tx)
            .await
            .context("a megfigyelés payloadjának betöltése")?;
    let (new_kickoff_at, new_precision) = parse_kickoff(&payload)?;

    let (old_kickoff_at, old_precision): (DateTime<Utc>, String) = sqlx::query_as(
        "SELECT kickoff_at, kickoff_precision FROM core.match WHERE id=$1 FOR UPDATE",
    )
    .bind(match_id)
    .fetch_one(&mut *tx)
    .await
    .context("a meccs sorának betöltése")?;

    sqlx::query(
        "UPDATE core.match SET kickoff_at=$2, kickoff_precision=$3, updated_at=now() WHERE id=$1",
    )
    .bind(match_id)
    .bind(new_kickoff_at)
    .bind(new_precision.as_str())
    .execute(&mut *tx)
    .await
    .context("a meccs kickoffjának frissítése")?;

    sqlx::query(
        "UPDATE fact.provenance SET is_selected=false
          WHERE subject_kind='match' AND subject_id=$1 AND field_key='kickoff_at' AND is_selected",
    )
    .bind(match_id)
    .execute(&mut *tx)
    .await
    .context("a korábbi kickoff-provenance jelölésének megszüntetése")?;

    sqlx::query(
        "INSERT INTO fact.provenance
           (subject_kind, subject_id, field_key, observation_id, is_selected,
            policy_version, valid_from)
         VALUES ('match',$1,'kickoff_at',$2,true,$3,now())
         ON CONFLICT (subject_kind, subject_id, field_key, observation_id) DO UPDATE SET
           is_selected=EXCLUDED.is_selected,
           policy_version=EXCLUDED.policy_version,
           valid_from=EXCLUDED.valid_from,
           valid_to=NULL",
    )
    .bind(match_id)
    .bind(observation_id)
    .bind(KICKOFF_POLICY_VERSION)
    .execute(&mut *tx)
    .await
    .context("az új kickoff-provenance beírása")?;

    sqlx::query(
        "UPDATE fact.conflict
            SET status='resolved_manual', winner_observation_id=$2,
                resolved_at=now(), resolution_reason=$3
          WHERE subject_kind='match' AND subject_id=$1
            AND field_key IN ('kickoff_at','match') AND status='unresolved'",
    )
    .bind(match_id)
    .bind(observation_id)
    .bind(reason)
    .execute(&mut *tx)
    .await
    .context("a nyitott kickoff-konfliktus lezárása")?;

    sqlx::query(
        "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
         VALUES ($1,'cli','kickoff_selection','match',$2,$3)",
    )
    .bind(Uuid::now_v7())
    .bind(match_id)
    .bind(serde_json::json!({
        "reason": reason,
        "winner_observation_id": observation_id,
        "old_kickoff_at": old_kickoff_at.to_rfc3339(),
        "old_precision": old_precision,
        "new_kickoff_at": new_kickoff_at.to_rfc3339(),
        "new_precision": new_precision.as_str(),
        "policy": KICKOFF_POLICY_VERSION,
    }))
    .execute(&mut *tx)
    .await
    .context("a kiválasztás auditálása")?;

    tx.commit().await?;
    let _ = crate::repositories::integrity::mark_integrity_cache_stale(pool).await;
    Ok(KickoffSelection {
        old_kickoff_at,
        old_precision,
        new_kickoff_at,
        new_precision: new_precision.as_str().to_string(),
    })
}
