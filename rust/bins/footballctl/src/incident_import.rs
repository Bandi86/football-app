//! Offline esemény-visszatöltés: research ESPN meccs-idővonalak a helyi
//! JSON-ekből, hálózat nélkül. Alapból dry-run, apply-val auditált upsert
//! (S276). A meccs kizárólag a stabil `espn:<id>` source-ref úton kötődik;
//! nincs név- vagy időalapú találgatás.

use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use chrono::{DateTime, Datelike, NaiveDate, Utc};
use football_ingest::research_events::detail_incidents;
use serde_json::Value;
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Default)]
pub struct IncidentReport {
    pub files: usize,
    pub matches: usize,
    pub incidents: usize,
    pub written: usize,
    pub skipped: Vec<String>,
    pub applied: bool,
}

fn day_dir(api_root: &Path, date: NaiveDate) -> PathBuf {
    api_root
        .join("matches")
        .join(format!("{:04}", date.year()))
        .join(format!("{:02}", date.month()))
        .join(format!("{:02}", date.day()))
}

fn str_value(value: Option<&Value>) -> Option<String> {
    value
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
}

fn i32_value(value: Option<&Value>) -> Option<i32> {
    value
        .and_then(Value::as_i64)
        .and_then(|v| i32::try_from(v).ok())
}

fn i16_value(value: Option<&Value>) -> Option<i16> {
    value
        .and_then(Value::as_i64)
        .and_then(|v| i16::try_from(v).ok())
}

/// A nyers ESPN detail a teljes idővonalat hordozza (`keyEvents`); a
/// `matches/**` exporter csak gólokat és `type: null` mezőket ír. A nyers
/// fájl nyer, ha van benne esemény — így a kártyák és cserék is megjelennek.
/// Eseményeket hordozó research detail fájlok: ESPN mellett FotMob,
/// LiveScore és Forebet is szolgáltat `events` blokkot.
fn is_incident_detail_file(name: &str) -> bool {
    Path::new(name).extension().and_then(|e| e.to_str()) == Some("json")
        && (name.contains("_espn")
            || name.contains("_fm")
            || name.contains("_ls")
            || name.contains("_fb")
            || name.starts_with("espn-")
            || name.starts_with("fm-")
            || name.starts_with("ls-")
            || name.starts_with("fb-"))
}

fn choose_document(
    api_root: &Path,
    matches_path: &Path,
    doc: &Value,
    date: NaiveDate,
    uid: &str,
) -> Result<(Value, PathBuf)> {
    let Some(espn_id) = uid.strip_prefix("espn:") else {
        return Ok((doc.clone(), matches_path.to_path_buf()));
    };
    // api_root = <research>/api/v1; a nyers fájlok a research gyökerében,
    // dátum/raw/details alatt élnek.
    let research_root = api_root.parent().and_then(Path::parent).unwrap_or(api_root);
    let raw_path = research_root
        .join(format!("{:04}", date.year()))
        .join(format!("{:02}", date.month()))
        .join(format!("{:02}", date.day()))
        .join("raw")
        .join("details")
        .join(format!("espn-{espn_id}.json"));
    if !raw_path.is_file() {
        return Ok((doc.clone(), matches_path.to_path_buf()));
    }
    let raw: Value = serde_json::from_slice(&std::fs::read(&raw_path)?)
        .with_context(|| format!("nyers detail JSON: {}", raw_path.display()))?;
    if detail_incidents(&raw).is_empty() {
        return Ok((doc.clone(), matches_path.to_path_buf()));
    }
    Ok((raw, raw_path))
}

fn captured_at(doc: &Value, path: &Path) -> DateTime<Utc> {
    doc.get("meta")
        .and_then(|m| m.get("generated_at"))
        .and_then(Value::as_str)
        .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
        .map(|d| d.with_timezone(&Utc))
        .or_else(|| {
            std::fs::metadata(path)
                .ok()
                .and_then(|m| m.modified().ok())
                .map(DateTime::<Utc>::from)
        })
        .unwrap_or_else(Utc::now)
}

pub async fn run(
    pool: &PgPool,
    api_root: &Path,
    from: NaiveDate,
    to: NaiveDate,
    apply: bool,
) -> Result<IncidentReport> {
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='research'")
        .fetch_one(pool)
        .await
        .context("research forrás hiányzik")?;
    let mut report = IncidentReport {
        applied: apply,
        ..Default::default()
    };
    let mut date = from;
    loop {
        let dir = day_dir(api_root, date);
        let mut files: Vec<PathBuf> = std::fs::read_dir(&dir)
            .into_iter()
            .flatten()
            .filter_map(|entry| entry.ok().map(|e| e.path()))
            .filter(|p| {
                p.file_name()
                    .and_then(|n| n.to_str())
                    .is_some_and(is_incident_detail_file)
            })
            .collect();
        files.sort();
        for path in files {
            let bytes = std::fs::read(&path)
                .with_context(|| format!("detail olvasása: {}", path.display()))?;
            let doc: Value = serde_json::from_slice(&bytes)
                .with_context(|| format!("{} JSON", path.display()))?;
            report.files += 1;
            let Some(uid) = str_value(doc.get("id")) else {
                report.skipped.push(format!("{}: nincs id", path.display()));
                continue;
            };
            let (chosen, chosen_path) = choose_document(api_root, &path, &doc, date, &uid)?;
            let incidents = detail_incidents(&chosen);
            if incidents.is_empty() {
                report.skipped.push(format!("{uid}: nincs esemény"));
                continue;
            }
            let match_id: Option<Uuid> = sqlx::query_scalar(
                "SELECT entity_id FROM identity.source_entity_ref
                  WHERE source_id=$1 AND entity_kind='match' AND source_entity_id=$2 LIMIT 1",
            )
            .bind(source_id)
            .bind(&uid)
            .fetch_optional(pool)
            .await?;
            let Some(match_id) = match_id else {
                report
                    .skipped
                    .push(format!("{uid}: nincs kanonikus meccs-ref"));
                continue;
            };
            let captured_at = captured_at(&chosen, &chosen_path);
            report.matches += 1;
            report.incidents += incidents.len();
            if apply {
                let mut tx = pool.begin().await?;
                sqlx::query("DELETE FROM fact.match_incidents WHERE match_id=$1 AND source_id=$2")
                    .bind(match_id)
                    .bind(source_id)
                    .execute(&mut *tx)
                    .await?;
                for (index, incident) in incidents.iter().enumerate() {
                    let no = i32::try_from(index + 1)?;
                    let side =
                        str_value(incident.get("side")).filter(|s| s == "home" || s == "away");
                    sqlx::query(
                        "INSERT INTO fact.match_incidents
                         (match_id, source_id, captured_at, incident_no, side, incident_type,
                          minute, detail, player_name, related_player_name,
                          player_source_id, related_player_source_id,
                          score_after_home, score_after_away)
                         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)",
                    )
                    .bind(match_id)
                    .bind(source_id)
                    .bind(captured_at)
                    .bind(no)
                    .bind(side)
                    .bind(str_value(incident.get("incident_type")).unwrap_or_default())
                    .bind(i32_value(incident.get("minute")))
                    .bind(str_value(incident.get("detail")))
                    .bind(str_value(incident.get("player_name")))
                    .bind(str_value(incident.get("related_player_name")))
                    .bind(str_value(incident.get("player_source_id")))
                    .bind(str_value(incident.get("related_player_source_id")))
                    .bind(i16_value(incident.get("score_after_home")))
                    .bind(i16_value(incident.get("score_after_away")))
                    .execute(&mut *tx)
                    .await?;
                }
                sqlx::query(
                    "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
                     VALUES ($1,'cli','incident_import','match',$2,$3)",
                )
                .bind(Uuid::now_v7())
                .bind(match_id)
                .bind(serde_json::json!({
                    "reason": "S276: ESPN keyEvents / null-typed goals from local research JSON",
                    "source_ref": uid,
                    "file": chosen_path.file_name().and_then(|n| n.to_str()),
                    "incidents": incidents.len(),
                    "captured_at": captured_at.to_rfc3339(),
                }))
                .execute(&mut *tx)
                .await?;
                tx.commit().await?;
                report.written += 1;
            }
        }
        if date == to {
            break;
        }
        let Some(next) = date.succ_opt() else { break };
        date = next;
    }
    Ok(report)
}

#[cfg(test)]
mod tests {
    use super::is_incident_detail_file;

    #[test]
    fn incident_detail_filter_includes_all_research_formats() {
        assert!(is_incident_detail_file(
            "2026-12-19_ac-milan_espn401932578.json"
        ));
        assert!(is_incident_detail_file("2026-12-19_ac-milan_fm888452.json"));
        assert!(is_incident_detail_file("2026-12-21_wolves_ls1870903.json"));
        assert!(is_incident_detail_file("2026-12-21_al-jeel_fb2567849.json"));
        assert!(!is_incident_detail_file("2026-12-21_summary.json"));
    }
}
