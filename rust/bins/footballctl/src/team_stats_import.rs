//! Offline csapat-statisztika visszatoltes: a research `team_statistics`
//! teljes numerikus blokkja a `fact.match_team_stats` key/value taraba
//! (birtoklas, passzok, vedesek, kapus mutatok, lapok, tizlik) ESPN és FotMob formátumból. Alapbol
//! dry-run; apply-val auditált, forrasonkenti teljes csere. A meccs
//! kizarolag a stabil research source-ref uton kotodik, nincs nev-talalgatas.

use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use chrono::{DateTime, Datelike, NaiveDate, Utc};
use football_ingest::research_insight::team_stats_rows;
use serde_json::Value;
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Default)]
pub struct TeamStatsReport {
    pub files: usize,
    pub matches: usize,
    pub rows: usize,
    pub written: usize,
    pub skipped: Vec<String>,
    pub applied: bool,
}

/// A research detail fájlok kiválasztása: ESPN, FotMob, LiveScore és Forebet
/// egyaránt hordozhat `team_statistics` blokkot (ESPN `home`/`away`,
/// FotMob/LiveScore/Forebet `groups` formátumban).
fn is_detail_file(name: &str) -> bool {
    Path::new(name).extension().and_then(|e| e.to_str()) == Some("json")
        && (name.contains("_espn")
            || name.contains("_fm")
            || name.contains("_ls")
            || name.contains("_fb"))
}

fn day_dir(api_root: &Path, date: NaiveDate) -> PathBuf {
    api_root
        .join("matches")
        .join(format!("{:04}", date.year()))
        .join(format!("{:02}", date.month()))
        .join(format!("{:02}", date.day()))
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
) -> Result<TeamStatsReport> {
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='research'")
        .fetch_one(pool)
        .await
        .context("research forras hianyzik")?;
    let mut report = TeamStatsReport {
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
                    .is_some_and(is_detail_file)
            })
            .collect();
        files.sort();
        let mut tx = if apply {
            Some(pool.begin().await.context("napi tranzakció indítása")?)
        } else {
            None
        };
        for path in files {
            let bytes = std::fs::read(&path)
                .with_context(|| format!("detail olvasasa: {}", path.display()))?;
            let doc: Value = serde_json::from_slice(&bytes)
                .with_context(|| format!("{} JSON", path.display()))?;
            report.files += 1;
            let Some(uid) = doc.get("id").and_then(Value::as_str) else {
                report.skipped.push(format!("{}: nincs id", path.display()));
                continue;
            };
            let rows = team_stats_rows(&doc);
            if rows.is_empty() {
                report.skipped.push(format!("{uid}: nincs team_statistics"));
                continue;
            }
            let match_id: Option<Uuid> = sqlx::query_scalar(
                "SELECT entity_id FROM identity.source_entity_ref
                  WHERE source_id=$1 AND entity_kind='match' AND source_entity_id=$2 LIMIT 1",
            )
            .bind(source_id)
            .bind(uid)
            .fetch_optional(pool)
            .await?;
            let Some(match_id) = match_id else {
                report
                    .skipped
                    .push(format!("{uid}: nincs kanonikus meccs-ref"));
                continue;
            };
            let captured_at = captured_at(&doc, &path);
            report.matches += 1;
            report.rows += rows.len();
            if let Some(tx) = tx.as_mut() {
                sqlx::query("DELETE FROM fact.match_team_stats WHERE match_id=$1 AND source_id=$2")
                    .bind(match_id)
                    .bind(source_id)
                    .execute(&mut **tx)
                    .await?;
                let mut sides: Vec<&str> = Vec::with_capacity(rows.len());
                let mut stat_keys: Vec<&str> = Vec::with_capacity(rows.len());
                let mut values: Vec<f64> = Vec::with_capacity(rows.len());
                for (side, stat_key, value) in &rows {
                    if !value.is_finite() {
                        continue;
                    }
                    sides.push(side);
                    stat_keys.push(stat_key);
                    values.push(*value);
                }
                if !values.is_empty() {
                    sqlx::query(
                        "INSERT INTO fact.match_team_stats
                         (match_id, source_id, captured_at, side, period, stat_key, value)
                         SELECT $1, $2, $3, r.side, 'all', r.stat_key, r.value
                           FROM UNNEST($4::text[], $5::text[], $6::float8[])
                                AS r(side, stat_key, value)
                         ON CONFLICT (match_id, source_id, side, period, stat_key)
                         DO UPDATE SET captured_at = EXCLUDED.captured_at, value = EXCLUDED.value",
                    )
                    .bind(match_id)
                    .bind(source_id)
                    .bind(captured_at)
                    .bind(&sides)
                    .bind(&stat_keys)
                    .bind(&values)
                    .execute(&mut **tx)
                    .await?;
                }
                sqlx::query(
                    "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
                     VALUES ($1,'cli','team_stats_import','match',$2,$3)",
                )
                .bind(Uuid::now_v7())
                .bind(match_id)
                .bind(serde_json::json!({
                    "reason": "research team_statistics -> fact.match_team_stats",
                    "source_ref": uid,
                    "file": path.file_name().and_then(|n| n.to_str()),
                    "rows": rows.len(),
                    "captured_at": captured_at.to_rfc3339(),
                }))
                .execute(&mut **tx)
                .await?;
                report.written += 1;
            }
        }
        if let Some(tx) = tx {
            tx.commit().await.context("napi tranzakció commit")?;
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
    use super::is_detail_file;

    #[test]
    fn detail_file_filter_accepts_espn_fm_livescore_and_forebet() {
        assert!(is_detail_file(
            "2026-12-21_imisli-fk-vs-sabah-fk_ls1852946.json"
        ));
        assert!(is_detail_file(
            "2026-12-21_al-jeel-vs-al-bukiryah_fb2567849.json"
        ));
        assert!(is_detail_file(
            "2026-12-19_ac-milan-vs-como-1907_espn401932578.json"
        ));
        assert!(is_detail_file(
            "2026-12-19_ac-milan-vs-como-1907_fm888452.json"
        ));
        assert!(!is_detail_file("2026-12-21_summary.json"));
        assert!(!is_detail_file(
            "2026-12-21_imisli-fk-vs-sabah-fk_ls1852946.json.bak"
        ));
    }
}
