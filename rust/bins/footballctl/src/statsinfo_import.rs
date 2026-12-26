//! statsinfo enrichment import: statsinfo passt a MÁR LÉTEZŐ kanonikus
//! meccsekhez, és `fact.match_stats` / `fact.match_team_stats` sorokat ír.
//!
//! Nem hoz létre kanonikus entitást (meccset, csapatot, versenyt): a link
//! fail-closed, csak pontosan egy kanonikus meccsre. Alapból dry-run;
//! `--apply`-val ír, `ops.audit_event`-tel.
//!
//! A névfeloldás: `identity.fold_name(név)` → `identity.alias` (reviewed)
//! és `core.team.name` (fold) → nem- és ország-kontextus szűrés → pontosan
//! 1 csapat-entitás. Többes/0 → kihagyás (nincs fuzzy).

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::time::Duration;

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use football_domain::identity::fold_name;
use football_ingest::fetch::{FetchLimits, FetchRequest, Fetcher};
use football_ingest::http::RustHttpFetcher;
use football_ingest::statsinfo::{self, CanonicalStats, FeedDoc, GameDoc, SOURCE_SLUG};
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Default)]
pub struct ImportReport {
    pub days: usize,
    pub feed_games: usize,
    pub finished: usize,
    pub game_docs: usize,
    pub linked: usize,
    pub no_team: Vec<String>,
    pub no_match: Vec<String>,
    pub written_stats: usize,
    pub written_rows: usize,
    pub written_incidents: usize,
    pub written_lineups: usize,
    /// Hány meccs linkelődött opponent-anchor úton (a szigorú névfeloldás
    /// kimaradt, de a kickoff + az egyik név egyezett).
    pub anchored: usize,
    /// Hány játékos-statisztika sort írtunk a `pstats` bizonyított oszlopaiból.
    pub written_player_stats: usize,
    pub applied: bool,
}

/// Letöltés egyszerű HTTP-vel (a CDN néha 502-t ad: retry).
async fn fetch_bytes(fetcher: &RustHttpFetcher, url: &str) -> Result<Vec<u8>> {
    let mut last_err: Option<String> = None;
    for attempt in 0..4 {
        let req = FetchRequest {
            url: url.to_string(),
            request_key: url.to_string(),
            endpoint_key: "statsinfo".to_string(),
            ready_marker: None,
            bearer_token: None,
        };
        let limits = FetchLimits {
            max_bytes: 8 * 1024 * 1024,
            timeout: Duration::from_secs(30),
        };
        match fetcher.fetch(&req, &limits).await {
            Ok(raw) if raw.http_status == 200 => return Ok(raw.bytes),
            Ok(raw) => last_err = Some(format!("HTTP {}", raw.http_status)),
            Err(err) => last_err = Some(err.to_string()),
        }
        tokio::time::sleep(Duration::from_millis(500 * (1u64 << attempt))).await;
    }
    anyhow::bail!(
        "statsinfo letöltés sikertelen: {url} ({})",
        last_err.unwrap_or_else(|| "ismeretlen hiba".into())
    )
}

fn cache_path(root: &Path, date: NaiveDate, name: &str) -> PathBuf {
    root.join(format!("{:04}", date.format("%Y")))
        .join(format!("{}", date.format("%m")))
        .join(format!("{}", date.format("%d")))
        .join(name)
}

async fn read_or_fetch(
    root: &Path,
    date: NaiveDate,
    name: &str,
    url: &str,
    fetcher: &RustHttpFetcher,
    force_refresh: bool,
) -> Result<Vec<u8>> {
    let path = cache_path(root, date, name);
    if !force_refresh && path.is_file() {
        return std::fs::read(&path).with_context(|| format!("cache olvasás: {}", path.display()));
    }
    let bytes = fetch_bytes(fetcher, url).await?;
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    std::fs::write(&path, &bytes).with_context(|| format!("cache írás: {}", path.display()))?;
    Ok(bytes)
}

/// Egy név → pontosan 1 kanonikus csapat (fail-closed).
///
/// Az ország-kontextus kötelező szűrő, ha több jelölt van: az „Everton”
/// névhez tartozik egy chilei csapat is, a név önmagában nem elég.
async fn resolve_team(
    pool: &PgPool,
    feed_name: &str,
    gender: &str,
    country_code: Option<&str>,
) -> Result<Option<Uuid>> {
    let folded = fold_name(feed_name);
    if folded.is_empty() {
        return Ok(None);
    }
    // alias + kanonikus név együtt (a csapat neve önmaga is kulcs).
    // A már merge-elt entitásokat ki kell hagyni: a core.team sora megmarad
    // merged_into_id jelöléssel, és a túlélő is jelölt — különben minden
    // ilyen név 2 jelöltet adna és a link csendben kimaradna.
    let rows: Vec<(Uuid, String, String)> = sqlx::query_as(
        "SELECT a.entity_id, coalesce(a.gender,''), coalesce(a.country_code,'')
           FROM identity.alias a
           JOIN core.entity ae ON ae.id = a.entity_id AND ae.merged_into_id IS NULL
          WHERE a.status='reviewed' AND identity.fold_name(a.alias)=$1
         UNION
         SELECT t.entity_id, coalesce(t.gender,''), coalesce(c.code,'')
           FROM core.team t
           JOIN core.entity te ON te.id = t.entity_id AND te.merged_into_id IS NULL
           LEFT JOIN core.country c ON c.id=t.country_id
          WHERE identity.fold_name(t.name)=$1",
    )
    .bind(&folded)
    .fetch_all(pool)
    .await
    .context("csapatnév-jelöltek lekérése")?;

    let mut entities: HashSet<Uuid> = rows
        .iter()
        .filter(|(_, g, _)| g.is_empty() || g == gender)
        .map(|(id, _, _)| *id)
        .collect();
    if entities.len() > 1
        && let Some(cc) = country_code.map(str::trim).filter(|s| !s.is_empty())
    {
        let wanted = football_domain::identity::canonical_country_code(cc);
        let base = wanted.split('-').next().unwrap_or(&wanted).to_string();
        // Többszintű ország-preferencia: a v2-ben ugyanahhoz a klubnévhez
        // nemzetközi (INT → XX) vagy üres országú alias is tartozhat, ami
        // egy lapos „országegyezés vagy XX” szűrőnél 2 jelöltet hagyna és a
        // link csendben kimaradna. Előbb a pontos ország, aztán a GB-alap,
        // csak végül a jelöletlen/XX.
        for tier in [1u8, 2, 3] {
            let filtered: HashSet<Uuid> = rows
                .iter()
                .filter(|(_, g, c)| {
                    (g.is_empty() || g == gender) && {
                        let canon = football_domain::identity::canonical_country_code(c);
                        match tier {
                            1 => canon == wanted,
                            2 => canon == base || canon == "GB",
                            _ => canon.is_empty() || canon == "XX",
                        }
                    }
                })
                .map(|(id, _, _)| *id)
                .collect();
            if !filtered.is_empty() {
                entities = filtered;
                break;
            }
        }
    }
    if entities.len() != 1 {
        // 0 vagy több jelölt: fail-closed (nincs fuzzy)
        return Ok(None);
    }
    let entity_id = *entities.iter().next().unwrap();
    // A tényleges core.team.id (az invariáns S119 óta sérülhet: entity_id != id).
    let team_id: Option<Uuid> =
        sqlx::query_scalar("SELECT id FROM core.team WHERE entity_id=$1 LIMIT 1")
            .bind(entity_id)
            .fetch_optional(pool)
            .await
            .context("core.team.id lekérése")?;
    Ok(team_id)
}

/// A statsinfo `compCountryName` („England”) → v2 országkód.
fn country_code_of_name(name: &str) -> Option<String> {
    let pairs = football_ingest::countries::by_english_name(&name.trim().to_ascii_lowercase())?;
    Some(football_domain::identity::canonical_country_code(pairs.0))
}

/// A nem a csapatnevek jelölőiből (W / Women / női) — a feed nem hoz
/// verseny-nevet, a `game/` `compName`-je viszont megvan.
fn gender_of_names(home: &str, away: &str, comp_name: &str) -> &'static str {
    let female = |s: &str| {
        let s = s.to_ascii_lowercase();
        s.ends_with(" w")
            || s.contains(" women")
            || s.contains(" (w)")
            || s.contains("női")
            || s.contains(" - women")
    };
    if female(home) || female(away) || female(comp_name) {
        "female"
    } else {
        "male"
    }
}

/// A meccs-id keresése a kanonikus meccsek között (exact kickoff + csapatpár).
async fn find_match(
    pool: &PgPool,
    kickoff: DateTime<Utc>,
    home: Uuid,
    away: Uuid,
) -> Result<Option<(Uuid, bool)>> {
    // exact
    let row: Option<(Uuid, bool)> = sqlx::query_as(
        "SELECT m.id, (m.home_team_id = $3)
           FROM core.match m
          WHERE m.kickoff_at = $1
            AND ((m.home_team_id=$2 AND m.away_team_id=$3)
              OR (m.home_team_id=$3 AND m.away_team_id=$2))
          LIMIT 1",
    )
    .bind(kickoff)
    .bind(home)
    .bind(away)
    .fetch_optional(pool)
    .await
    .context("kanonikus meccs keresése (exact)")?;
    if row.is_some() {
        return Ok(row);
    }
    // date_only / ±1 nap (a v2-ben a puttól eltérő kezdés miatt)
    let row: Option<(Uuid, bool)> = sqlx::query_as(
        "SELECT m.id, (m.home_team_id = $3)
           FROM core.match m
          WHERE ((m.home_team_id=$2 AND m.away_team_id=$3)
              OR (m.home_team_id=$3 AND m.away_team_id=$2))
            AND m.kickoff_at BETWEEN $1 - interval '1 day' AND $1 + interval '1 day'
          LIMIT 1",
    )
    .bind(kickoff)
    .bind(home)
    .bind(away)
    .fetch_optional(pool)
    .await
    .context("kanonikus meccs keresése (near)")?;
    Ok(row)
}

/// "Plausible" név-egyezés az anchor második oldalára: pontos fold,
/// token-prefix (bármelyik irány), vagy token-részhalmaz. Az anchor oldal
/// már pontosan egyezik; ez csak a másik oldal bizonyítéka, nem találgatás.
fn plausible_name(a: &str, b: &str) -> bool {
    let fa = fold_name(a);
    let fb = fold_name(b);
    if fa == fb {
        return true;
    }
    let toks = |s: &str| -> Vec<String> {
        s.split(|c: char| !c.is_alphanumeric())
            .filter(|t| !t.is_empty())
            .map(fold_name)
            .filter(|t| !t.is_empty())
            .collect()
    };
    let (ta, tb) = (toks(a), toks(b));
    if ta.is_empty() || tb.is_empty() {
        return false;
    }
    if ta.len() <= tb.len() && tb[..ta.len()] == ta[..] {
        return true;
    }
    if tb.len() <= ta.len() && ta[..tb.len()] == tb[..] {
        return true;
    }
    ta.iter().all(|t| tb.contains(t)) || tb.iter().all(|t| ta.contains(t))
}

/// A névvariánsok másik gyakori esete: az egyik oldal egy megkülönböztető
/// tokent tartalmaz, ami a másikban is ott van („Tersana Cairo” vs „Al
/// Tersana”, „Nouakchott Kings” vs „Nouakchott King's”). Az anchor oldal
/// PONTOS egyezése már bizonyíték; itt csak a másik oldalra kell legalább
/// egy közös, megkülönböztető (>=4 betű, nem generikus) token. A generikus
/// FC/SC/CF/AC/CLUB/… tokenek kizárva, hogy ne linkeljen össze bármit.
fn shares_distinct_token(a: &str, b: &str) -> bool {
    const GENERIC: &[&str] = &[
        "club", "city", "united", "utd", "afc", "the", "team", "sport", "sports",
    ];
    let toks = |s: &str| -> Vec<String> {
        s.split(|c: char| !c.is_alphanumeric())
            .map(fold_name)
            .filter(|t| t.len() >= 4 && !GENERIC.contains(&t.as_str()))
            .collect()
    };
    let (ta, tb) = (toks(a), toks(b));
    !ta.is_empty() && ta.iter().any(|t| tb.contains(t))
}

/// Opponent-anchor linkelés: a statsinfo feed névfeloldása fail-closed és
/// kihagyja a névvariánsokat („Sporting" vs „Sporting CP"). Ha a KICKOFF
/// másodpercre egyezik ÉS az egyik csapatnév fold-egyezős, a pár egyértelmű:
/// a másik nevet csak "plausible" (token-prefix / részhalmaz) szinten kell
/// ellenőrizni. Csak pontosan 1 kanonikus meccs, nem fordított oldal.
async fn find_match_by_anchor(
    pool: &PgPool,
    kickoff: DateTime<Utc>,
    home_name: &str,
    away_name: &str,
    gender: &str,
) -> Result<Option<(Uuid, bool)>> {
    let candidates: Vec<(Uuid, String, String, String, String)> = sqlx::query_as(
        "SELECT m.id, th.name, ta.name, coalesce(th.gender,''), coalesce(ta.gender,'')
           FROM core.match m
           JOIN core.team th ON th.id = m.home_team_id
           JOIN core.team ta ON ta.id = m.away_team_id
          WHERE m.kickoff_at = $1
            AND m.status IN ('finished','awarded')
            AND EXISTS (SELECT 1 FROM core.match_result r
                         WHERE r.match_id = m.id
                           AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL)",
    )
    .bind(kickoff)
    .fetch_all(pool)
    .await
    .context("anchor: kanonikus meccsek a kickoff pillanatban")?;

    let fh = fold_name(home_name);
    let fa = fold_name(away_name);
    let mut consistent = Vec::new();
    let mut swapped = Vec::new();
    for (mid, h, a, hg, ag) in candidates {
        if !hg.is_empty() && hg != gender {
            continue;
        }
        if !ag.is_empty() && ag != gender {
            continue;
        }
        let f_h = fold_name(&h);
        let f_a = fold_name(&a);
        // A forrás hazai oldala = a kanonikus hazai oldal (nem fordított).
        let same_order = (f_h == fh
            && (plausible_name(away_name, &a) || shares_distinct_token(away_name, &a)))
            || (f_a == fa
                && (plausible_name(home_name, &h) || shares_distinct_token(home_name, &h)));
        // Ellenkező orientáció: a forrás hazai oldala a kanonikus vendég.
        let flipped = (f_h == fa
            && (plausible_name(home_name, &h) || shares_distinct_token(home_name, &h)))
            || (f_a == fh
                && (plausible_name(away_name, &a) || shares_distinct_token(away_name, &a)));
        if same_order {
            consistent.push(mid);
        } else if flipped {
            swapped.push(mid);
        }
    }
    if consistent.len() == 1 && swapped.is_empty() {
        return Ok(Some((consistent[0], false)));
    }
    Ok(None)
}

async fn ensure_source(pool: &PgPool, apply: bool) -> Result<Uuid> {
    if let Some(id) = sqlx::query_scalar::<_, Uuid>("SELECT id FROM ops.source WHERE code=$1")
        .bind(SOURCE_SLUG)
        .fetch_optional(pool)
        .await?
    {
        return Ok(id);
    }
    if !apply {
        return Ok(Uuid::nil());
    }
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.source (id, code, display_name, identity_mode)
         VALUES ($1,$2,'statsinfo.co (statisztika-forrás)','fail_closed')
         ON CONFLICT (code) DO NOTHING",
    )
    .bind(id)
    .bind(SOURCE_SLUG)
    .execute(pool)
    .await
    .context("statsinfo forrás létrehozása")?;
    let id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code=$1")
        .bind(SOURCE_SLUG)
        .fetch_one(pool)
        .await?;
    Ok(id)
}

/// Meccs-események írása, CSAK ha a meccsnek még nincs eseménye (bármely
/// forrástól): a `fact.match_incidents` a meccs egyetlen idővonala, a
/// research soraival keverni nem szabad (kettős gólok/kártyák). Vagyis ez a
/// forrás kiegészíti a hiányt, nem versenyzik a research-csel.
async fn write_incidents_if_absent(
    pool: &PgPool,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: DateTime<Utc>,
    game: &GameDoc,
) -> Result<usize> {
    let existing: i64 =
        sqlx::query_scalar("SELECT count(*) FROM fact.match_incidents WHERE match_id=$1")
            .bind(match_id)
            .fetch_one(pool)
            .await?;
    if existing > 0 {
        return Ok(0);
    }
    let events = statsinfo::normalized_events(game);
    if events.is_empty() {
        return Ok(0);
    }
    let mut tx = pool.begin().await?;
    for (index, ev) in events.iter().enumerate() {
        let Ok(incident_no) = i32::try_from(index + 1) else {
            break;
        };
        sqlx::query(
            "INSERT INTO fact.match_incidents
             (match_id, source_id, captured_at, incident_no, side, incident_type,
              minute, detail, player_name, related_player_name,
              player_source_id, related_player_source_id)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(captured_at)
        .bind(incident_no)
        .bind(&ev.side)
        .bind(&ev.incident_type)
        .bind(ev.minute)
        .bind(&ev.detail)
        .bind(&ev.player_name)
        .bind(&ev.related_player_name)
        .bind(&ev.player_source_id)
        .bind(&ev.related_player_source_id)
        .execute(&mut *tx)
        .await
        .with_context(|| format!("match_incidents írás: {match_id} #{incident_no}"))?;
    }
    tx.commit().await?;
    Ok(events.len())
}

/// Felállás írása, CSAK ha a meccsnek még nincs felállása (bármely forrástól).
/// A `lu1/lu2` a kezdőcsapat; a `bn1/bn2` a kispad (a v2 csak `starter`/`sub`
/// szerepet ismer, a kispadot nem tároljuk). A bejött cserék a `sub1/sub2`-ből
/// `sub` szereppel, a csere percét a position mező hordozza, hogy a kliens ne
/// tippeljen.
async fn write_lineups_if_absent(
    pool: &PgPool,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: DateTime<Utc>,
    game: &GameDoc,
) -> Result<usize> {
    let existing: i64 =
        sqlx::query_scalar("SELECT count(*) FROM fact.match_lineups WHERE match_id=$1")
            .bind(match_id)
            .fetch_one(pool)
            .await?;
    if existing > 0 {
        return Ok(0);
    }
    struct LineupRow {
        side: String,
        source_player_id: String,
        role: String,
        position: Option<String>,
        shirt_number: Option<i32>,
    }
    let mut rows: Vec<LineupRow> = Vec::new();
    for (side, list) in [("home", &game.lu1), ("away", &game.lu2)] {
        for p in list {
            let pid = p.pl_id.map(|v| v.to_string());
            let Some(pid) = pid else { continue };
            rows.push(LineupRow {
                side: side.to_string(),
                source_player_id: pid,
                role: "starter".to_string(),
                position: p.pos.clone().filter(|s| !s.is_empty()),
                shirt_number: p.num.as_deref().and_then(|s| s.parse::<i32>().ok()),
            });
        }
    }
    for (side, list) in [("home", &game.sub1), ("away", &game.sub2)] {
        for s in list {
            let pid = s.in_pl_id.map(|v| v.to_string());
            let Some(pid) = pid else { continue };
            // A csere perce az eseményekben van (`Substitution`), nem a
            // felállás-sorban: a `position` mező pozíció, nem percesíti a séma.
            rows.push(LineupRow {
                side: side.to_string(),
                source_player_id: pid,
                role: "sub".to_string(),
                position: None,
                shirt_number: None,
            });
        }
    }
    if rows.is_empty() {
        return Ok(0);
    }
    let mut tx = pool.begin().await?;
    for row in &rows {
        sqlx::query(
            "INSERT INTO fact.match_lineups
             (match_id, source_id, captured_at, side, source_player_id,
              role, position, shirt_number)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
             ON CONFLICT (match_id, source_id, side, source_player_id) DO NOTHING",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(captured_at)
        .bind(&row.side)
        .bind(&row.source_player_id)
        .bind(&row.role)
        .bind(&row.position)
        .bind(row.shirt_number)
        .execute(&mut *tx)
        .await
        .with_context(|| {
            format!(
                "match_lineups írás: {match_id} {}/{}",
                row.side, row.source_player_id
            )
        })?;
    }
    tx.commit().await?;
    Ok(rows.len())
}

async fn write_stats(
    pool: &PgPool,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: DateTime<Utc>,
    stats: &CanonicalStats,
) -> Result<bool> {
    let exists: Option<Uuid> = sqlx::query_scalar(
        "SELECT match_id FROM fact.match_stats WHERE match_id=$1 AND source_id=$2",
    )
    .bind(match_id)
    .bind(source_id)
    .fetch_optional(pool)
    .await?;
    if exists.is_some() {
        return Ok(false); // idempotens: már megvan
    }
    sqlx::query(
        "INSERT INTO fact.match_stats
         (match_id, source_id, captured_at, home_shots, away_shots,
          home_shots_on_target, away_shots_on_target, home_corners, away_corners,
          home_yellow, away_yellow, home_red, away_red, home_fouls, away_fouls,
          home_xg, away_xg)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)
         ON CONFLICT (match_id, source_id) DO NOTHING",
    )
    .bind(match_id)
    .bind(source_id)
    .bind(captured_at)
    .bind(stats.home_shots)
    .bind(stats.away_shots)
    .bind(stats.home_shots_on_target)
    .bind(stats.away_shots_on_target)
    .bind(stats.home_corners)
    .bind(stats.away_corners)
    .bind(stats.home_yellow)
    .bind(stats.away_yellow)
    .bind(stats.home_red)
    .bind(stats.away_red)
    .bind(stats.home_fouls)
    .bind(stats.away_fouls)
    .bind(stats.home_xg)
    .bind(stats.away_xg)
    .execute(pool)
    .await
    .context("fact.match_stats írás")?;
    Ok(true)
}

/// Játékos-statisztika a `pstats` bizonyított oszlopaiból, CSAK ha a meccshez
/// még nincs játékos-statisztika (a research az elsődleges forrás).
///
/// `player_entity_id` szándékosan NULL: a statsinfo `plId` ≠ a v2 `fm:`
/// játékos-azonosító (a `plId` a forrás saját sorszáma, nem örökölhető), és
/// a `resolve_player` új entitást hozna létre a meglévők mellé. Az API a
/// `source_player_id`-t és (ha van) az entitás-nevet adja vissza, tehát a
/// sor így is megjelenik a `match_player_stats` válaszban.
async fn write_player_stats_if_absent(
    pool: &PgPool,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: DateTime<Utc>,
    game: &GameDoc,
) -> Result<usize> {
    let existing: i64 =
        sqlx::query_scalar("SELECT count(*) FROM fact.match_player_stats WHERE match_id=$1")
            .bind(match_id)
            .fetch_one(pool)
            .await?;
    if existing > 0 {
        return Ok(0);
    }
    let rows = game.pstats_rows();
    if rows.is_empty() {
        return Ok(0);
    }
    let mut tx = pool.begin().await?;
    for (pl_id, side, stat_key, value) in &rows {
        sqlx::query(
            "INSERT INTO fact.match_player_stats
             (match_id, source_id, captured_at, source_player_id, side, stat_key, value)
             VALUES ($1,$2,$3,$4,$5,$6,$7)
             ON CONFLICT (match_id, source_id, source_player_id, stat_key)
             DO UPDATE SET captured_at = EXCLUDED.captured_at,
                           side = EXCLUDED.side, value = EXCLUDED.value",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(captured_at)
        .bind(format!("statsinfo:{pl_id}"))
        .bind(side)
        .bind(stat_key)
        .bind(value)
        .execute(&mut *tx)
        .await
        .with_context(|| format!("fact.match_player_stats írás: {pl_id}/{stat_key}"))?;
    }
    tx.commit().await?;
    Ok(rows.len())
}

async fn write_team_stats(
    pool: &PgPool,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: DateTime<Utc>,
    rows: &[(String, String, f64)],
) -> Result<usize> {
    let mut written = 0;
    for (side, key, value) in rows {
        let affected = sqlx::query(
            "INSERT INTO fact.match_team_stats
             (match_id, source_id, captured_at, side, period, stat_key, value)
             VALUES ($1,$2,$3,$4,'all',$5,$6)
             ON CONFLICT (match_id, source_id, side, period, stat_key)
             DO UPDATE SET captured_at = EXCLUDED.captured_at, value = EXCLUDED.value",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(captured_at)
        .bind(side)
        .bind(key)
        .bind(*value)
        .execute(pool)
        .await
        .with_context(|| format!("fact.match_team_stats írás: {side}/{key}"))?;
        written += affected.rows_affected() as usize;
    }
    Ok(written)
}

/// A `--from/--to` napokra fut.
pub async fn run(
    pool: &PgPool,
    data_dir: &Path,
    from: NaiveDate,
    to: NaiveDate,
    apply: bool,
    limit: Option<usize>,
) -> Result<ImportReport> {
    let fetcher = RustHttpFetcher::new("football-app-v2")?;
    let root = data_dir.join("statsinfo");
    let source_id = ensure_source(pool, apply).await?;

    let mut report = ImportReport {
        applied: apply,
        ..Default::default()
    };
    let mut date = from;
    loop {
        report.days += 1;
        let feed_url = format!("{}/feed/1/{date}/?o=dt", statsinfo::BASE);
        // A feed visszamenőleg is változik: a meccs napján a status még „-”
        // (nem fejeződött be), és csak napokkal később lesz „FT”. A lezárt
        // napok feedje ezért NEM tekinthető véglegesnek, ha még van benne
        // nem-finished meccs — olyankor a cache-t is frissíteni kell, különben
        // a nap örökre „0 befejezett” marad (2026-12-21..23 eset).
        let today_utc = Utc::now().date_naive();
        let mut refresh_feed = date >= today_utc;
        if !refresh_feed {
            // Ha a cache-ben lévő feed még nyitott meccset tartalmaz, a forrás
            // még nem végleges → frissítjük (de max 1x naponta, hogy ne égjen
            // a kvóta: a cache mellé egy `.refreshed-<dátum>` jelzőt írunk).
            if let Ok(cached) = std::fs::read(cache_path(&root, date, "feed.json"))
                && let Ok(doc) = FeedDoc::parse(&cached)
                && doc.games().iter().any(|g| {
                    g.status
                        .as_deref()
                        .is_some_and(|s| !statsinfo::is_finished_status(s))
                })
            {
                let stamp = cache_path(&root, date, &format!("feed.refreshed-{}", today_utc));
                refresh_feed = !stamp.is_file();
            }
        }
        let feed_bytes =
            read_or_fetch(&root, date, "feed.json", &feed_url, &fetcher, refresh_feed).await?;
        if refresh_feed && date < today_utc {
            let stamp = cache_path(&root, date, &format!("feed.refreshed-{}", today_utc));
            if let Some(parent) = stamp.parent() {
                let _ = std::fs::create_dir_all(parent);
            }
            let _ = std::fs::write(&stamp, b"");
        }
        let feed = FeedDoc::parse(&feed_bytes).with_context(|| format!("feed parse: {date}"))?;
        let games = feed.games();
        report.feed_games += games.len();

        let mut processed = 0usize;
        for g in games {
            if let Some(max) = limit
                && processed >= max
            {
                break;
            }
            let Some(status) = g.status.as_deref() else {
                continue;
            };
            if !statsinfo::is_finished_status(status) {
                continue;
            }
            if g.side1.is_none() || g.side2.is_none() {
                continue;
            }
            report.finished += 1;
            processed += 1;

            let gid = g.id;
            let game_url = format!("{}/game/1/{gid}/?o=dt", statsinfo::BASE);
            // A befejezett meccs részlete általában már nem változik: a puszta
            // cache elég, így az óránkénti futás nem pazarolja a kvótát.
            // KIVÉTEL: ha a cache-elt game-doc ÜRES (nincs stats/events), az
            // a forrás korábbi hiánya volt (a meccs napján még nem volt adat)
            // — olyankor le kell tölteni újra, különben a nap örökre adat
            // nélkül ragad (2026-12-21..23, 79 üres doc esete).
            let game_name = format!("game-{gid}.json");
            let mut force_game = false;
            if let Ok(cached) = std::fs::read(cache_path(&root, date, &game_name))
                && let Ok(doc) = GameDoc::parse(&cached)
            {
                force_game = doc.stats.is_empty() && doc.events.is_empty();
            }
            let game_bytes =
                match read_or_fetch(&root, date, &game_name, &game_url, &fetcher, force_game).await
                {
                    Ok(bytes) => bytes,
                    Err(err) => {
                        report.no_match.push(format!("{gid}: letöltés: {err}"));
                        continue;
                    }
                };
            let Ok(game) = GameDoc::parse(&game_bytes) else {
                report.no_match.push(format!("{gid}: parse hiba"));
                continue;
            };
            report.game_docs += 1;

            let gender = gender_of_names(
                game.side1.as_deref().unwrap_or(""),
                game.side2.as_deref().unwrap_or(""),
                &game.comp_name,
            );
            let country = country_code_of_name(&game.comp_country_name);

            let Some(home_name) = game.side1.as_deref().or(g.side1.as_deref()) else {
                continue;
            };
            let Some(away_name) = game.side2.as_deref().or(g.side2.as_deref()) else {
                continue;
            };
            let Some(kickoff) = DateTime::<Utc>::from_timestamp_millis(game.date_t as i64) else {
                continue;
            };
            // Elsődleges: szigorú névfeloldás (mindkét csapat pontosan 1
            // kanonikus entitás) + kickoff-egyezés. Ha ez fail-closed módon
            // kimarad (névvariáns: „Sporting" vs „Sporting CP"), másodlagos
            // út az opponent-anchor: a KICKOFF másodpercre egyezik ÉS az
            // egyik név fold-egyezős. Ilyenkor a ref method='opponent_anchor'
            // (a szigorú névfeloldás hiánya látszik a DB-ben).
            let resolved = match (
                resolve_team(pool, home_name, gender, country.as_deref()).await?,
                resolve_team(pool, away_name, gender, country.as_deref()).await?,
            ) {
                (Some(home), Some(away)) if home != away => Some((home, away)),
                _ => None,
            };
            let (match_id, reversed, anchor_only) = if let Some((home, away)) = resolved {
                match find_match(pool, kickoff, home, away).await? {
                    Some((mid, rev)) => (mid, rev, false),
                    // A csapatok feloldódtak, DE a kickoff nem egyezik pontosan
                    // (a forrás késve/elcsúszva közli a kezdést). Ilyenkor sem
                    // dobjuk el: az opponent-anchor (azonos kickoff + egyik név
                    // fold-egyezős) még megtalálhatja ugyanazt a meccset.
                    // 2026-12-26: enélkül 54 név-egyező meccsből csak 31 linkelt.
                    None => match find_match_by_anchor(pool, kickoff, home_name, away_name, gender)
                        .await?
                    {
                        Some((mid, rev)) => (mid, rev, true),
                        None => (Uuid::nil(), false, false),
                    },
                }
            } else {
                match find_match_by_anchor(pool, kickoff, home_name, away_name, gender).await? {
                    Some((mid, rev)) => (mid, rev, true),
                    None => (Uuid::nil(), false, false),
                }
            };
            if match_id == Uuid::nil() {
                report
                    .no_match
                    .push(format!("{home_name} - {away_name} ({kickoff})"));
                continue;
            }
            if reversed {
                // az ilyen meccset nem írjuk: a kanonikus oldalak nem cserélhetők,
                // és a forrás ilyenkor többnyire hibás sorrendet közöl
                report
                    .no_match
                    .push(format!("{home_name} - {away_name}: fordított"));
                continue;
            }
            let mut stats = game.canonical_stats();
            // sárga lap: a stats-ban nincs, számoljuk az events-ből
            let mut home_yellow = 0i32;
            let mut away_yellow = 0i32;
            for ev in &game.events {
                match (ev.kind.as_str(), ev.side) {
                    ("yc", Some(1)) => home_yellow += 1,
                    ("yc", Some(2)) => away_yellow += 1,
                    ("2yc", Some(1)) => home_yellow += 1,
                    ("2yc", Some(2)) => away_yellow += 1,
                    _ => {}
                }
            }
            if stats.home_yellow.is_none() && (home_yellow > 0 || away_yellow > 0) {
                stats.home_yellow = Some(home_yellow);
                stats.away_yellow = Some(away_yellow);
            }
            if stats.home_yellow == Some(0) && home_yellow == 0 && away_yellow == 0 {
                stats.home_yellow = None;
                stats.away_yellow = None;
            }

            if apply {
                if !stats.is_empty() {
                    let inserted =
                        write_stats(pool, match_id, source_id, Utc::now(), &stats).await?;
                    if inserted {
                        report.written_stats += 1;
                    }
                }
                let rows = game.team_stat_rows();
                if !rows.is_empty() {
                    report.written_rows +=
                        write_team_stats(pool, match_id, source_id, Utc::now(), &rows).await?;
                }
                // Fázis 2: események és felállás, de CSAK a hiány pótlására.
                // A v2-ben a research az elsődleges forrás; ahol az már írt
                // idővonalat/felállást, ott a statsinfo nem keveredik bele
                // (kettős gólok/kártyák keletkeznének).
                report.written_incidents +=
                    write_incidents_if_absent(pool, match_id, source_id, Utc::now(), &game).await?;
                report.written_lineups +=
                    write_lineups_if_absent(pool, match_id, source_id, Utc::now(), &game).await?;
                report.written_player_stats +=
                    write_player_stats_if_absent(pool, match_id, source_id, Utc::now(), &game)
                        .await?;
                // a forrás-ref rögzítése (statsinfo:<game_id> → core.match.id).
                // Egy kanonikus meccshez EGY statsinfo ref tartozhat: a forrás
                // néha kétszer listázza ugyanazt a meccset (pl. „Apertura” és
                // „Playoffs” néven, azonos időponttal/eredménnyel). A második
                // lista-sor akkor már meglévő refet talál; ha a game id más,
                // `superseded`-re állítjuk, nem írunk mellé még egy `active`-t.
                let existing_active: Option<String> = sqlx::query_scalar(
                    "SELECT source_entity_id FROM identity.source_entity_ref
                      WHERE source_id=$1 AND entity_kind='match' AND entity_id=$2
                        AND status='active' AND source_entity_id <> $3
                      LIMIT 1",
                )
                .bind(source_id)
                .bind(match_id)
                .bind(format!("statsinfo:{gid}"))
                .fetch_optional(pool)
                .await
                .context("statsinfo aktív ref keresése")?;
                if let Some(other) = existing_active {
                    // A második game-id a forrás duplikált lista-sora: a már
                    // aktív ref marad, ez a sor `superseded`.
                    sqlx::query(
                        "INSERT INTO identity.source_entity_ref
                         (id, source_id, entity_kind, source_entity_id, entity_id, method,
                          confidence, status, reviewed_by)
                         VALUES ($1,$2,'match',$3,$4,'exact_external_id',1.0,'superseded','statsinfo-import')
                         ON CONFLICT (source_id, entity_kind, source_entity_id) DO NOTHING",
                    )
                    .bind(Uuid::now_v7())
                    .bind(source_id)
                    .bind(format!("statsinfo:{gid}"))
                    .bind(match_id)
                    .execute(pool)
                    .await
                    .context("statsinfo superseded ref írás")?;
                    tracing::info!(
                        match_id = %match_id,
                        kept = %other,
                        superseded = %format!("statsinfo:{gid}"),
                        "statsinfo: második game-id ugyanarra a meccsre (forrás-duplikátum lista-sor)"
                    );
                } else {
                    // method: a szigorú névfeloldásúakat 'exact_external_id',
                    // az opponent-anchorosakat 'opponent_anchor' jelöli, hogy
                    // lekérdezéssel visszakereshetők legyenek (és a későbbi
                    // alias-felvétel után átminősíthetők).
                    let method = if anchor_only {
                        "opponent_anchor"
                    } else {
                        "exact_external_id"
                    };
                    sqlx::query(
                        "INSERT INTO identity.source_entity_ref
                         (id, source_id, entity_kind, source_entity_id, entity_id, method,
                          confidence, status, reviewed_by)
                         VALUES ($1,$2,'match',$3,$4,$5,1.0,'active','statsinfo-import')
                         ON CONFLICT (source_id, entity_kind, source_entity_id) DO NOTHING",
                    )
                    .bind(Uuid::now_v7())
                    .bind(source_id)
                    .bind(format!("statsinfo:{gid}"))
                    .bind(match_id)
                    .bind(method)
                    .execute(pool)
                    .await
                    .context("statsinfo source_entity_ref írás")?;
                }
                sqlx::query(
                    "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
                     VALUES ($1,'cli','statsinfo_import','match',$2,$3)",
                )
                .bind(Uuid::now_v7())
                .bind(match_id)
                .bind(serde_json::json!({
                    "game_id": gid,
                    "statsinfo_kickoff": kickoff.to_rfc3339(),
                    "home": home_name,
                    "away": away_name,
                    "has_xg": stats.home_xg.is_some(),
                    "team_stat_rows": rows.len(),
                }))
                .execute(pool)
                .await
                .context("audit_event írás")?;
            }
            if match_id != Uuid::nil() {
                report.linked += 1;
                if anchor_only {
                    report.anchored += 1;
                }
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
    use super::*;

    #[test]
    fn gender_marker_from_names() {
        assert_eq!(gender_of_names("Arsenal", "Chelsea", ""), "male");
        assert_eq!(gender_of_names("Arsenal W", "Chelsea W", ""), "female");
        assert_eq!(gender_of_names("Club Brugge W", "Omonia", ""), "female");
        assert_eq!(
            gender_of_names("Inter (W)", "Arsenal", "Women's Champions League"),
            "female"
        );
    }

    #[test]
    fn country_name_resolves_to_canonical_code() {
        assert_eq!(country_code_of_name("England").as_deref(), Some("GB"));
        assert_eq!(country_code_of_name("Spain").as_deref(), Some("ES"));
        assert_eq!(country_code_of_name("Narnia"), None);
    }

    /// 2026-12-18: az opponent-anchor második (nem-anchor) csapatnevének
    /// "plausible" egyezése: pontos fold, token-prefix, vagy token-részhalmaz.
    #[test]
    fn plausible_name_covers_variants_but_not_strangers() {
        assert!(plausible_name("Sporting CP", "Sporting"));
        assert!(plausible_name("Sporting", "Sporting CP"));
        assert!(plausible_name("Fagiano Okayama FC", "Fagiano Okayama"));
        assert!(plausible_name("Pogoń Siedlce", "Pogon Siedlce"));
        assert!(plausible_name("Lech Poznań", "Lech"));
        assert!(plausible_name("Al Hilal", "Al Hilal Riyadh"));
        assert!(plausible_name("Walton and Hersham", "Walton-Hersham"));
        assert!(plausible_name("AEK Athens", "AEK"));
        // Nem rokonnevek: nem lehet plausible.
        assert!(!plausible_name("Real Madrid", "Barcelona"));
        assert!(!plausible_name("Manchester United", "Manchester City"));
        assert!(!plausible_name("Inter", "Milan"));
        assert!(!plausible_name("Arsenal", "Aston Villa"));
    }

    /// S-fázis2: az esemény `incident_type` a v2 szótár szerinti érték, nem a
    /// nyers statsinfo kulcs — a kliens `MatchIncidentKind(rawType:)`-je
    /// ezen a stringen dönt (különben minden esemény „Egyéb” lenne).
    #[test]
    fn normalized_events_use_v2_incident_types() {
        let raw = r#"{"response":{"id":9,"dateT":0.0,"side1":"A","side2":"B","status":"FT",
            "events":[
              {"type":"goal","side":1,"min":"12","pl":"G","plId":1},
              {"type":"yc","side":2,"min":"30","pl":"K","plId":2},
              {"type":"rc","side":1,"min":"80","pl":"K2","plId":3},
              {"type":"pen","side":2,"min":"88","pl":"P","plId":4},
              {"type":"og","side":1,"min":"90","pl":"O","plId":5},
              {"type":"2yc","side":2,"min":"91","pl":"K3","plId":6},
              {"type":"sub","side":1,"min":"60","pl":"S","plId":7}
            ]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        let events = statsinfo::normalized_events(&game);
        let types: Vec<&str> = events.iter().map(|e| e.incident_type.as_str()).collect();
        assert_eq!(
            types,
            vec![
                "Goal",
                "Card",
                "Card",
                "Goal",
                "Goal",
                "Card",
                "Substitution"
            ]
        );
        let details: Vec<Option<&str>> = events.iter().map(|e| e.detail.as_deref()).collect();
        assert_eq!(
            details,
            vec![
                None,
                Some("yellow"),
                Some("red"),
                Some("penalty"),
                Some("own_goal"),
                Some("second_yellow"),
                None
            ]
        );
        assert_eq!(events[0].player_source_id.as_deref(), Some("1"));
        assert_eq!(events[0].side.as_deref(), Some("home"));
    }

    /// A `lu1/lu2/sub` parse: a kezdő 11 és a cserék oldalanként, a `num`
    /// szám Stringként jön (a statsinfo `"39"`-et ad, nem számot).
    #[test]
    fn lineup_and_subs_parse() {
        let raw = r#"{"response":{"id":10,"dateT":0.235,"side1":"A","side2":"B","status":"FT",
            "lu1":[{"plId":11,"pl":"A1","cnt":"152","num":"39","pos":"G"},
                   {"plId":12,"pl":"A2","cnt":"197","num":"23","pos":"D"}],
            "lu2":[{"plId":21,"pl":"B1","cnt":"152","num":"30","pos":"G"}],
            "sub1":[{"min":"46","side":1,"outPl":"A2","outPlId":12,"inPl":"A3","inPlId":13}],
            "sub2":[]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        assert_eq!(game.lu1.len(), 2);
        assert_eq!(game.lu1[0].pl_id, Some(11));
        assert_eq!(game.lu1[0].num.as_deref(), Some("39"));
        assert_eq!(game.lu2.len(), 1);
        assert_eq!(game.sub1[0].in_pl_id, Some(13));
        assert_eq!(game.sub1[0].min.as_deref(), Some("46"));
        assert!(game.sub2.is_empty());
    }

    /// A `lu1` nélküli (még nem kész) game-doc nem esik el: az üres vektorok
    /// miatt a meccs adatai (stats/events) továbbra is beírhatók maradnak.
    #[test]
    fn game_doc_without_lineups_still_parses() {
        let raw = r#"{"response":{"id":11,"dateT":0.0,"side1":"A","side2":"B","status":"FT",
            "stats":[{"key":"xG","s1":1.0,"s2":0.5}]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        assert!(game.lu1.is_empty());
        assert!(game.sub1.is_empty());
        assert_eq!(game.xg(), Some((1.0, 0.5)));
    }

    /// A Fázis 2 író CSAK a hiány pótlására ír: ha a meccsnek már van sora
    /// (bármely forrásból), nem ír egyet sem — így nem keveredik a research
    /// idővonalával, és ismételt futásra sem duplikálódik.
    #[tokio::test]
    async fn incidents_write_only_when_absent_and_are_idempotent() {
        use football_storage::test_support::{seed_min_match, test_pool};

        let pool = test_pool().await;
        let (match_id, source_id) = seed_min_match(&pool).await;
        let raw = r#"{"response":{"id":9,"dateT":0.0,"side1":"A","side2":"B","status":"FT",
            "events":[{"type":"goal","side":1,"min":"12","pl":"G","plId":1},
                      {"type":"yc","side":2,"min":"30","pl":"K","plId":2}]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();

        let first = write_incidents_if_absent(&pool, match_id, source_id, Utc::now(), &game)
            .await
            .unwrap();
        assert_eq!(first, 2);

        let second = write_incidents_if_absent(&pool, match_id, source_id, Utc::now(), &game)
            .await
            .unwrap();
        assert_eq!(second, 0, "ismételt futás nem duplikál");

        let count: i64 =
            sqlx::query_scalar("SELECT count(*) FROM fact.match_incidents WHERE match_id=$1")
                .bind(match_id)
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(count, 2);
        let types: Vec<(String, Option<String>)> = sqlx::query_as(
            "SELECT incident_type, detail FROM fact.match_incidents WHERE match_id=$1 ORDER BY incident_no",
        )
        .bind(match_id)
        .fetch_all(&pool)
        .await
        .unwrap();
        assert_eq!(
            types,
            vec![
                ("Goal".to_string(), None),
                ("Card".to_string(), Some("yellow".to_string())),
            ]
        );
    }

    /// Ha a research már írt eseményt a meccshez, a statsinfo nem száll be.
    #[tokio::test]
    async fn incidents_skip_when_another_source_has_them() {
        use football_storage::test_support::{seed_min_match, test_pool};

        let pool = test_pool().await;
        let (match_id, source_id) = seed_min_match(&pool).await;
        sqlx::query(
            "INSERT INTO fact.match_incidents
             (match_id, source_id, captured_at, incident_no, side, incident_type, minute)
             VALUES ($1,$2,now(),1,'home','Goal',5)",
        )
        .bind(match_id)
        .bind(source_id)
        .execute(&pool)
        .await
        .unwrap();

        let raw = r#"{"response":{"id":9,"dateT":0.0,"side1":"A","side2":"B","status":"FT",
            "events":[{"type":"goal","side":1,"min":"12","pl":"G","plId":1}]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();
        let written = write_incidents_if_absent(&pool, match_id, source_id, Utc::now(), &game)
            .await
            .unwrap();
        assert_eq!(written, 0);
        let count: i64 =
            sqlx::query_scalar("SELECT count(*) FROM fact.match_incidents WHERE match_id=$1")
                .bind(match_id)
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(count, 1, "a másik forrás sora marad, nincs kettőzés");
    }

    /// Felállás: a kezdő 11 `starter`, a bejövő csere `sub`; ha már van sor bármely forrásból, nem ír; ismétlésre 0-t ad.
    /// bármely forrásból, nem ír; ismétlésre 0-t ad.
    #[tokio::test]
    async fn lineups_write_only_when_absent() {
        use football_storage::test_support::{seed_min_match, test_pool};

        let pool = test_pool().await;
        let (match_id, source_id) = seed_min_match(&pool).await;
        let raw = r#"{"response":{"id":10,"dateT":0.0,"side1":"A","side2":"B","status":"FT",
            "lu1":[{"plId":11,"pl":"A1","cnt":"0","num":"39","pos":"G"}],
            "lu2":[{"plId":21,"pl":"B1","cnt":"0","num":"30","pos":"G"}],
            "sub1":[{"min":"46","side":1,"outPl":"A1","outPlId":11,"inPl":"A3","inPlId":13}],
            "sub2":[]}}"#;
        let game = GameDoc::parse(raw.as_bytes()).unwrap();

        let first = write_lineups_if_absent(&pool, match_id, source_id, Utc::now(), &game)
            .await
            .unwrap();
        assert_eq!(first, 3);
        let second = write_lineups_if_absent(&pool, match_id, source_id, Utc::now(), &game)
            .await
            .unwrap();
        assert_eq!(second, 0);

        let rows: Vec<(String, String, Option<String>, Option<i32>)> = sqlx::query_as(
            "SELECT side, role, position, shirt_number FROM fact.match_lineups
             WHERE match_id=$1 ORDER BY source_player_id",
        )
        .bind(match_id)
        .fetch_all(&pool)
        .await
        .unwrap();
        assert_eq!(
            rows,
            vec![
                (
                    "home".to_string(),
                    "starter".to_string(),
                    Some("G".to_string()),
                    Some(39)
                ),
                ("home".to_string(), "sub".to_string(), None, None),
                (
                    "away".to_string(),
                    "starter".to_string(),
                    Some("G".to_string()),
                    Some(30)
                ),
            ]
        );
    }
}
