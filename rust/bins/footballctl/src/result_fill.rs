//! Auditált kézi eredmény-pótlás hálózatos forrásból (S263).
//!
//! Csak akkor ír, ha a felhasználó `--apply`-t adott. A 0:0 eredmény csak
//! akkor írható, ha a kötelező `note` legalább két független forrás URL-jét
//! tartalmazza: a forrás nélküli hiányt helyesen jelzi a hiány, nem kitalált
//! döntetlen, de a több forrással igazolt 0:0 nem maradhat hiány.
//! Az írás a `storage::manual` auditált útján történik: observation +
//! provenance + `core.match_result` + audit event egy tranzakcióban,
//! majd reverify és publish gate újraszámolása — ugyanaz, mint az API
//! `/v1/match/{id}/manual-result` útja, CLI-ből, ops token nélkül.

use anyhow::{Context, Result, bail};
use football_domain::manual_edit::{ManualMatchEdit, ManualResultEdit, validate_manual_edit};
use football_storage::object_store::ObjectStore;
use football_storage::repositories::manual::{
    MANUAL_POLICY_VERSION, ManualMatchEditInput, apply_manual_match_edit,
};
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Default)]
pub struct ResultFillReport {
    pub match_id: Uuid,
    pub home_ft: i16,
    pub away_ft: i16,
    pub applied: bool,
    pub audit_id: Option<Uuid>,
}

/// A tiltások DB-elérés előtt; külön függvény, hogy egységtesztelhető legyen.
fn validate_result_input(home_ft: i16, away_ft: i16, note: &str) -> Result<()> {
    if home_ft < 0 || away_ft < 0 {
        bail!("negatív gólszám nem megengedett");
    }
    if note.trim().len() < 10 {
        bail!("a forrás és indoklás kötelező (legalább 10 karakter)");
    }
    let source_urls = note.matches("https://").count() + note.matches("http://").count();
    if home_ft == 0 && away_ft == 0 && source_urls < 2 {
        bail!(
            "0:0 eredmény írása csak legalább 2 független forrás URL-jével engedélyezett — egyébként a hiány maradjon hiány"
        );
    }
    Ok(())
}

pub async fn run(
    pool: &PgPool,
    data_dir: &std::path::Path,
    match_id: Uuid,
    home_ft: i16,
    away_ft: i16,
    note: &str,
    apply: bool,
) -> Result<ResultFillReport> {
    validate_result_input(home_ft, away_ft, note)?;

    let exists: Option<Uuid> = sqlx::query_scalar("SELECT id FROM core.match WHERE id=$1")
        .bind(match_id)
        .fetch_optional(pool)
        .await
        .context("meccs keresése")?;
    if exists.is_none() {
        bail!("nincs ilyen meccs: {match_id}");
    }
    let already: Option<i16> =
        sqlx::query_scalar("SELECT home_ft FROM core.match_result WHERE match_id=$1 LIMIT 1")
            .bind(match_id)
            .fetch_optional(pool)
            .await
            .context("meglévő eredmény keresése")?;
    if already.is_some() {
        bail!("a meccsnek már van eredménye — tételes javítás kell, nem fill");
    }

    let edit = ManualMatchEdit {
        kickoff_at: None,
        kickoff_precision: None,
        status: None,
        result: Some(ManualResultEdit {
            home_ft: Some(home_ft),
            away_ft: Some(away_ft),
            home_ht: None,
            away_ht: None,
            home_et: None,
            away_et: None,
            home_pens: None,
            away_pens: None,
            decided_by: None,
        }),
        note: note.to_owned(),
    };
    let validated = validate_manual_edit(&edit).context("érvénytelen kézi szerkesztés")?;
    let mut report = ResultFillReport {
        match_id,
        home_ft,
        away_ft,
        applied: apply,
        audit_id: None,
    };
    if !apply {
        return Ok(report);
    }

    let store = ObjectStore::new(data_dir).context("objektumtár")?;
    let outcome = apply_manual_match_edit(
        pool,
        &store,
        ManualMatchEditInput {
            match_id,
            actor: "result-fill",
            edit: &validated,
            idempotency_key: Some(&format!("result-fill:{match_id}:{home_ft}-{away_ft}")),
            policy_version: MANUAL_POLICY_VERSION,
        },
    )
    .await
    .context("auditált eredményírás")?;
    report.audit_id = Some(outcome.audit_id);

    if let Err(err) = football_worker::tick::reverify_match(pool, match_id).await {
        tracing::error!(error=%err, %match_id, "result-fill utáni reverify sikertelen");
    }
    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zero_zero_is_refused_without_corroboration() {
        let err = validate_result_input(0, 0, "Forrás: https://example.com/result").unwrap_err();
        assert!(err.to_string().contains("0:0"));
        assert!(validate_result_input(2, 1, "Forrás: https://example.com/result").is_ok());
        assert!(validate_result_input(2, 1, "rövid").is_err());
    }

    #[test]
    fn zero_zero_is_allowed_with_two_independent_sources() {
        let note = "Forrás: https://www.espn.com/soccer/match/_/gameId/1 + https://en.fcdynamo.ru/news/1 (két független forrás egybehangzó 0:0)";
        assert!(validate_result_input(0, 0, note).is_ok());
        assert!(validate_result_input(2, 1, "rövid").is_err());
    }
}
