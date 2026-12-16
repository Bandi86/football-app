//! Research meccs-dokumentumok determinisztikus kotese a kanonikus meccsekhez.
//!
//! Ket szigoru, exact szabaly (nincs fuzzy nev-egyezes, nincs talalgatas):
//! exact_kickoff_team_names: a research kickoff UTC-idopont (masodpercig) ES
//! a hazi/vendeg csapat neve (ekezet/hosszuko fuggetlen fold) pontosan
//! megegyezik pontosan egy kanonikus meccsével.
//!
//! same_local_date_date_only_team_names: ugyanaz a ket csapat pontosan
//! ugyanazon a helyi (Europe/Budapest) napon, es a kanonikus meccs
//! kickoff_precision = 'date_only' (a research pontos kickoffja ezt
//! pontosítja, de a kanonikus kickoff_at erteket nem modositjuk).
//!
//! Ha barmelyik kulcs tobb kanonikus meccsre illeszkedik, vagy a kanonikus
//! meccsnek mar van masik research refje, a link NEM jon letre (conflict).
//! Alapbol dry-run; apply-val auditált source_entity_ref + ops.audit_event.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use chrono::{DateTime, Datelike, Duration, NaiveDate, Utc};
use chrono_tz::Europe::Budapest;
use football_domain::identity::fold_name;
use serde_json::Value;
use sqlx::{FromRow, PgPool};
use uuid::Uuid;

#[derive(Debug, Default)]
pub struct LinkReport {
    pub files: usize,
    pub eligible: usize,
    pub exact_kickoff: usize,
    pub same_date_date_only: usize,
    pub already_linked: usize,
    pub conflicts: usize,
    pub unmatched: usize,
    pub written: usize,
    pub applied: bool,
    pub samples: Vec<String>,
}

#[derive(Debug, Clone, FromRow)]
struct CanonicalRow {
    id: Uuid,
    kickoff_at: DateTime<Utc>,
    kickoff_precision: String,
    home_name: String,
    away_name: String,
    local_date: String,
}

#[derive(Debug, Clone)]
struct Candidate {
    id: Uuid,
    kickoff_at: DateTime<Utc>,
    precision: String,
}

#[derive(Debug, Clone)]
struct ResearchDoc {
    uid: String,
    kickoff_utc: DateTime<Utc>,
    home_name: String,
    away_name: String,
    home_fold: String,
    away_fold: String,
    file_name: String,
}

fn day_dir(api_root: &Path, date: NaiveDate) -> PathBuf {
    api_root
        .join("matches")
        .join(format!("{:04}", date.year()))
        .join(format!("{:02}", date.month()))
        .join(format!("{:02}", date.day()))
}

fn parse_research_doc(path: &Path) -> Option<ResearchDoc> {
    let bytes = std::fs::read(path).ok()?;
    let doc: Value = serde_json::from_slice(&bytes).ok()?;
    let uid = doc.get("id")?.as_str()?.trim();
    if !uid.starts_with("espn:") {
        return None;
    }
    let ts = doc.get("team_statistics")?;
    let has_stats = ["home", "away"].iter().any(|side| {
        ts.get(*side)
            .and_then(Value::as_array)
            .is_some_and(|items| !items.is_empty())
    });
    if !has_stats {
        return None;
    }
    let m = doc.get("match")?;
    let kickoff_str = m.get("kickoff")?.get("utc")?.as_str()?;
    let kickoff_utc = DateTime::parse_from_rfc3339(kickoff_str)
        .ok()?
        .with_timezone(&Utc);
    let home_name = m.get("teams")?.get("home")?.get("name")?.as_str()?.trim();
    let away_name = m.get("teams")?.get("away")?.get("name")?.as_str()?.trim();
    if home_name.is_empty() || away_name.is_empty() {
        return None;
    }
    Some(ResearchDoc {
        uid: uid.to_string(),
        kickoff_utc,
        home_name: home_name.to_string(),
        away_name: away_name.to_string(),
        home_fold: fold_name(home_name),
        away_fold: fold_name(away_name),
        file_name: path
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or_default()
            .to_string(),
    })
}

pub async fn run(
    pool: &PgPool,
    api_root: &Path,
    from: NaiveDate,
    to: NaiveDate,
    apply: bool,
) -> Result<LinkReport> {
    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code='research'")
        .fetch_one(pool)
        .await
        .context("research forras hianyzik")?;
    let mut report = LinkReport {
        applied: apply,
        ..Default::default()
    };

    // Kanonikus meccsek a dátumablakban (UTC-ben kissé tágítva a naphatárok miatt).
    let from_utc = (from - Duration::days(1))
        .and_hms_opt(0, 0, 0)
        .context("from dátum")?
        .and_utc();
    let to_utc = (to + Duration::days(2))
        .and_hms_opt(0, 0, 0)
        .context("to dátum")?
        .and_utc();
    let canonical = sqlx::query_as::<_, CanonicalRow>(
        "SELECT m.id, m.kickoff_at, m.kickoff_precision,
                home.name AS home_name, away.name AS away_name,
                to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest', 'YYYY-MM-DD') AS local_date
           FROM core.match m
           JOIN core.team home ON home.id = m.home_team_id
           JOIN core.team away ON away.id = m.away_team_id
          WHERE m.kickoff_at >= $1 AND m.kickoff_at < $2",
    )
    .bind(from_utc)
    .bind(to_utc)
    .fetch_all(pool)
    .await
    .context("kanonikus meccsek lekérése")?;

    let mut exact_map: HashMap<(i64, String, String), Vec<Candidate>> = HashMap::new();
    let mut date_map: HashMap<(String, String, String), Vec<Candidate>> = HashMap::new();
    for row in canonical {
        let home_fold = fold_name(&row.home_name);
        let away_fold = fold_name(&row.away_name);
        let cand = Candidate {
            id: row.id,
            kickoff_at: row.kickoff_at,
            precision: row.kickoff_precision,
        };
        exact_map
            .entry((
                row.kickoff_at.timestamp(),
                home_fold.clone(),
                away_fold.clone(),
            ))
            .or_default()
            .push(cand.clone());
        date_map
            .entry((row.local_date, home_fold, away_fold))
            .or_default()
            .push(cand);
    }

    // Meglevo research refek: uid -> kanonikus id, es kanonikus id -> van-e mar ref.
    let existing: Vec<(String, Uuid)> = sqlx::query_as(
        "SELECT r.source_entity_id, r.entity_id
           FROM identity.source_entity_ref r
           JOIN ops.source s ON s.id = r.source_id
          WHERE s.code = 'research' AND r.entity_kind = 'match'",
    )
    .fetch_all(pool)
    .await
    .context("meglevo research refek lekérése")?;
    let mut refs_by_uid: HashMap<String, Uuid> = HashMap::new();
    let mut linked_matches: HashSet<Uuid> = HashSet::new();
    for (uid, entity_id) in existing {
        linked_matches.insert(entity_id);
        refs_by_uid.insert(uid, entity_id);
    }

    let mut tx = if apply {
        Some(pool.begin().await.context("tranzakció indítása")?)
    } else {
        None
    };

    let mut date = from;
    loop {
        let dir = day_dir(api_root, date);
        let mut files: Vec<PathBuf> = std::fs::read_dir(&dir)
            .into_iter()
            .flatten()
            .filter_map(|entry| entry.ok().map(|e| e.path()))
            .filter(|p| {
                p.extension().and_then(|e| e.to_str()) == Some("json")
                    && p.file_name()
                        .and_then(|n| n.to_str())
                        .is_some_and(|n| n.contains("_espn"))
            })
            .collect();
        files.sort();
        for path in files {
            report.files += 1;
            let Some(doc) = parse_research_doc(&path) else {
                continue;
            };
            report.eligible += 1;
            if refs_by_uid.contains_key(&doc.uid) {
                report.already_linked += 1;
                continue;
            }
            let local_date = doc
                .kickoff_utc
                .with_timezone(&Budapest)
                .date_naive()
                .format("%Y-%m-%d")
                .to_string();
            let exact = exact_map.get(&(
                doc.kickoff_utc.timestamp(),
                doc.home_fold.clone(),
                doc.away_fold.clone(),
            ));
            let (candidate, rule) = match exact {
                Some(cands) if cands.len() == 1 => (&cands[0], "exact_kickoff_team_names"),
                Some(_) => {
                    report.conflicts += 1;
                    if report.samples.len() < 10 {
                        report.samples.push(format!(
                            "{}: tobb exact kanonikus jelolt ({})",
                            doc.uid, doc.file_name
                        ));
                    }
                    continue;
                }
                None => {
                    let date_cands = date_map.get(&(
                        local_date.clone(),
                        doc.home_fold.clone(),
                        doc.away_fold.clone(),
                    ));
                    let filtered: Vec<&Candidate> = date_cands
                        .map(|cands| {
                            cands
                                .iter()
                                .filter(|c| c.precision == "date_only")
                                .collect()
                        })
                        .unwrap_or_default();
                    if filtered.len() == 1 {
                        (filtered[0], "same_local_date_date_only_team_names")
                    } else if filtered.len() > 1 {
                        report.conflicts += 1;
                        if report.samples.len() < 10 {
                            report.samples.push(format!(
                                "{}: tobb date_only jelolt ugyanazon a napon ({})",
                                doc.uid, doc.file_name
                            ));
                        }
                        continue;
                    } else {
                        report.unmatched += 1;
                        continue;
                    }
                }
            };
            if linked_matches.contains(&candidate.id) {
                report.conflicts += 1;
                if report.samples.len() < 10 {
                    report.samples.push(format!(
                        "{}: a kanonikus meccsnek ({}) mar van research refje",
                        doc.uid, candidate.id
                    ));
                }
                continue;
            }
            match rule {
                "exact_kickoff_team_names" => report.exact_kickoff += 1,
                _ => report.same_date_date_only += 1,
            }
            if let Some(tx) = tx.as_mut() {
                sqlx::query(
                    "INSERT INTO identity.source_entity_ref
                     (id, source_id, entity_kind, source_entity_id, entity_id, method,
                      confidence, status, reviewed_by)
                     VALUES ($1,$2,'match',$3,$4,'exact_external_id',1.0,'active','research-match-link')",
                )
                .bind(Uuid::now_v7())
                .bind(source_id)
                .bind(&doc.uid)
                .bind(candidate.id)
                .execute(&mut **tx)
                .await
                .context("source_entity_ref beszúrása")?;
                sqlx::query(
                    "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
                     VALUES ($1,'cli','research_match_link','match',$2,$3)",
                )
                .bind(Uuid::now_v7())
                .bind(candidate.id)
                .bind(serde_json::json!({
                    "rule": rule,
                    "source_ref": doc.uid,
                    "file": doc.file_name,
                    "research_kickoff_utc": doc.kickoff_utc.to_rfc3339(),
                    "canonical_kickoff_utc": candidate.kickoff_at.to_rfc3339(),
                    "canonical_kickoff_precision": candidate.precision,
                    "home": doc.home_name,
                    "away": doc.away_name,
                }))
                .execute(&mut **tx)
                .await
                .context("audit_event beszúrása")?;
                report.written += 1;
            }
            refs_by_uid.insert(doc.uid.clone(), candidate.id);
            linked_matches.insert(candidate.id);
        }
        if date == to {
            break;
        }
        let Some(next) = date.succ_opt() else { break };
        date = next;
    }

    if let Some(tx) = tx {
        tx.commit().await.context("tranzakció commit")?;
    }
    Ok(report)
}
