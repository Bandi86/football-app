//! Napi integritás-riport (S25): egyetlen, read-only pillanatkép azokról
//! a mutatókról, amelyek a napi ingest után ellenőrzendők. A CLI ezt
//! `footballctl integrity` néven teszi elérhetővé; a parancs nem ír.

use anyhow::{Context, Result};
use chrono::NaiveDate;
use serde::{Deserialize, Serialize};
use sqlx::PgPool;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct IntegrityReport {
    /// Ugyanaz a verseny+szezon+csapat-pár+pontos kickoff több sorban.
    pub duplicate_kickoff_groups: i64,
    /// Ugyanaz a verseny+szezon+csapat-pár+UTC-nap több sorban.
    pub duplicate_fixture_groups: i64,
    /// S215/S229: ugyanaz a KANONIKUS csapatpár ugyanazon UTC-napon több,
    /// külön verseny alatt. Az S215 a `date_only` placeholder párokat
    /// mérte; az S229 kiterjeszti a két `exact` sorra is (pl. Coupe de
    /// France FR + XX, Prva Liga + 1st League) — egy klub egy napon legfeljebb
    /// egy meccset játszhat. ID-alapú (nem név-fuzzy), ezért pl. az azonos
    /// nevű férfi/női csapat nem kerül bele. Kemény hiba mindkét eset.
    pub unresolved_duplicate_fixture_groups: i64,
    /// S215: lejárt kezdésű, még `scheduled` státuszú meccs eredmény nélkül.
    /// Forráshiány jelzése: nem írunk eredményt, csak jelezzük a hiányt.
    pub stale_scheduled_without_result: i64,
    /// Lezárt státuszú meccs, de nincs `core.match_result` sor. Csak azok a
    /// státuszok számítanak, amelyeknél a domain eredményt vár
    /// (`MatchStatus::requires_result()` = `finished`, `awarded`). Az
    /// `abandoned`/`canceled`/`postponed` terminális, de eredmény nélkül is
    /// teljes állapot, ezért nem adathiány (S230).
    pub missing_finished_result: i64,
    /// Ugyanaz a csapatpár pontosan ugyanabban a kickoff-pillanatban több
    /// sorban — verseny-entitástól függetlenül. Egy klub nem játszhat két
    /// meccset ugyanabban a percben, ezért ez review-jelzés (cross-competition
    /// duplikátum, amit a versenyre szűkítő kulcsok nem látnak).
    pub same_pair_same_instant_groups: i64,
    /// Ugyanaz a csapatpár ugyanazon az UTC-napon több sorban — akkor is, ha a
    /// két forrás eltérő csapat-entitást használt (cross-source névváltozat),
    /// ezért a `duplicate_fixture_groups` id-alapú kulcsa nem látja. Egy klub
    /// egy napon legfeljebb egyszer játszhat, ezért ez review-jelzés.
    pub same_pair_same_day_groups: i64,
    /// Provenance sor, amelyhez nincs kanonikus meccs.
    pub orphan_provenance: i64,
    /// Aktív forrás-ref olyan entitásra, amelyet összevontak.
    pub active_refs_to_merged: i64,
    /// Aktív match-ref olyan meccsre, amely nem létezik (törölt vagy sosem
    /// létrejött sor). A merge törlése ezt zárja le; ha mégis >0, lógó híd van.
    pub active_match_refs_without_match: i64,
    /// Függő identitás-review (blokkolhatja az új megfigyeléseket).
    pub pending_reviews: i64,
    /// Withheld publish gate ( valódi adathiány vagy konfliktus).
    pub withheld_gates: i64,
    /// Failed job a vizsgált időablakban.
    pub failed_jobs: i64,
    /// Nyitott breaker.
    pub open_breakers: i64,
}

impl IntegrityReport {
    /// A kemény integritási hibák: duplikátum, árva bizonyíték, összevont
    /// entitásra mutató aktív ref, illetve meccs nélküli aktív match-ref.
    /// Ezek >0 esetén a napi riport FAIL.
    pub fn has_hard_failures(&self) -> bool {
        self.duplicate_kickoff_groups > 0
            || self.duplicate_fixture_groups > 0
            || self.unresolved_duplicate_fixture_groups > 0
            || self.orphan_provenance > 0
            || self.active_refs_to_merged > 0
            || self.active_match_refs_without_match > 0
    }

    /// Adathiány: a forrás nem zárt le lejárt meccseket. Jelzés, nem kemény
    /// integritási hiba — eredményt nem találunk ki.
    pub fn has_data_gaps(&self) -> bool {
        self.stale_scheduled_without_result > 0 || self.missing_finished_result > 0
    }
}

/// Aktív match-ref, amely nem létező meccsre mutat. Ugyanezt a kódot hívja a
/// teljes riport (`active_match_refs_without_match` mutató) és a célzott
/// `footballctl integrity-check match-refs` parancs, hogy a napi kapu ne
/// másolt SQL-t futtasson.
pub async fn active_match_refs_without_match(pool: &PgPool) -> Result<i64> {
    sqlx::query_scalar(
        "SELECT count(*) FROM identity.source_entity_ref r
          WHERE r.entity_kind='match'
            AND r.status='active'
            AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.id=r.entity_id)",
    )
    .fetch_one(pool)
    .await
    .context("meccs nélküli aktív match-refek számlálása")
}

/// Read-only integritás-pillanatkép. A dátum-szűrés csak a duplikátum-
/// csoportokra és a failed job-okra vonatkozik; a többi mutató teljes DB-re
/// szól (a review- és gate-állomány nem dátumhoz kötött).
pub async fn report(
    pool: &PgPool,
    from: Option<NaiveDate>,
    to: Option<NaiveDate>,
) -> Result<IntegrityReport> {
    report_with_same_day(pool, from, to, true).await
}

/// Gyors riport az ops státuszhoz: a kemény/adathiány mutatókat és az
/// ops-számlálókat számolja, de a két teljes történeti review-keresést
/// (`same_pair_same_instant_groups`, `same_pair_same_day_groups`) NEM
/// futtatja (0 marad). A kemény verdiktet ez nem érinti, mert az a
/// `has_hard_failures` mezőkből jön, amelyek mind ki vannak számolva.
pub async fn report_fast(
    pool: &PgPool,
    from: Option<NaiveDate>,
    to: Option<NaiveDate>,
) -> Result<IntegrityReport> {
    report_with_same_day(pool, from, to, false).await
}

/// Az /v1/ops/status integritas-blokkjahoz: rovid TTL-u memoria-cache.
/// A teljes integritas-riport draga (16 M provenance sor, duplikatum-csoportok),
/// ezert a statusz-lekerdezes a friss gyorsitotarat adja vissza; lejarat utan
/// a hatterben frissul, a hivo azonnal a regi erteket kapja.
static FAST_CACHE: std::sync::OnceLock<
    std::sync::Mutex<Option<(std::time::Instant, IntegrityReport)>>,
> = std::sync::OnceLock::new();

fn fast_cache() -> &'static std::sync::Mutex<Option<(std::time::Instant, IntegrityReport)>> {
    FAST_CACHE.get_or_init(|| std::sync::Mutex::new(None))
}

/// Az /v1/ops/status integritas-blokkjahoz: memoria + tartos DB cache.
/// A teljes riport draga (16 M provenance sor, teljes tablas duplikatum
/// ellenorzes), ezert a hivas a cache-bol azonnal valaszol; ha a cache
/// lejart, a regi erteket adja vissza es a hatterben frissit.
pub async fn report_fast_cached(pool: &PgPool) -> Result<IntegrityReport> {
    use std::time::{Duration, Instant};
    const TTL: Duration = Duration::from_secs(3600);
    {
        let guard = fast_cache().lock().unwrap_or_else(|e| e.into_inner());
        if let Some((at, report)) = guard.as_ref() {
            if at.elapsed() < TTL {
                return Ok(report.clone());
            }
            let stale = report.clone();
            drop(guard);
            spawn_refresh(pool.clone());
            return Ok(stale);
        }
    }
    if let Ok(Some((computed_at, report))) = load_persistent_cache(pool).await {
        let age = (chrono::Utc::now() - computed_at)
            .to_std()
            .unwrap_or(Duration::ZERO);
        {
            let mut guard = fast_cache().lock().unwrap_or_else(|e| e.into_inner());
            *guard = Some((Instant::now(), report.clone()));
        }
        if age >= TTL {
            spawn_refresh(pool.clone());
        }
        return Ok(report);
    }
    let report = report_fast(pool, None, None).await?;
    let _ = store_persistent_cache(pool, &report).await;
    let mut guard = fast_cache().lock().unwrap_or_else(|e| e.into_inner());
    *guard = Some((Instant::now(), report.clone()));
    Ok(report)
}

fn spawn_refresh(pool: PgPool) {
    tokio::spawn(async move {
        let Ok(report) = report_fast(&pool, None, None).await else {
            return;
        };
        let _ = store_persistent_cache(&pool, &report).await;
        let mut guard = fast_cache().lock().unwrap_or_else(|e| e.into_inner());
        *guard = Some((std::time::Instant::now(), report));
    });
}

async fn load_persistent_cache(
    pool: &PgPool,
) -> Result<Option<(chrono::DateTime<chrono::Utc>, IntegrityReport)>> {
    let row: Option<(serde_json::Value, chrono::DateTime<chrono::Utc>)> =
        sqlx::query_as("SELECT report, computed_at FROM ops.integrity_cache WHERE id = 1")
            .fetch_optional(pool)
            .await
            .context("integritas cache olvasasa")?;
    let Some((json, computed_at)) = row else {
        return Ok(None);
    };
    let report: IntegrityReport =
        serde_json::from_value(json).context("integritas cache dekodolasa")?;
    Ok(Some((computed_at, report)))
}

async fn store_persistent_cache(pool: &PgPool, report: &IntegrityReport) -> Result<()> {
    let json = serde_json::to_value(report).context("integritas cache szerializalasa")?;
    sqlx::query(
        "INSERT INTO ops.integrity_cache (id, report, computed_at)
         VALUES (1, $1, now())
         ON CONFLICT (id) DO UPDATE SET report = EXCLUDED.report, computed_at = now()",
    )
    .bind(json)
    .execute(pool)
    .await
    .context("integritas cache mentese")?;
    Ok(())
}

async fn report_with_same_day(
    pool: &PgPool,
    from: Option<NaiveDate>,
    to: Option<NaiveDate>,
    include_same_day: bool,
) -> Result<IntegrityReport> {
    // A független lekérdezések párhuzamosan futnak: az ops státusz így a
    // leglassabb (orphan provenance) lekérdezés idejéig tart, nem a sum-ig.
    let dup_kickoff_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM (
                SELECT 1 FROM core.match
                 WHERE status <> 'canceled'
                  AND ($1::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                   AND ($2::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                 GROUP BY competition_id, season_id,
                          LEAST(home_team_id, away_team_id),
                          GREATEST(home_team_id, away_team_id), kickoff_at
                HAVING count(*) > 1
             ) x",
        )
        .bind(from)
        .bind(to)
        .fetch_one(pool)
        .await
        .context("pontos kickoff duplikátumok számlálása")
    };
    let dup_fixture_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM (
                SELECT 1 FROM core.match
                 WHERE status <> 'canceled'
                  AND ($1::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                   AND ($2::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                 GROUP BY competition_id, season_id,
                          LEAST(home_team_id, away_team_id),
                          GREATEST(home_team_id, away_team_id), (kickoff_at AT TIME ZONE 'UTC')::date
                HAVING count(*) > 1
             ) x",
        )
        .bind(from)
        .bind(to)
        .fetch_one(pool)
        .await
        .context("fixture duplikátumok számlálása")
    };
    let unresolved_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM (
                 SELECT 1 FROM core.match
                  WHERE status <> 'canceled'
                    AND ($1::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                    AND ($2::date IS NULL OR (kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                  GROUP BY LEAST(home_team_id, away_team_id),
                           GREATEST(home_team_id, away_team_id), (kickoff_at AT TIME ZONE 'UTC')::date
                 HAVING count(*) > 1
                    AND count(DISTINCT competition_id) > 1
              ) x",
        )
        .bind(from)
        .bind(to)
        .fetch_one(pool)
        .await
        .context("feloldatlan cross-source duplikátumok számlálása")
    };
    let stale_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM core.match m
              WHERE m.status = 'scheduled'
                AND m.kickoff_at < now() - interval '3 hours'
                AND ($1::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                AND ($2::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
                AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h
                                 WHERE h.match_id = m.id AND h.reason = 'S317_unresolved_result')",
        )
        .bind(from)
        .bind(to)
        .fetch_one(pool)
        .await
        .context("lejárt, eredmény nélküli meccsek számlálása")
    };
    let missing_finished_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM core.match m
              WHERE m.status IN ('finished','awarded')
                AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
                AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h
                                 WHERE h.match_id = m.id AND h.reason = 'S317_unresolved_result')",
        )
        .fetch_one(pool)
        .await
        .context("lezárt, eredmény nélküli meccsek számlálása")
    };
    let orphan_provenance_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM fact.provenance p
              WHERE p.subject_kind='match'
                AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.id=p.subject_id)",
        )
        .fetch_one(pool)
        .await
        .context("árva provenance számlálása")
    };
    let merged_refs_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM identity.source_entity_ref r
              JOIN core.entity e ON e.id=r.entity_id
              WHERE r.status='active' AND e.merged_into_id IS NOT NULL",
        )
        .fetch_one(pool)
        .await
        .context("összevont entitásra mutató aktív refek számlálása")
    };
    let orphan_match_refs_f = async {
        active_match_refs_without_match(pool)
            .await
            .context("meccs nélküli aktív match-refek")
    };
    let pending_f = async {
        sqlx::query_scalar("SELECT count(*) FROM identity.review_queue WHERE status='pending'")
            .fetch_one(pool)
            .await
            .context("függő review-k számlálása")
    };
    let withheld_f = async {
        sqlx::query_scalar("SELECT count(*) FROM ops.publish_gate WHERE state='withheld'")
            .fetch_one(pool)
            .await
            .context("withheld gate-ek számlálása")
    };
    let failed_f = async {
        sqlx::query_scalar(
            "SELECT count(*) FROM ops.job
              WHERE status='failed'
                AND ($1::date IS NULL OR time_window >= $1::text)
                AND ($2::date IS NULL OR time_window <= $2::text)",
        )
        .bind(from.map(|d| d.to_string()))
        .bind(to.map(|d| d.to_string()))
        .fetch_one(pool)
        .await
        .context("failed job-ok számlálása")
    };
    let open_breakers_f = async {
        sqlx::query_scalar("SELECT count(*) FROM ops.breaker_state WHERE state <> 'closed'")
            .fetch_one(pool)
            .await
            .context("nyitott breakerek számlálása")
    };
    let same_instant_f = async {
        if !include_same_day {
            return Ok::<i64, anyhow::Error>(0);
        }
        sqlx::query_scalar(
            "SELECT count(*) FROM (
                SELECT 1
                  FROM core.match m
                  JOIN core.team ht ON ht.id = m.home_team_id
                  JOIN core.entity he ON he.id = ht.entity_id
                  JOIN core.team at ON at.id = m.away_team_id
                  JOIN core.entity ae ON ae.id = at.entity_id
                 WHERE m.status <> 'canceled'
                   AND ($1::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date >= $1)
                   AND ($2::date IS NULL OR (m.kickoff_at AT TIME ZONE 'UTC')::date <= $2)
                 GROUP BY identity.fold_name(he.canonical_name),
                          identity.fold_name(ae.canonical_name),
                          m.kickoff_at
                HAVING count(*) > 1
             ) x",
        )
        .bind(from)
        .bind(to)
        .fetch_one(pool)
        .await
        .context("azonos csapatpár azonos pillanatban duplikátumok számlálása")
    };
    let same_day_f = async {
        if !include_same_day {
            return Ok::<i64, anyhow::Error>(0);
        }
        crate::repositories::dedupe::same_day_pair_group_count(
            pool,
            from.unwrap_or_else(|| {
                chrono::NaiveDate::from_ymd_opt(1900, 1, 1).expect("érvényes alsó dátum")
            }),
            to.unwrap_or_else(|| {
                chrono::NaiveDate::from_ymd_opt(2100, 12, 31).expect("érvényes felső dátum")
            }),
        )
        .await
        .context("azonos csapatpár azonos napon jelzések számlálása")
    };

    // Szandekosan sorban: a 14 parhuzamos, teljes tablat olvaso lekerdezes
    // egyszerre CPU-t es I/O-t telitett (16 s-ra lassitva a tobbi API-hivast).
    // Sorban ~4-6 s, de kozben a tobbi endpoint nem akad meg.
    let dup_kickoff = dup_kickoff_f.await?;
    let dup_fixture = dup_fixture_f.await?;
    let unresolved_duplicates = unresolved_f.await?;
    let stale_scheduled = stale_f.await?;
    let missing_finished = missing_finished_f.await?;
    let orphan_prov = orphan_provenance_f.await?;
    let merged_refs = merged_refs_f.await?;
    let orphan_match_refs = orphan_match_refs_f.await?;
    let pending = pending_f.await?;
    let withheld = withheld_f.await?;
    let failed = failed_f.await?;
    let open_breakers = open_breakers_f.await?;
    let same_pair_same_instant = same_instant_f.await?;
    let same_pair_same_day = same_day_f.await?;

    Ok(IntegrityReport {
        duplicate_kickoff_groups: dup_kickoff,
        duplicate_fixture_groups: dup_fixture,
        unresolved_duplicate_fixture_groups: unresolved_duplicates,
        stale_scheduled_without_result: stale_scheduled,
        missing_finished_result: missing_finished,
        same_pair_same_instant_groups: same_pair_same_instant,
        same_pair_same_day_groups: same_pair_same_day,
        orphan_provenance: orphan_prov,
        active_refs_to_merged: merged_refs,
        active_match_refs_without_match: orphan_match_refs,
        pending_reviews: pending,
        withheld_gates: withheld,
        failed_jobs: failed,
        open_breakers,
    })
}
