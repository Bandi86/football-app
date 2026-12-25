//! Teljes adatrendszer-katalógus és naplózás (2026-12-24).
//!
//! Ország → verseny (liga/bajnokság/kupa) → szezon hierarchia, meccs- és
//! részletes adat-számlálókkal, valamint hibás/hiányos meccsek tételes
//! listája. A számítás a kanonikus táblákból történik, `ops.source` és
//! `fact.*` alapján; nincs automatikus javítás, nincs fuzzy összevonás.
//! A napi eredmény az `ops.data_catalog_log` táblába naplózható.
//!
//! Teljesítmény: a meccs-szintű tények egy tranzakción belüli ideiglenes
//! táblába (`catalog_base`) készülnek el egyszer, az ország/verseny/szezon
//! aggregátumok és a tételes hibalista ebből olvasnak.

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use sqlx::{FromRow, PgPool, Postgres, QueryBuilder, Transaction};
use uuid::Uuid;

#[derive(Debug, Clone, Default)]
pub struct DataCatalogFilter {
    pub country_code: Option<String>,
    pub competition_id: Option<Uuid>,
    pub from: Option<NaiveDate>,
    pub to: Option<NaiveDate>,
    pub limit: i64,
}

impl DataCatalogFilter {
    fn effective_limit(&self) -> i64 {
        if self.limit <= 0 {
            50
        } else {
            self.limit.clamp(1, 5000)
        }
    }
}

#[derive(
    Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize, FromRow, utoipa::ToSchema,
)]
pub struct CatalogCounts {
    pub matches: i64,
    pub finished: i64,
    pub missing_result: i64,
    pub missing_kickoff: i64,
    pub date_only: i64,
    pub stale_scheduled: i64,
    pub withheld: i64,
    pub missing_odds: i64,
    pub missing_stats: i64,
    pub missing_team_stats: i64,
    pub missing_incidents: i64,
    pub duplicate_suspect: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow, utoipa::ToSchema)]
pub struct CountryRow {
    pub id: Uuid,
    pub code: String,
    pub name: String,
    pub competitions: i64,
    pub seasons: i64,
    #[sqlx(flatten)]
    pub counts: CatalogCounts,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow, utoipa::ToSchema)]
pub struct CompetitionRow {
    pub id: Uuid,
    pub country_code: Option<String>,
    pub country_name: Option<String>,
    pub name: String,
    pub gender: Option<String>,
    pub age_group: Option<String>,
    pub branch: Option<String>,
    pub tier: Option<i16>,
    pub priority: Option<i32>,
    pub seasons: i64,
    pub sources: Vec<String>,
    #[sqlx(flatten)]
    pub counts: CatalogCounts,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow, utoipa::ToSchema)]
pub struct SeasonRow {
    pub id: Uuid,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub country_code: Option<String>,
    pub label: String,
    pub sources: Vec<String>,
    #[sqlx(flatten)]
    pub counts: CatalogCounts,
}

#[derive(Debug, Clone, Serialize, Deserialize, utoipa::ToSchema)]
pub struct DataCatalogSnapshot {
    pub as_of: DateTime<Utc>,
    pub totals: CatalogCounts,
    pub countries: Vec<CountryRow>,
    pub competitions: Vec<CompetitionRow>,
    pub seasons: Vec<SeasonRow>,
    pub logged_rows: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize, FromRow, utoipa::ToSchema)]
pub struct MatchIssueRow {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub country_code: Option<String>,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub season_label: Option<String>,
    pub home_name: String,
    pub away_name: String,
    pub status: String,
    pub kickoff_precision: String,
    pub issues: Vec<String>,
}

fn base_counts_sql() -> &'static str {
    r#"count(*)::bigint AS matches,
       count(*) FILTER (WHERE is_finished)::bigint AS finished,
       count(*) FILTER (WHERE missing_result)::bigint AS missing_result,
       count(*) FILTER (WHERE missing_kickoff)::bigint AS missing_kickoff,
       count(*) FILTER (WHERE is_date_only)::bigint AS date_only,
       count(*) FILTER (WHERE stale_scheduled)::bigint AS stale_scheduled,
       count(*) FILTER (WHERE is_withheld)::bigint AS withheld,
       count(*) FILTER (WHERE missing_odds)::bigint AS missing_odds,
       count(*) FILTER (WHERE missing_stats)::bigint AS missing_stats,
       count(*) FILTER (WHERE missing_team_stats)::bigint AS missing_team_stats,
       count(*) FILTER (WHERE missing_incidents)::bigint AS missing_incidents,
       count(*) FILTER (WHERE duplicate_suspect)::bigint AS duplicate_suspect"#
}

/// A meccs-szintű tények előállítása egyszer, ideiglenes táblába. A jelzők
/// definíciója itt egy helyen él, így minden aggregátum és a tételes
/// hibalista ugyanazt jelenti.
async fn build_base_table(
    tx: &mut Transaction<'_, Postgres>,
    filter: &DataCatalogFilter,
) -> Result<()> {
    // A szűrőfeltételek kétszer kerülnek be: egyszer a `dup` CTE-be (csak a
    // szűrt körben keressünk duplikátumot — ország-szűrésnél ez nagyságrenddel
    // kevesebb sor), egyszer a fő lekérdezésbe. Ugyanazok a dátum-határok,
    // így a két hely ugyanazt a halmazt jelenti.
    let from_ts = match filter.from {
        Some(from) => Some(DateTime::<Utc>::from_naive_utc_and_offset(
            from.and_hms_opt(0, 0, 0).context("dátum")?,
            Utc,
        )),
        None => None,
    };
    let to_ts = match filter.to {
        Some(to) => {
            let next = to.succ_opt().unwrap_or(to);
            Some(DateTime::<Utc>::from_naive_utc_and_offset(
                next.and_hms_opt(0, 0, 0).context("dátum")?,
                Utc,
            ))
        }
        None => None,
    };

    let mut qb = QueryBuilder::<Postgres>::new(
        r#"CREATE TEMP TABLE catalog_base ON COMMIT DROP AS
           WITH dup AS (
               SELECT m.competition_id, m.home_team_id, m.away_team_id,
                      (m.kickoff_at AT TIME ZONE 'UTC')::date AS d
                 FROM core.match m
                 JOIN core.competition c ON c.id = m.competition_id
                 LEFT JOIN core.country co ON co.id = c.country_id
                WHERE m.status <> 'canceled' AND NOT m.duplicate_placeholder"#,
    );
    if let Some(code) = &filter.country_code {
        qb.push(" AND co.code = ").push_bind(code.clone());
    }
    if let Some(id) = filter.competition_id {
        qb.push(" AND m.competition_id = ").push_bind(id);
    }
    if let Some(ts) = from_ts {
        qb.push(" AND m.kickoff_at >= ").push_bind(ts);
    }
    if let Some(ts) = to_ts {
        qb.push(" AND m.kickoff_at < ").push_bind(ts);
    }
    qb.push(
        r#" GROUP BY 1,2,3,4 HAVING count(*) > 1
           ),
           res AS (
               SELECT DISTINCT match_id FROM core.match_result
                WHERE home_ft IS NOT NULL AND away_ft IS NOT NULL
           ),
           gates AS (
               SELECT DISTINCT match_id FROM ops.publish_gate WHERE state = 'withheld'
           )
           SELECT m.id AS match_id,
                  m.competition_id,
                  m.season_id,
                  m.kickoff_at,
                  m.status,
                  m.kickoff_precision,
                  co.id AS country_id,
                  co.code AS country_code,
                  co.name AS country_name,
                  c.name AS competition_name,
                  h.gender,
                  h.age_group,
                  h.branch,
                  c.tier,
                  c.priority,
                  s.label AS season_label,
                  h.name AS home_name,
                  a.name AS away_name,
                  (m.status = 'finished') AS is_finished,
                  (m.status = 'finished' AND res.match_id IS NULL) AS missing_result,
                  (m.kickoff_precision = 'date_only' AND m.status = 'scheduled') AS missing_kickoff,
                  (m.kickoff_precision = 'date_only') AS is_date_only,
                  (m.status = 'scheduled' AND m.kickoff_at < now() - interval '48 hours'
                   AND res.match_id IS NULL) AS stale_scheduled,
                  (g.match_id IS NOT NULL) AS is_withheld,
                  (m.status = 'finished' AND NOT EXISTS (
                       SELECT 1 FROM fact.odds_quote q WHERE q.match_id = m.id
                  )) AS missing_odds,
                  (m.status = 'finished' AND NOT EXISTS (
                       SELECT 1 FROM fact.match_stats t WHERE t.match_id = m.id
                  )) AS missing_stats,
                  (m.status = 'finished' AND NOT EXISTS (
                       SELECT 1 FROM fact.match_team_stats t WHERE t.match_id = m.id
                  )) AS missing_team_stats,
                  (m.status = 'finished' AND NOT EXISTS (
                       SELECT 1 FROM fact.match_incidents i WHERE i.match_id = m.id
                  )) AS missing_incidents,
                  (dup.competition_id IS NOT NULL) AS duplicate_suspect
             FROM core.match m
             JOIN core.team h ON h.id = m.home_team_id
             JOIN core.team a ON a.id = m.away_team_id
             JOIN core.competition c ON c.id = m.competition_id
             LEFT JOIN core.country co ON co.id = c.country_id
             LEFT JOIN core.season s ON s.id = m.season_id
             LEFT JOIN res ON res.match_id = m.id
             LEFT JOIN gates g ON g.match_id = m.id
             LEFT JOIN dup ON dup.competition_id = m.competition_id
                           AND dup.home_team_id = m.home_team_id
                           AND dup.away_team_id = m.away_team_id
                           AND dup.d = (m.kickoff_at AT TIME ZONE 'UTC')::date
            WHERE 1=1"#,
    );
    if let Some(code) = &filter.country_code {
        qb.push(" AND co.code = ").push_bind(code.clone());
    }
    if let Some(id) = filter.competition_id {
        qb.push(" AND m.competition_id = ").push_bind(id);
    }
    if let Some(ts) = from_ts {
        qb.push(" AND m.kickoff_at >= ").push_bind(ts);
    }
    if let Some(ts) = to_ts {
        qb.push(" AND m.kickoff_at < ").push_bind(ts);
    }
    qb.build()
        .execute(&mut **tx)
        .await
        .context("katalógus alap tábla")?;
    sqlx::query("CREATE INDEX ON catalog_base (country_id, competition_id, season_id)")
        .execute(&mut **tx)
        .await
        .context("katalógus alap index")?;
    // A forráslista a stabil, aktív match-refekből készül (kicsi és indexelt),
    // nem a 4 GB-os provenance-ből.
    sqlx::query(
        "CREATE TEMP TABLE catalog_sources ON COMMIT DROP AS
         SELECT DISTINCT b.competition_id, b.season_id, src.code
           FROM catalog_base b
           JOIN identity.source_entity_ref r
             ON r.entity_kind = 'match' AND r.entity_id = b.match_id AND r.status = 'active'
           JOIN ops.source src ON src.id = r.source_id",
    )
    .execute(&mut **tx)
    .await
    .context("katalógus forrás tábla")?;
    Ok(())
}

/// Teljes katalógus + hibák/hiányok aggregátuma ország / verseny / szezon
/// bontásban. A `limit` az országokra, versenyekre és szezonokra egyaránt
/// vonatkozik (a meccs-számlálók mindig a teljes szűrt halmazra készülnek).
pub async fn snapshot(
    pool: &PgPool,
    filter: &DataCatalogFilter,
    apply: bool,
) -> Result<DataCatalogSnapshot> {
    let limit = filter.effective_limit();
    let mut tx = pool.begin().await.context("katalógus tranzakció")?;
    build_base_table(&mut tx, filter).await?;

    let totals_sql = format!("SELECT {} FROM catalog_base", base_counts_sql());
    let totals: CatalogCounts = sqlx::query_as(&totals_sql)
        .fetch_one(&mut *tx)
        .await
        .context("katalógus összesítő")?;

    let countries_sql = format!(
        "SELECT country_id AS id, country_code AS code, country_name AS name,
                count(DISTINCT competition_id)::bigint AS competitions,
                count(DISTINCT season_id)::bigint AS seasons, {}
           FROM catalog_base
          WHERE country_id IS NOT NULL
          GROUP BY country_id, country_code, country_name
          ORDER BY matches DESC, code
          LIMIT $1",
        base_counts_sql()
    );
    let countries: Vec<CountryRow> = sqlx::query_as(&countries_sql)
        .bind(limit)
        .fetch_all(&mut *tx)
        .await
        .context("katalógus országok")?;

    // A versenyt csak a verseny-azonosító szerint csoportosítjuk: a hazai
    // csapatok neme/korosztálya/ága a verseny sorát nem törheti szét (különben
    // az ON CONFLICT (nap, verseny) sorok felülírnák egymást). A mezők a
    // csapat-kontextus egyetlen értékét vagy a 'mixed' jelölést kapják.
    let comps_sql = format!(
        "SELECT b.competition_id AS id, min(b.country_code) AS country_code,
                min(b.country_name) AS country_name, min(b.competition_name) AS name,
                CASE WHEN count(DISTINCT b.gender) = 1 THEN min(b.gender) ELSE 'mixed' END AS gender,
                CASE WHEN count(DISTINCT b.age_group) = 1 THEN min(b.age_group) ELSE 'mixed' END AS age_group,
                CASE WHEN count(DISTINCT b.branch) = 1 THEN min(b.branch) ELSE 'mixed' END AS branch,
                min(b.tier) AS tier, min(b.priority) AS priority,
                count(DISTINCT b.season_id)::bigint AS seasons,
                COALESCE((SELECT ARRAY_AGG(DISTINCT src.code)
                            FROM catalog_sources src
                           WHERE src.competition_id = b.competition_id), '{{}}') AS sources, {}
           FROM catalog_base b
          GROUP BY b.competition_id
          ORDER BY matches DESC, name
          LIMIT $1",
        base_counts_sql()
    );
    let competitions: Vec<CompetitionRow> = sqlx::query_as(&comps_sql)
        .bind(limit)
        .fetch_all(&mut *tx)
        .await
        .context("katalógus versenyek")?;

    let seasons_sql = format!(
        "SELECT b.season_id AS id, b.competition_id, b.competition_name, b.country_code,
                b.season_label AS label,
                COALESCE((SELECT ARRAY_AGG(DISTINCT src.code)
                            FROM catalog_sources src
                           WHERE src.season_id = b.season_id), '{{}}') AS sources, {}
           FROM catalog_base b
          WHERE b.season_id IS NOT NULL
          GROUP BY b.season_id, b.competition_id, b.competition_name, b.country_code, b.season_label
          ORDER BY matches DESC, label
          LIMIT $1",
        base_counts_sql()
    );
    let seasons: Vec<SeasonRow> = sqlx::query_as(&seasons_sql)
        .bind(limit)
        .fetch_all(&mut *tx)
        .await
        .context("katalógus szezonok")?;

    let logged_rows = if apply {
        record_log_tx(&mut tx, &countries, &competitions).await?
    } else {
        0
    };
    tx.commit().await.context("katalógus commit")?;
    Ok(DataCatalogSnapshot {
        as_of: Utc::now(),
        totals,
        countries,
        competitions,
        seasons,
        logged_rows,
    })
}

/// Az ország- és verseny-szintű napi sorok naplózása (`ops.data_catalog_log`),
/// azonos napon idempotens frissítéssel.
async fn record_log_tx(
    tx: &mut Transaction<'_, Postgres>,
    countries: &[CountryRow],
    competitions: &[CompetitionRow],
) -> Result<usize> {
    let mut written = 0usize;
    for row in countries {
        sqlx::query(
            "INSERT INTO ops.data_catalog_log (
                 scope_kind, scope_id, country_code, country_name,
                 competitions, seasons, matches, finished, missing_result, missing_kickoff,
                 date_only, stale_scheduled, withheld, missing_odds, missing_stats,
                 missing_team_stats, missing_incidents, duplicate_suspect, sources
             ) VALUES ('country',$1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,'{}')
             ON CONFLICT (captured_day, scope_kind, scope_id) DO UPDATE SET
                 captured_at = EXCLUDED.captured_at,
                 country_code = EXCLUDED.country_code,
                 country_name = EXCLUDED.country_name,
                 competitions = EXCLUDED.competitions,
                 seasons = EXCLUDED.seasons,
                 matches = EXCLUDED.matches,
                 finished = EXCLUDED.finished,
                 missing_result = EXCLUDED.missing_result,
                 missing_kickoff = EXCLUDED.missing_kickoff,
                 date_only = EXCLUDED.date_only,
                 stale_scheduled = EXCLUDED.stale_scheduled,
                 withheld = EXCLUDED.withheld,
                 missing_odds = EXCLUDED.missing_odds,
                 missing_stats = EXCLUDED.missing_stats,
                 missing_team_stats = EXCLUDED.missing_team_stats,
                 missing_incidents = EXCLUDED.missing_incidents,
                 duplicate_suspect = EXCLUDED.duplicate_suspect",
        )
        .bind(row.id)
        .bind(&row.code)
        .bind(&row.name)
        .bind(row.competitions)
        .bind(row.seasons)
        .bind(row.counts.matches)
        .bind(row.counts.finished)
        .bind(row.counts.missing_result)
        .bind(row.counts.missing_kickoff)
        .bind(row.counts.date_only)
        .bind(row.counts.stale_scheduled)
        .bind(row.counts.withheld)
        .bind(row.counts.missing_odds)
        .bind(row.counts.missing_stats)
        .bind(row.counts.missing_team_stats)
        .bind(row.counts.missing_incidents)
        .bind(row.counts.duplicate_suspect)
        .execute(&mut **tx)
        .await?;
        written += 1;
    }
    for row in competitions {
        sqlx::query(
            "INSERT INTO ops.data_catalog_log (
                 scope_kind, scope_id, country_code, country_name, competition_name,
                 seasons, matches, finished, missing_result, missing_kickoff,
                 date_only, stale_scheduled, withheld, missing_odds, missing_stats,
                 missing_team_stats, missing_incidents, duplicate_suspect, sources
             ) VALUES ('competition',$1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)
             ON CONFLICT (captured_day, scope_kind, scope_id) DO UPDATE SET
                 captured_at = EXCLUDED.captured_at,
                 country_code = EXCLUDED.country_code,
                 country_name = EXCLUDED.country_name,
                 competition_name = EXCLUDED.competition_name,
                 seasons = EXCLUDED.seasons,
                 matches = EXCLUDED.matches,
                 finished = EXCLUDED.finished,
                 missing_result = EXCLUDED.missing_result,
                 missing_kickoff = EXCLUDED.missing_kickoff,
                 date_only = EXCLUDED.date_only,
                 stale_scheduled = EXCLUDED.stale_scheduled,
                 withheld = EXCLUDED.withheld,
                 missing_odds = EXCLUDED.missing_odds,
                 missing_stats = EXCLUDED.missing_stats,
                 missing_team_stats = EXCLUDED.missing_team_stats,
                 missing_incidents = EXCLUDED.missing_incidents,
                 duplicate_suspect = EXCLUDED.duplicate_suspect,
                 sources = EXCLUDED.sources",
        )
        .bind(row.id)
        .bind(&row.country_code)
        .bind(&row.country_name)
        .bind(&row.name)
        .bind(row.seasons)
        .bind(row.counts.matches)
        .bind(row.counts.finished)
        .bind(row.counts.missing_result)
        .bind(row.counts.missing_kickoff)
        .bind(row.counts.date_only)
        .bind(row.counts.stale_scheduled)
        .bind(row.counts.withheld)
        .bind(row.counts.missing_odds)
        .bind(row.counts.missing_stats)
        .bind(row.counts.missing_team_stats)
        .bind(row.counts.missing_incidents)
        .bind(row.counts.duplicate_suspect)
        .bind(&row.sources)
        .execute(&mut **tx)
        .await?;
        written += 1;
    }
    Ok(written)
}

/// Meccs-szintű hibás/hiányos sorok listája (szűrhető országra, versenyre,
/// hibatípusra és dátumra). A `kind` egyetlen hiányjelző neve vagy `all`.
pub async fn issues(
    pool: &PgPool,
    filter: &DataCatalogFilter,
    kind: Option<&str>,
) -> Result<Vec<MatchIssueRow>> {
    let mut tx = pool
        .begin()
        .await
        .context("katalógus hibalista tranzakció")?;
    build_base_table(&mut tx, filter).await?;
    let mut qb = QueryBuilder::<Postgres>::new(
        r#"SELECT match_id, kickoff_at, country_code, competition_id,
                  competition_name, season_label,
                  home_name, away_name, status, kickoff_precision,
                  ARRAY_REMOVE(ARRAY[
                      CASE WHEN missing_result THEN 'missing_result' END,
                      CASE WHEN missing_kickoff THEN 'missing_kickoff' END,
                      CASE WHEN stale_scheduled THEN 'stale_scheduled' END,
                      CASE WHEN is_withheld THEN 'withheld' END,
                      CASE WHEN missing_odds THEN 'missing_odds' END,
                      CASE WHEN missing_stats THEN 'missing_stats' END,
                      CASE WHEN missing_team_stats THEN 'missing_team_stats' END,
                      CASE WHEN missing_incidents THEN 'missing_incidents' END,
                      CASE WHEN duplicate_suspect THEN 'duplicate_suspect' END
                  ], NULL) AS issues
             FROM catalog_base
            WHERE ("#,
    );
    let kind = kind.filter(|k| *k != "all");
    match kind {
        Some("missing_result") => {
            qb.push("missing_result");
        }
        Some("missing_kickoff") => {
            qb.push("missing_kickoff");
        }
        Some("stale_scheduled") => {
            qb.push("stale_scheduled");
        }
        Some("withheld") => {
            qb.push("is_withheld");
        }
        Some("missing_odds") => {
            qb.push("missing_odds");
        }
        Some("missing_stats") => {
            qb.push("missing_stats");
        }
        Some("missing_team_stats") => {
            qb.push("missing_team_stats");
        }
        Some("missing_incidents") => {
            qb.push("missing_incidents");
        }
        Some("duplicate_suspect") => {
            qb.push("duplicate_suspect");
        }
        _ => {
            qb.push(
                "missing_result OR missing_kickoff OR stale_scheduled OR is_withheld
                 OR missing_odds OR missing_stats OR missing_team_stats
                 OR missing_incidents OR duplicate_suspect",
            );
        }
    }
    qb.push(") ORDER BY kickoff_at DESC, match_id LIMIT ")
        .push_bind(filter.effective_limit());
    let rows: Vec<MatchIssueRow> = qb
        .build_query_as()
        .fetch_all(&mut *tx)
        .await
        .context("katalógus hibás meccsek")?;
    tx.commit().await.context("katalógus hibalista commit")?;
    Ok(rows)
}
