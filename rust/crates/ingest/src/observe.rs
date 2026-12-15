use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use sha2::Digest;
use sqlx::PgPool;
use uuid::Uuid;

/// A csapatnév-megfigyelés kulcsa: erre a párra fut az őr.
const TEAM_KIND: &str = "team";
const TEAM_IDENTITY_ASPECT: &str = "team_identity";

/// Névváltás engedélyezett-e ugyanarra a `source_record_key`-ra.
///
/// Szabály: az első név mindig, azonos (ékezet és írásjel nélkül) név mindig,
/// más név csak bizonyítékkal. Bizonyíték a payload `name_evidence` mezője
/// (pl. `slug`: a megjelenített név törzsneve egyezik a link slugjával).
///
/// Ez fogja meg a 2026-11-17-i soccerway-esetet: ugyanarra a kulcsra a nevek
/// keresztbe cserélődtek (Lithuania U19 / Germany U19), bizonyíték nélkül.
fn name_change_allowed(previous: Option<&str>, new_name: &str, evidence: Option<&str>) -> bool {
    let Some(previous) = previous else {
        return true;
    };
    if new_name.trim().is_empty() {
        return true;
    }
    if football_domain::identity::fold_name(previous)
        == football_domain::identity::fold_name(new_name)
    {
        return true;
    }
    evidence.is_some_and(|value| !value.trim().is_empty())
}

#[allow(clippy::too_many_arguments)]
pub async fn insert_observation(
    pool: &PgPool,
    source_id: Uuid,
    capture_id: Uuid,
    entity_kind: &str,
    aspect: &str,
    natural_key: &str,
    source_record_key: &str,
    observed_at: DateTime<Utc>,
    normalized_payload: serde_json::Value,
) -> Result<Uuid> {
    let content_bytes = serde_json::to_vec(&normalized_payload)?;
    let content_hash = hex::encode(sha2::Sha256::digest(&content_bytes));
    let id = Uuid::now_v7();

    // Őr: csapatnév-váltás csak bizonyítékkal. A forrás ugyanarra a kulcsra
    // ne írjon felül egy másik nevet bizonyíték nélkül (keresztbe tett sorok).
    if entity_kind == TEAM_KIND
        && aspect == TEAM_IDENTITY_ASPECT
        && let Some(name) = normalized_payload.get("name").and_then(|v| v.as_str())
    {
        let evidence = normalized_payload
            .get("name_evidence")
            .and_then(|v| v.as_str());
        let previous: Option<(Uuid, String)> = sqlx::query_as(
            "SELECT id, coalesce(normalized_payload->>'name','')
               FROM stage.observation
              WHERE source_id=$1 AND entity_kind=$2 AND aspect=$3
                AND source_record_key=$4
              ORDER BY observed_at DESC, id DESC
              LIMIT 1",
        )
        .bind(source_id)
        .bind(entity_kind)
        .bind(aspect)
        .bind(source_record_key)
        .fetch_optional(pool)
        .await
        .context("előző név lekérdezése")?;
        if let Some((previous_id, previous_name)) = previous
            && !name_change_allowed(Some(&previous_name), name, evidence)
        {
            tracing::warn!(
                source_record_key,
                previous_name,
                new_name = name,
                "csapatnév-váltás bizonyíték nélkül: a megfigyelés kimarad"
            );
            return Ok(previous_id);
        }
    }

    sqlx::query(
        "INSERT INTO stage.observation
         (id, source_id, capture_id, entity_kind, aspect, natural_key,
          source_record_key, observed_at, event_time, normalized_payload,
          schema_version, quality_flags, content_hash)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$8,$9,'1.0','{}',$10)
         ON CONFLICT (source_id, entity_kind, aspect, source_record_key, content_hash)
         DO NOTHING",
    )
    .bind(id)
    .bind(source_id)
    .bind(capture_id)
    .bind(entity_kind)
    .bind(aspect)
    .bind(natural_key)
    .bind(source_record_key)
    .bind(observed_at)
    .bind(normalized_payload)
    .bind(&content_hash)
    .execute(pool)
    .await?;

    sqlx::query_scalar(
        "SELECT id FROM stage.observation
         WHERE source_id=$1 AND entity_kind=$2 AND aspect=$3
           AND source_record_key=$4 AND content_hash=$5",
    )
    .bind(source_id)
    .bind(entity_kind)
    .bind(aspect)
    .bind(source_record_key)
    .bind(content_hash)
    .fetch_one(pool)
    .await
    .context("megfigyelés azonosító")
}

#[cfg(test)]
mod tests {
    use super::name_change_allowed;

    /// 2026-11-17, soccerway: ugyanarra a `source_record_key`-ra a nevek
    /// keresztbe cserélődtek (Lithuania U19 / Germany U19).
    #[test]
    fn crossed_team_name_needs_evidence() {
        assert!(!name_change_allowed(
            Some("Lithuania U19"),
            "Germany U19",
            None
        ));
        assert!(!name_change_allowed(
            Some("Lithuania U19"),
            "Germany U19",
            Some("   ")
        ));
        assert!(name_change_allowed(
            Some("Lithuania U19"),
            "Germany U19",
            Some("slug")
        ));
    }

    #[test]
    fn unchanged_or_first_team_name_always_passes() {
        assert!(name_change_allowed(None, "Germany U19", None));
        assert!(name_change_allowed(
            Some("Lithuania U19"),
            "Lithuania U19",
            None
        ));
        // Ékezet/írásjel eltérés nem névváltás.
        assert!(name_change_allowed(
            Some("Santiago Morning"),
            "Santiago  Morning",
            None
        ));
    }
}
