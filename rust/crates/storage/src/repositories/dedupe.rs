//! Duplikált kanonikus meccsek merge-eszköze (S16).
//!
//! Ugyanaz a valós meccs több kanonikus sorként (forrás/név-változat miatt)
//! egyszerre létezhet. A merge: az áldozat provenance-sorait átmozgatja a
//! túlélőhöz (selected-ütközésnél jelöletlenre állítva), pótolja a hiányzó
//! eredményt/oddsot/statisztikát, a törölt sort **archiválja** (JSONB), és
//! audit-eseményt ír. A hívó CLI dry-run módban csak a tervet kapja.

use anyhow::Result;
use chrono::{DateTime, Utc};
use football_domain::identity::{
    NameKey, canonical_country_code, fold_keep_separators, fold_name, names_likely_same,
    names_strictly_same, normalize_name,
};
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, serde::Serialize, sqlx::FromRow)]
pub struct DuplicateMatchRow {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub competition_name: String,
    /// S41: a verseny ország-kódja (a cross-competition variáns-egyezéshez).
    pub competition_country_code: Option<String>,
    /// A verseny prioritása (a CLI túlélő-választásához; kisebb a jobb).
    pub competition_priority: i32,
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub home_name: String,
    pub away_name: String,
    /// S41: csapat-kontextus a cross-competition egyezéshez (`core.team`).
    pub home_gender: String,
    pub away_gender: String,
    pub home_age_group: String,
    pub away_age_group: String,
    pub home_branch: String,
    pub away_branch: String,
    pub kickoff_at: DateTime<Utc>,
    /// A kezdés pontossága; `date_only` esetén a kickoff placeholder
    /// (00:00 UTC), ezért a kickoff-különbségre épülő ablak ott nem elég.
    pub kickoff_precision: String,
    pub created_at: DateTime<Utc>,
    pub provenance_count: i64,
    pub has_result: bool,
    pub has_odds: bool,
    pub gate_state: Option<String>,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct DuplicateGroup {
    pub key: String,
    pub matches: Vec<DuplicateMatchRow>,
}

/// A nap duplikált csoportjai: azonos hazai/vendég/kickoff, több sor.
pub async fn duplicate_groups(
    pool: &PgPool,
    date: chrono::NaiveDate,
) -> Result<Vec<DuplicateGroup>> {
    duplicate_groups_between(pool, date, date).await
}

/// Duplikált csoportok egy dátumtartományban (backfill-takarításhoz).
pub async fn duplicate_groups_between(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
) -> Result<Vec<DuplicateGroup>> {
    let rows = match_rows(pool, from, to, true).await?;

    // Kulcs szerinti csoportosítás (a tükrözött sorok nem feltétlenül
    // szomszédosak a név-rendezés miatt — nem lehet last_mut-ra építeni).
    let mut order: Vec<String> = Vec::new();
    let mut by_key: std::collections::HashMap<String, Vec<DuplicateMatchRow>> =
        std::collections::HashMap::new();
    for row in rows {
        let (lo, hi) = if row.home_team_id < row.away_team_id {
            (row.home_team_id, row.away_team_id)
        } else {
            (row.away_team_id, row.home_team_id)
        };
        let key = format!("{}|{}|{}", row.kickoff_at, lo, hi);
        if !by_key.contains_key(&key) {
            order.push(key.clone());
        }
        by_key.entry(key).or_default().push(row);
    }
    let groups = order
        .into_iter()
        .map(|key| DuplicateGroup {
            matches: by_key.remove(&key).unwrap_or_default(),
            key,
        })
        .collect();
    Ok(groups)
}

/// A duplikátum-keresés közös SELECT-je; a hívók a WHERE/ORDER BY-t fűzik hozzá.
const MATCH_ROW_SELECT: &str = "SELECT
            m.id AS match_id,
            m.competition_id,
            c.name AS competition_name,
            cc.code AS competition_country_code,
            c.priority AS competition_priority,
            m.home_team_id,
            m.away_team_id,
            h.name AS home_name,
            a.name AS away_name,
            h.gender AS home_gender,
            a.gender AS away_gender,
            h.age_group AS home_age_group,
            a.age_group AS away_age_group,
            h.branch AS home_branch,
            a.branch AS away_branch,
            m.kickoff_at,
            m.kickoff_precision,
            m.created_at,
            (SELECT count(*) FROM fact.provenance p
              WHERE p.subject_kind = 'match' AND p.subject_id = m.id)::bigint AS provenance_count,
            EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id) AS has_result,
            EXISTS (SELECT 1 FROM fact.odds_snapshot o WHERE o.match_id = m.id) AS has_odds,
            g.state AS gate_state
         FROM core.match m
         JOIN core.team h ON h.id = m.home_team_id
         JOIN core.team a ON a.id = m.away_team_id
         JOIN core.competition c ON c.id = m.competition_id
         LEFT JOIN core.country cc ON cc.id = c.country_id
         LEFT JOIN LATERAL (
             SELECT state FROM ops.publish_gate
             WHERE match_id = m.id ORDER BY publish_date DESC LIMIT 1
         ) g ON true";

/// A nap meccssorai (S37c: a név-variáns kereséshez is ez adja az alapot).
///
/// `only_exact` = true: csak az azonos csapat-pár + kickoff párok (a klasszikus
/// duplikátumlista); false: a nap összes sora (a variáns-keresés ehhez szűr).
pub(crate) async fn match_rows(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
    only_exact: bool,
) -> Result<Vec<DuplicateMatchRow>> {
    let sql = format!(
        "{MATCH_ROW_SELECT}
         WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
           AND (
             NOT $3
             OR EXISTS (
                 SELECT 1 FROM core.match m2
                 WHERE m2.id <> m.id
                   AND m2.kickoff_at = m.kickoff_at
                   AND LEAST(m2.home_team_id, m2.away_team_id)
                       = LEAST(m.home_team_id, m.away_team_id)
                   AND GREATEST(m2.home_team_id, m2.away_team_id)
                       = GREATEST(m.home_team_id, m.away_team_id)
             )
           )
         ORDER BY m.kickoff_at, h.name, a.name, m.created_at"
    );
    let rows = sqlx::query_as::<_, DuplicateMatchRow>(&sql)
        .bind(from)
        .bind(to)
        .bind(only_exact)
        .fetch_all(pool)
        .await?;
    Ok(rows)
}

/// S37c: a nap név-variáns duplikátumai. Ugyanaz a verseny és legfeljebb 12
/// órán belüli kickoff, de a csapatnevek forrásonként eltérnek ("SV Darmstadt
/// 98" / "Darmstadt"), ezért a szigorú csapat-azonosságra épülő
/// `duplicate_groups` nem látja őket.
pub async fn variant_duplicate_groups(
    pool: &PgPool,
    date: chrono::NaiveDate,
) -> Result<Vec<DuplicateGroup>> {
    variant_duplicate_groups_between(pool, date, date, false).await
}

/// S41: `allow_cross_competition` esetén a különböző verseny-entitások alatti
/// sorok is párosíthatók, de csak egyező normalizált verseny-országgal és
/// egyező csapat-kontextussal (gender/age_group/branch).
pub async fn variant_duplicate_groups_between(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
    allow_cross_competition: bool,
) -> Result<Vec<DuplicateGroup>> {
    let rows = match_rows(pool, from, to, false).await?;

    // Összefüggő komponensek (union-find a páronkénti jelölt-élekre).
    let mut parent: Vec<usize> = (0..rows.len()).collect();
    fn find(parent: &mut [usize], mut i: usize) -> usize {
        while parent[i] != i {
            parent[i] = parent[parent[i]];
            i = parent[i];
        }
        i
    }
    let mut edges = 0usize;
    // Teljesítmény: a név-jellemzőket soronként egyszer számoljuk (nem
    // páronként), és a sorokat kickoff szerint rendezve csak a 36 órás ablakon
    // belüli párokat vizsgáljuk (a `date_only` ablak felső határa 36 óra).
    let keys: Vec<(NameKey, NameKey)> = rows
        .iter()
        .map(|r| (NameKey::of(&r.home_name), NameKey::of(&r.away_name)))
        .collect();
    let ctxs: Vec<VariantCtx> = rows.iter().map(VariantCtx::of).collect();
    let mut order: Vec<usize> = (0..rows.len()).collect();
    order.sort_by_key(|&i| rows[i].kickoff_at);
    for (pos, &i) in order.iter().enumerate() {
        for &j in &order[pos + 1..] {
            if (rows[j].kickoff_at - rows[i].kickoff_at) > chrono::Duration::hours(36) {
                break;
            }
            if variant_pair_keys(
                &rows[i],
                (&keys[i].0, &keys[i].1),
                &ctxs[i],
                &rows[j],
                (&keys[j].0, &keys[j].1),
                &ctxs[j],
                allow_cross_competition,
            ) {
                let (ri, rj) = (find(&mut parent, i), find(&mut parent, j));
                if ri != rj {
                    parent[ri] = rj;
                }
                edges += 1;
            }
        }
    }
    if edges == 0 {
        return Ok(Vec::new());
    }

    let mut order: Vec<usize> = Vec::new();
    let mut by_root: std::collections::HashMap<usize, Vec<DuplicateMatchRow>> =
        std::collections::HashMap::new();
    for (i, row) in rows.iter().enumerate() {
        let root = find(&mut parent, i);
        if !by_root.contains_key(&root) {
            order.push(root);
        }
        by_root.entry(root).or_default().push(row.clone());
    }
    Ok(order
        .into_iter()
        .filter_map(|root| by_root.remove(&root))
        .filter(|matches| matches.len() > 1)
        .map(|matches| {
            let first = &matches[0];
            DuplicateGroup {
                key: format!(
                    "variant|{}|{}|{}",
                    first.competition_name,
                    first.home_name,
                    first.kickoff_at.date_naive()
                ),
                matches,
            }
        })
        .collect())
}

/// S270: verseny-független, azonos napos csapatpár-jelölt erőssége.
///
/// A sorrend szándékos: a `Weak` az első változat (legkisebb), így a
/// csoporton belüli `max()` a `Strong`-ot adja vissza.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub enum PairConfidence {
    /// Az egyik csapatnév egyezik, a másik csak megkülönböztető tokent oszt
    /// (pl. „Slavia Praha” / „Slavia Prague” — fordítás, nem elgépelés).
    Weak,
    /// Azonos csapat-azonosító, vagy mindkét csapatnév foldoltan/prefixben/
    /// token-részhalmazként egyezik (pl. „Feyenoord” / „Feyenoord Rotterdam”).
    Strong,
}

/// Egy napon előforduló, verseny-független csapatpár-jelölt csoport.
///
/// **Jelzés, nem merge:** a csoport tagjait semmi nem vonja össze automatikusan,
/// a döntés a `dedupe variants` / `dedupe pair` / emberi review kezében marad.
#[derive(Debug, Clone, serde::Serialize)]
pub struct SameDayPairGroup {
    pub day: chrono::NaiveDate,
    pub key: String,
    pub confidence: PairConfidence,
    pub matches: Vec<DuplicateMatchRow>,
}

/// Ugyanaz a csapatpár ugyanazon a napon, versenytől függetlenül?
///
/// A szigorú `duplicate_groups` azonos kickoff + azonos csapat-azonosító alapján
/// keres, a `variant_pair` pedig verseny-kompatibilitást és 12 órás ablakot kér.
/// Ez a detektor szándékosan lazabb: **bármely verseny-entitás** alatti sorok
/// párosíthatók, ha a nap azonos, a csapat-kontextus (gender/age_group/branch)
/// egyezik, és a nevek foldoltan/prefixben (vagy egy megkülönböztető tokenben)
/// összetartoznak. Csak jelzésre szolgál.
pub fn same_day_pair_confidence(
    a: &DuplicateMatchRow,
    b: &DuplicateMatchRow,
) -> Option<PairConfidence> {
    let keys_a = (NameKey::of(&a.home_name), NameKey::of(&a.away_name));
    let keys_b = (NameKey::of(&b.home_name), NameKey::of(&b.away_name));
    let view_a = SameDayView::from_full(a);
    let view_b = SameDayView::from_full(b);
    same_day_pair_confidence_keys(
        &view_a,
        (&keys_a.0, &keys_a.1),
        &view_b,
        (&keys_b.0, &keys_b.1),
    )
}

/// A same-day detektorhoz szükséges minimális nézet: a teljes
/// `DuplicateMatchRow` helyett elég a futás közbeni blokkoláshoz (S328).
#[derive(Debug, Clone, Copy)]
struct SameDayView<'a> {
    match_id: Uuid,
    competition_id: Uuid,
    kickoff_at: DateTime<Utc>,
    home_team_id: Uuid,
    away_team_id: Uuid,
    home_gender: &'a str,
    away_gender: &'a str,
    home_age_group: &'a str,
    away_age_group: &'a str,
    home_branch: &'a str,
    away_branch: &'a str,
}

impl<'a> SameDayView<'a> {
    fn from_full(row: &'a DuplicateMatchRow) -> Self {
        Self {
            match_id: row.match_id,
            competition_id: row.competition_id,
            kickoff_at: row.kickoff_at,
            home_team_id: row.home_team_id,
            away_team_id: row.away_team_id,
            home_gender: &row.home_gender,
            away_gender: &row.away_gender,
            home_age_group: &row.home_age_group,
            away_age_group: &row.away_age_group,
            home_branch: &row.home_branch,
            away_branch: &row.away_branch,
        }
    }

    fn from_day(lite: &SameDayMatchLite, home: &'a TeamCache, away: &'a TeamCache) -> Self {
        Self {
            match_id: lite.match_id,
            competition_id: lite.competition_id,
            kickoff_at: lite.kickoff_at,
            home_team_id: lite.home_team_id,
            away_team_id: lite.away_team_id,
            home_gender: &home.gender,
            away_gender: &away.gender,
            home_age_group: &home.age_group,
            away_age_group: &away.age_group,
            home_branch: &home.branch,
            away_branch: &away.branch,
        }
    }
}

/// A same-day blokkoláshoz szükséges könnyű meccs-sor (S328).
#[derive(Debug, Clone, sqlx::FromRow)]
struct SameDayMatchLite {
    match_id: Uuid,
    competition_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
    kickoff_at: DateTime<Utc>,
}

#[derive(Debug, Clone, sqlx::FromRow)]
struct TeamInfo {
    id: Uuid,
    name: String,
    gender: String,
    age_group: String,
    branch: String,
}

/// Csapatonként egyszer számolt név-jellemzők és blokkoló kulcsok (S328).
struct TeamCache {
    gender: String,
    age_group: String,
    branch: String,
    key: NameKey,
    /// A `blocking_keys` stabil hash-e; ütközés csak extra jelöltet ad, a
    /// végleges döntést a `same_day_pair_confidence_keys` hozza.
    block_keys: Vec<u64>,
}

fn stable_block_hash(value: &str) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    value.hash(&mut hasher);
    hasher.finish()
}

struct SameDayMemberGroup {
    day: chrono::NaiveDate,
    confidence: PairConfidence,
    member_ids: Vec<Uuid>,
}

/// Napon belüli blokk-index érték: az esetek túlnyomó részében egyetlen
/// előfordulás, ezért nem foglalunk külön Vec-et minden kulcshoz (S328).
enum DayIndex {
    One(usize),
    Many(Vec<usize>),
}

impl DayIndex {
    fn push(&mut self, index: usize) {
        match self {
            DayIndex::One(first) => {
                let first = *first;
                *self = DayIndex::Many(vec![first, index]);
            }
            DayIndex::Many(list) => list.push(index),
        }
    }

    fn extend_set(&self, set: &mut std::collections::HashSet<usize>) {
        match self {
            DayIndex::One(index) => {
                set.insert(*index);
            }
            DayIndex::Many(list) => set.extend(list.iter().copied()),
        }
    }

    fn insert_after(
        &self,
        x: usize,
        first_side: &std::collections::HashSet<usize>,
        candidates: &mut std::collections::HashSet<usize>,
    ) {
        match self {
            DayIndex::One(index) => {
                if *index > x && first_side.contains(index) {
                    candidates.insert(*index);
                }
            }
            DayIndex::Many(list) => {
                for &y in list {
                    if y > x && first_side.contains(&y) {
                        candidates.insert(y);
                    }
                }
            }
        }
    }
}

/// [`same_day_pair_confidence`] előre számolt név-jellemzőkkel (S307).
///
/// A napi detektor a nap minden sorpárjára meghívja ezt; a foldolás és a
/// tokenizálás ezért soronként egyszer fut, nem páronként nyolcszor. A
/// szabály változatlan: a név-jellemzők ugyanazokból a domain-függvényekből
/// jönnek, amelyeket a kulcs nélküli út is használ.
fn same_day_pair_confidence_keys(
    a: &SameDayView<'_>,
    keys_a: (&NameKey, &NameKey),
    b: &SameDayView<'_>,
    keys_b: (&NameKey, &NameKey),
) -> Option<PairConfidence> {
    if a.match_id == b.match_id {
        return None;
    }
    if a.kickoff_at.date_naive() != b.kickoff_at.date_naive() {
        return None;
    }
    // Az azonos versenyen belüli, azonos kickoffú pár a `duplicate_groups`
    // hatásköre; itt nem duplázzuk a jelzést.
    if a.competition_id == b.competition_id && a.kickoff_at == b.kickoff_at {
        return None;
    }

    // Az orientációt a nevek döntik el, nem a kontextus: a kontextus-mezők
    // gyakran mindkét oldalon azonosak (senior/male), ezért mindkét irányt
    // meg kell vizsgálni.
    let same_ids = (a.home_team_id == b.home_team_id && a.away_team_id == b.away_team_id)
        || (a.home_team_id == b.away_team_id && a.away_team_id == b.home_team_id);
    let mut best: Option<PairConfidence> = None;

    for flipped in [false, true] {
        // Az azonos csapat-azonosító is csak egyező kontextussal erős jel: a
        // felnőtt és az U19 sor ugyanarra a csapatra mutathat.
        if !context_compatible(a, b, flipped) {
            continue;
        }
        if same_ids {
            best = Some(PairConfidence::Strong);
            continue;
        }
        let (b_home, b_away) = if flipped {
            (keys_b.1, keys_b.0)
        } else {
            (keys_b.0, keys_b.1)
        };
        let home_same = keys_a.0.likely_same_prefixed(b_home);
        let away_same = keys_a.1.likely_same_prefixed(b_away);
        let found = if home_same && away_same {
            Some(PairConfidence::Strong)
        } else if (home_same && shares_distinctive_lead(keys_a.1, b_away))
            || (away_same && shares_distinctive_lead(keys_a.0, b_home))
        {
            Some(PairConfidence::Weak)
        } else {
            None
        };
        if let Some(c) = found {
            best = Some(best.map_or(c, |x| x.max(c)));
        }
    }
    best
}

/// A csapat-kontextus (gender/age_group/branch) egyezik-e a megfelelő oldalakon?
fn context_compatible(a: &SameDayView<'_>, b: &SameDayView<'_>, flipped: bool) -> bool {
    if flipped {
        b.home_gender == a.away_gender
            && b.away_gender == a.home_gender
            && b.home_age_group == a.away_age_group
            && b.away_age_group == a.home_age_group
            && b.home_branch == a.away_branch
            && b.away_branch == a.home_branch
    } else {
        b.home_gender == a.home_gender
            && b.away_gender == a.away_gender
            && b.home_age_group == a.home_age_group
            && b.away_age_group == a.away_age_group
            && b.home_branch == a.home_branch
            && b.away_branch == a.away_branch
    }
}

/// A két név **vezető** tokenje azonos és megkülönböztető?
///
/// Ez a gyenge jelzés fogja meg a fordított városnevet („Slavia Praha” /
/// „Slavia Prague”), ahol a fold/prefix szabály nem segít. Csak a vezető token
/// számít, és a generikus klub-/földrajzi szavak nem: különben a „Missouri
/// State” / „Iowa State” vagy a „Real Madrid” / „Real Betis” párok tévesen
/// jelzést kapnának.
fn shares_distinctive_lead(a: &NameKey, b: &NameKey) -> bool {
    const GENERIC: [&str; 21] = [
        "club",
        "fc",
        "cf",
        "sc",
        "ac",
        "afc",
        "the",
        "de",
        "del",
        "cd",
        "state",
        "city",
        "united",
        "deportivo",
        "atletico",
        "sporting",
        "sport",
        "athletic",
        "racing",
        "real",
        "union",
    ];
    // Tartalékcsapat-jelölő („KFUM 2”, „Bærum II”, „… B”): nem ugyanaz a csapat.
    let reserve = |k: &NameKey| -> bool {
        k.tail()
            .is_some_and(|t| matches!(t, "2" | "3" | "ii" | "b" | "reserves"))
    };
    if reserve(a) || reserve(b) {
        return false;
    }
    match (a.lead(), b.lead()) {
        (Some(x), Some(y)) => {
            x == y && x.len() >= 4 && !GENERIC.contains(&x) && a.same_after_lead(b)
        }
        _ => false,
    }
}

/// Azonos napos, verseny-független csapatpár-jelöltek egy tartományban.
///
/// Napra bontva, union-finddel csoportosít; a csoport erőssége a legerősebb
/// éle. A `canceled` sorokat kihagyja (azok nem játszott fixture-ök).
///
/// S328: a teljes történeti futás nem terheli O(n²)-tel a táblát. A nap
/// sorait név-/csapat-blokkok (fold, token, monogram, átfedő név-részlet)
/// alapján szűrjük elő; a végleges döntést változatlanul a
/// `same_day_pair_confidence_keys` hozza. A teljes `DuplicateMatchRow`-okat
/// csak a ténylegesen jelölt csoportok tagjaira töltjük be.
pub async fn same_day_pair_groups(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
) -> Result<Vec<SameDayPairGroup>> {
    let groups = same_day_member_groups(pool, from, to).await?;
    if groups.is_empty() {
        return Ok(Vec::new());
    }
    let ids: Vec<Uuid> = groups
        .iter()
        .flat_map(|g| g.member_ids.iter().copied())
        .collect();
    let sql = format!("{MATCH_ROW_SELECT} WHERE m.id = ANY($1)");
    let rows: Vec<DuplicateMatchRow> = sqlx::query_as(&sql).bind(&ids).fetch_all(pool).await?;
    let mut by_id: std::collections::HashMap<Uuid, DuplicateMatchRow> =
        rows.into_iter().map(|r| (r.match_id, r)).collect();

    let mut out = Vec::with_capacity(groups.len());
    for group in groups {
        let mut members = Vec::with_capacity(group.member_ids.len());
        for id in group.member_ids {
            if let Some(row) = by_id.remove(&id) {
                members.push(row);
            }
        }
        if members.len() < 2 {
            continue;
        }
        let first = &members[0];
        out.push(SameDayPairGroup {
            day: group.day,
            key: format!(
                "same_day|{}|{}|{}",
                first.competition_name, first.home_name, first.away_name
            ),
            confidence: group.confidence,
            matches: members,
        });
    }
    Ok(out)
}

/// A same-day review-jelzés darabszáma a teljes részlet betöltése nélkül (S328).
pub async fn same_day_pair_group_count(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
) -> Result<i64> {
    Ok(same_day_member_groups(pool, from, to).await?.len() as i64)
}

/// A naponkénti blokkoló előszűrés és union-find közös magja.
async fn same_day_member_groups(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
) -> Result<Vec<SameDayMemberGroup>> {
    // Csak a szükséges oszlopok: nincs per-sor correlated subquery, és a
    // csapatneveket a kis csapat-táblából mapeljük.
    let rows: Vec<SameDayMatchLite> = sqlx::query_as(
        "SELECT m.id AS match_id, m.competition_id,
                m.home_team_id, m.away_team_id, m.kickoff_at
           FROM core.match m
          WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
            AND m.status <> 'canceled'
          ORDER BY m.kickoff_at, m.id",
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await?;
    if rows.len() < 2 {
        return Ok(Vec::new());
    }
    let team_rows: Vec<TeamInfo> =
        sqlx::query_as("SELECT id, name, gender, age_group, branch FROM core.team")
            .fetch_all(pool)
            .await?;
    let teams: std::collections::HashMap<Uuid, TeamCache> = team_rows
        .into_iter()
        .map(|team| {
            let key = NameKey::of(&team.name);
            let mut block_keys: Vec<u64> = key
                .blocking_keys()
                .into_iter()
                .map(|k| stable_block_hash(&k))
                .collect();
            block_keys.push(stable_block_hash(&format!("team:{}", team.id)));
            block_keys.sort_unstable();
            block_keys.dedup();
            (
                team.id,
                TeamCache {
                    gender: team.gender,
                    age_group: team.age_group,
                    branch: team.branch,
                    key,
                    block_keys,
                },
            )
        })
        .collect();

    let mut out = Vec::new();
    let mut start = 0usize;
    while start < rows.len() {
        let day = rows[start].kickoff_at.date_naive();
        let mut end = start + 1;
        while end < rows.len() && rows[end].kickoff_at.date_naive() == day {
            end += 1;
        }
        if end - start >= 2 {
            process_same_day_slice(day, &rows[start..end], &teams, &mut out)?;
        }
        start = end;
    }
    Ok(out)
}

fn process_same_day_slice(
    day: chrono::NaiveDate,
    day_rows: &[SameDayMatchLite],
    teams: &std::collections::HashMap<Uuid, TeamCache>,
    out: &mut Vec<SameDayMemberGroup>,
) -> Result<()> {
    let n = day_rows.len();
    let mut views = Vec::with_capacity(n);
    let mut home_caches: Vec<&TeamCache> = Vec::with_capacity(n);
    let mut away_caches: Vec<&TeamCache> = Vec::with_capacity(n);
    for row in day_rows {
        let home = teams
            .get(&row.home_team_id)
            .ok_or_else(|| anyhow::anyhow!("hiányzó home csapat: {}", row.home_team_id))?;
        let away = teams
            .get(&row.away_team_id)
            .ok_or_else(|| anyhow::anyhow!("hiányzó away csapat: {}", row.away_team_id))?;
        home_caches.push(home);
        away_caches.push(away);
        views.push(SameDayView::from_day(row, home, away));
    }

    // A blokkoló kulcsok a TeamCache-ből kölcsönzöttek: naponként nincs
    // kulcs-újraépítés és -klónozás soronként.
    let mut by_home: std::collections::HashMap<u64, DayIndex> = std::collections::HashMap::new();
    let mut by_away: std::collections::HashMap<u64, DayIndex> = std::collections::HashMap::new();
    for (i, home) in home_caches.iter().enumerate() {
        for key in &home.block_keys {
            by_home
                .entry(*key)
                .and_modify(|entry| entry.push(i))
                .or_insert(DayIndex::One(i));
        }
    }
    for (i, away) in away_caches.iter().enumerate() {
        for key in &away.block_keys {
            by_away
                .entry(*key)
                .and_modify(|entry| entry.push(i))
                .or_insert(DayIndex::One(i));
        }
    }

    let mut parent: Vec<usize> = (0..n).collect();
    fn find(parent: &mut [usize], mut i: usize) -> usize {
        while parent[i] != i {
            parent[i] = parent[parent[i]];
            i = parent[i];
        }
        i
    }
    let mut confidence: std::collections::HashMap<usize, PairConfidence> =
        std::collections::HashMap::new();
    let mut edges = 0usize;
    let mut first_side: std::collections::HashSet<usize> = std::collections::HashSet::new();
    let mut candidates: std::collections::HashSet<usize> = std::collections::HashSet::new();
    for x in 0..n {
        candidates.clear();
        let home_blocks = &home_caches[x].block_keys;
        let away_blocks = &away_caches[x].block_keys;
        // Normál orientáció: home↔home, away↔away.
        first_side.clear();
        for key in home_blocks {
            if let Some(list) = by_home.get(key) {
                list.extend_set(&mut first_side);
            }
        }
        for key in away_blocks {
            if let Some(list) = by_away.get(key) {
                list.insert_after(x, &first_side, &mut candidates);
            }
        }
        // Fordított orientáció: home↔away, away↔home.
        first_side.clear();
        for key in home_blocks {
            if let Some(list) = by_away.get(key) {
                list.extend_set(&mut first_side);
            }
        }
        for key in away_blocks {
            if let Some(list) = by_home.get(key) {
                list.insert_after(x, &first_side, &mut candidates);
            }
        }
        for &y in &candidates {
            if let Some(c) = same_day_pair_confidence_keys(
                &views[x],
                (&home_caches[x].key, &away_caches[x].key),
                &views[y],
                (&home_caches[y].key, &away_caches[y].key),
            ) {
                let rx = find(&mut parent, x);
                let ry = find(&mut parent, y);
                if rx != ry {
                    parent[rx] = ry;
                }
                let root = find(&mut parent, x);
                confidence
                    .entry(root)
                    .and_modify(|e| *e = (*e).max(c))
                    .or_insert(c);
                edges += 1;
            }
        }
    }
    if edges == 0 {
        return Ok(());
    }
    let mut root_confidence: std::collections::HashMap<usize, PairConfidence> =
        std::collections::HashMap::new();
    for (k, c) in confidence.iter() {
        let root = find(&mut parent, *k);
        root_confidence
            .entry(root)
            .and_modify(|e| *e = (*e).max(*c))
            .or_insert(*c);
    }
    let mut order: Vec<usize> = Vec::new();
    let mut by_root: std::collections::HashMap<usize, Vec<Uuid>> = std::collections::HashMap::new();
    for (x, row) in day_rows.iter().enumerate() {
        let root = find(&mut parent, x);
        if !by_root.contains_key(&root) {
            order.push(root);
        }
        by_root.entry(root).or_default().push(row.match_id);
    }
    for root in order {
        let member_ids = by_root.remove(&root).unwrap_or_default();
        if member_ids.len() < 2 {
            continue;
        }
        out.push(SameDayMemberGroup {
            day,
            confidence: root_confidence
                .get(&root)
                .copied()
                .unwrap_or(PairConfidence::Weak),
            member_ids,
        });
    }
    Ok(())
}

/// Két sor név-variáns párja-e (<=12 óra, név-egyezés)?
///
/// Azonos versenyen belül a régi viselkedés. Különböző verseny csak
/// `allow_cross_competition` esetén, és akkor is csak egyező normalizált
/// verseny-országgal és egyező csapat-kontextussal. Az azonos csapat-azonosítójú
/// párokat szándékosan kihagyja: azok a klasszikus `duplicate_groups` hatáskörébe
/// tartoznak.
/// A cross-competition összehasonlítás előre számolt sor-kontextusa.
///
/// A naponkénti sweep a párokat négyzetesen vizsgálja; a név-normalizálást
/// (`normalize_name`: szóköz-mentes foldolás + tokenizálás) páronként hívni
/// mérve 100% CPU-t emésztett fel (2026-12-25: a worker tick 2+ perce állt a
/// sweepben). Ezért a kontextust soronként egyszer számoljuk.
struct VariantCtx {
    country_key: String,
    neutral: bool,
    home_gender: String,
    away_gender: String,
    home_branch: String,
    away_branch: String,
    home_age_marker: Option<String>,
    away_age_marker: Option<String>,
    home_womens: bool,
    away_womens: bool,
}

impl VariantCtx {
    fn of(row: &DuplicateMatchRow) -> Self {
        let country_key = competition_country_key(&row.competition_country_code);
        let neutral = country_key.is_empty() || country_key == "XX" || country_key == "INT";
        Self {
            country_key,
            neutral,
            home_gender: row.home_gender.clone(),
            away_gender: row.away_gender.clone(),
            home_branch: row.home_branch.clone(),
            away_branch: row.away_branch.clone(),
            home_age_marker: age_marker(&row.home_name),
            away_age_marker: age_marker(&row.away_name),
            home_womens: name_marks_womens(&row.home_name),
            away_womens: name_marks_womens(&row.away_name),
        }
    }
}

#[cfg(test)]
fn variant_pair(
    a: &DuplicateMatchRow,
    b: &DuplicateMatchRow,
    allow_cross_competition: bool,
) -> bool {
    let keys_a = (NameKey::of(&a.home_name), NameKey::of(&a.away_name));
    let keys_b = (NameKey::of(&b.home_name), NameKey::of(&b.away_name));
    variant_pair_keys(
        a,
        (&keys_a.0, &keys_a.1),
        &VariantCtx::of(a),
        b,
        (&keys_b.0, &keys_b.1),
        &VariantCtx::of(b),
        allow_cross_competition,
    )
}

/// A `variant_pair` előre számolt név-jellemzőkkel és sor-kontextussal
/// (a napi teljesítményhez).
fn variant_pair_keys(
    a: &DuplicateMatchRow,
    keys_a: (&NameKey, &NameKey),
    ctx_a: &VariantCtx,
    b: &DuplicateMatchRow,
    keys_b: (&NameKey, &NameKey),
    ctx_b: &VariantCtx,
    allow_cross_competition: bool,
) -> bool {
    if a.match_id == b.match_id {
        return false;
    }
    let same_competition = a.competition_id == b.competition_id;
    if !same_competition
        && !(allow_cross_competition && cross_competition_compatible_ctx(a, ctx_a, b, ctx_b))
    {
        return false;
    }
    if !kickoff_within_window(a, b, 12) {
        return false;
    }
    let same_teams = (a.home_team_id == b.home_team_id && a.away_team_id == b.away_team_id)
        || (a.home_team_id == b.away_team_id && a.away_team_id == b.home_team_id);
    if same_teams {
        // Ugyanaz a két csapat 12 órán belül. Azonos versenyen belül az azonos
        // kickoffú párt a pontos duplikátum-út kezeli; ha a kickoff eltér (a
        // források eltérő időt adnak ugyanarra a fixture-re), az ide tartozik.
        // Különböző verseny-entitás alatt ez a legerősebb bizonyíték ugyanarra
        // a fixture-re (pl. „Primera RFEF - 2. csoport" / „Primera Federacion").
        if a.competition_id == b.competition_id {
            return a.kickoff_at != b.kickoff_at;
        }
        return allow_cross_competition;
    }
    let normal = keys_a.0.likely_same(keys_b.0) && keys_a.1.likely_same(keys_b.1);
    let flipped = keys_a.0.likely_same(keys_b.1) && keys_a.1.likely_same(keys_b.0);
    normal || flipped
}

/// A két sor verseny-szinten összevonható-e? Azonos verseny mindig; különböző
/// csak engedélyezett cross-competition módban, egyező normalizált országgal.
fn competitions_compatible(
    a: &DuplicateMatchRow,
    b: &DuplicateMatchRow,
    allow_cross_competition: bool,
) -> bool {
    if a.competition_id == b.competition_id {
        return true;
    }
    allow_cross_competition && cross_competition_compatible(a, b)
}

/// Cross-competition kompatibilitás: a normalizált verseny-ország egyezik, és a
/// csapat-kontextus (gender/age_group/branch, home–home és away–away) egyezik.
fn cross_competition_compatible(a: &DuplicateMatchRow, b: &DuplicateMatchRow) -> bool {
    cross_competition_compatible_ctx(a, &VariantCtx::of(a), b, &VariantCtx::of(b))
}

/// A `cross_competition_compatible` előre számolt sor-kontextussal (a napi
/// páronkénti vizsgálathoz; itt már nincs név-normalizálás).
fn cross_competition_compatible_ctx(
    a: &DuplicateMatchRow,
    a_ctx: &VariantCtx,
    b: &DuplicateMatchRow,
    b_ctx: &VariantCtx,
) -> bool {
    // A v1-import versenyei ország nélkül (NULL), a research/openfoot sorai
    // nemzetközi versenyeknél `XX` alatt élnek; ugyanaz a fixture ilyenkor két
    // entitás alatt áll. A semleges országot ezért wildcardként kezeljük — a
    // csapat-kontextus (nem/korosztály/ág) és a név-egyezés továbbra is kötelező.
    let country_ok = a_ctx.country_key == b_ctx.country_key || a_ctx.neutral || b_ctx.neutral;
    #[allow(clippy::too_many_arguments)]
    let side_ok = |gender_a: &str,
                   gender_b: &str,
                   marker_a: &Option<String>,
                   marker_b: &Option<String>,
                   age_a: &str,
                   age_b: &str,
                   branch_a: &str,
                   branch_b: &str,
                   womens_a: bool,
                   womens_b: bool| {
        gender_a == gender_b
            && age_compatible_marker(marker_a.as_deref(), marker_b.as_deref(), age_a, age_b)
            && branch_compatible_marker(marker_a.is_some(), marker_b.is_some(), branch_a, branch_b)
            && womens_a == womens_b
    };
    // A két sor tükrözött orientációban is ugyanazt a fixture-t írhatja le
    // (a források eltérően adják meg a hazai/vendég oldalt), ezért a
    // csapat-kontextust mindkét irányban elfogadjuk.
    let normal = side_ok(
        &a_ctx.home_gender,
        &b_ctx.home_gender,
        &a_ctx.home_age_marker,
        &b_ctx.home_age_marker,
        &a.home_age_group,
        &b.home_age_group,
        &a_ctx.home_branch,
        &b_ctx.home_branch,
        a_ctx.home_womens,
        b_ctx.home_womens,
    ) && side_ok(
        &a_ctx.away_gender,
        &b_ctx.away_gender,
        &a_ctx.away_age_marker,
        &b_ctx.away_age_marker,
        &a.away_age_group,
        &b.away_age_group,
        &a_ctx.away_branch,
        &b_ctx.away_branch,
        a_ctx.away_womens,
        b_ctx.away_womens,
    );
    let flipped = side_ok(
        &a_ctx.home_gender,
        &b_ctx.away_gender,
        &a_ctx.home_age_marker,
        &b_ctx.away_age_marker,
        &a.home_age_group,
        &b.away_age_group,
        &a_ctx.home_branch,
        &b_ctx.away_branch,
        a_ctx.home_womens,
        b_ctx.away_womens,
    ) && side_ok(
        &a_ctx.away_gender,
        &b_ctx.home_gender,
        &a_ctx.away_age_marker,
        &b_ctx.home_age_marker,
        &a.away_age_group,
        &b.home_age_group,
        &a_ctx.away_branch,
        &b_ctx.home_branch,
        a_ctx.away_womens,
        b_ctx.home_womens,
    );
    country_ok && (normal || flipped)
}

/// A névből kiolvasott korosztály-jelölő (`U17`, `U-17`, `U 17`), normalizálva.
fn age_marker(name: &str) -> Option<String> {
    let tokens: Vec<String> = normalize_name(name)
        .split(' ')
        .filter(|t| !t.is_empty())
        .map(str::to_string)
        .collect();
    for (i, token) in tokens.iter().enumerate() {
        let digits = if let Some(rest) = token.strip_prefix('u') {
            rest
        } else if token == "u" {
            tokens.get(i + 1).map(String::as_str).unwrap_or("")
        } else {
            continue;
        };
        if digits.chars().all(|c| c.is_ascii_digit()) && (1..=3).contains(&digits.len()) {
            return Some(digits.to_string());
        }
    }
    None
}

/// A branch-összehasonlítás csak akkor szigorú, ha a nevek nem mondanak
/// korosztályt (U17/U21 stb.); ilyenkor a név-jelölő az erősebb bizonyíték.
fn branch_compatible_marker(
    has_age_a: bool,
    has_age_b: bool,
    branch_a: &str,
    branch_b: &str,
) -> bool {
    if has_age_a && has_age_b {
        return true;
    }
    branch_a == branch_b
}

/// Két csapat korosztálya összeegyeztethető-e: erős név-jelölő esetén a
/// jelölők egyezése, egyébként az `age_group` oszlop.
fn age_compatible_marker(
    marker_a: Option<&str>,
    marker_b: Option<&str>,
    age_a: &str,
    age_b: &str,
) -> bool {
    // Ha csak az egyik oldal neve hordoz korosztály-jelölőt (pl. „Real Madrid"
    // vs „Real Madrid U19"), a másik oldal `age_group` mezőjének kell igazolnia
    // ugyanazt a korosztályt — különben felnőtt és utánpótlás meccs olvadna össze.
    let group_matches = |marker: &str, group: &str| {
        group.eq_ignore_ascii_case(marker)
            || group.eq_ignore_ascii_case(&format!("u{marker}"))
            || group.eq_ignore_ascii_case(&format!("under {marker}"))
    };
    match (marker_a, marker_b) {
        (Some(x), Some(y)) => x == y,
        (Some(x), None) => group_matches(x, age_b),
        (None, Some(y)) => group_matches(y, age_a),
        (None, None) => age_a == age_b,
    }
}

/// A név jelöli-e, hogy női csapat (`W`, `Women`, `női`, `femenine`).
fn name_marks_womens(name: &str) -> bool {
    normalize_name(name).split(' ').any(|token| {
        matches!(
            token,
            "w" | "women" | "woman" | "női" | "noi" | "femenine" | "feminine"
        )
    })
}

fn competition_country_key(code: &Option<String>) -> String {
    canonical_country_code(code.as_deref().unwrap_or_default())
}

/// Egyetlen meccssor betöltése a duplikátum-vizsgálathoz.
async fn match_row(pool: &PgPool, match_id: Uuid) -> Result<Option<DuplicateMatchRow>> {
    let sql = format!("{MATCH_ROW_SELECT} WHERE m.id = $1");
    let row = sqlx::query_as::<_, DuplicateMatchRow>(&sql)
        .bind(match_id)
        .fetch_optional(pool)
        .await?;
    Ok(row)
}

/// S37c: a név-variáns pár merge-elhető-e (a klasszikus `is_same_match`
/// helyett, amely azonos csapat-azonosítókat követel)?
///
/// Laza (kézi döntésű) ág: legfeljebb 12 órás kickoff-különbség, lazább
/// név-egyezés. `allow_cross_competition` esetén különböző verseny-entitás is
/// jöhet, de csak egyező normalizált ország + csapat-kontextus mellett.
pub async fn is_variant_same_match(
    pool: &PgPool,
    survivor: Uuid,
    duplicate: Uuid,
    allow_cross_competition: bool,
) -> Result<bool> {
    let Some(s) = match_row(pool, survivor).await? else {
        return Ok(false);
    };
    let Some(d) = match_row(pool, duplicate).await? else {
        return Ok(false);
    };
    Ok(variant_pair_mergeable(&s, &d, allow_cross_competition))
}

/// A párosítás idő-ablaka órában. Ha valamelyik sor `date_only`, a kickoff a
/// nap placeholder ideje (00:00 UTC), a valódi kezdéstől akár ~20 órára is
/// eshet — ilyenkor 36 óra a határ, hogy ugyanaz a fixture (két forrás, két
/// verseny-entitás alatt) még összekerüljön. A név- és verseny-ország-
/// egyezés továbbra is kötelező, ezért ez nem lazítja a valódi párosítást.
fn window_hours(precision_a: &str, precision_b: &str, hours: i64) -> i64 {
    if precision_a == "date_only" || precision_b == "date_only" {
        hours.max(36)
    } else {
        hours
    }
}

fn kickoff_within_window(s: &DuplicateMatchRow, d: &DuplicateMatchRow, hours: i64) -> bool {
    let limit = window_hours(&s.kickoff_precision, &d.kickoff_precision, hours);
    (s.kickoff_at - d.kickoff_at).num_minutes().abs() <= limit * 60
}

#[cfg(test)]
mod window_hours_tests {
    use super::window_hours;

    #[test]
    fn exact_rows_keep_their_window() {
        assert_eq!(window_hours("exact", "exact", 2), 2);
        assert_eq!(window_hours("exact", "exact", 12), 12);
    }

    #[test]
    fn date_only_rows_get_a_whole_day_window() {
        assert_eq!(window_hours("date_only", "exact", 2), 36);
        assert_eq!(window_hours("exact", "date_only", 12), 36);
        assert_eq!(window_hours("date_only", "date_only", 2), 36);
    }
}

fn variant_pair_mergeable(
    s: &DuplicateMatchRow,
    d: &DuplicateMatchRow,
    allow_cross_competition: bool,
) -> bool {
    if !competitions_compatible(s, d, allow_cross_competition) {
        return false;
    }
    if !kickoff_within_window(s, d, 12) {
        return false;
    }
    let same_teams = (s.home_team_id == d.home_team_id && s.away_team_id == d.away_team_id)
        || (s.home_team_id == d.away_team_id && s.away_team_id == d.home_team_id);
    if same_teams && s.competition_id != d.competition_id && allow_cross_competition {
        let flipped = s.home_team_id == d.away_team_id;
        // Tükrözött variáns: az áldozat eredménye elveszne — kézi döntés kell.
        return !(flipped && d.has_result && !s.has_result);
    }
    let normal = names_likely_same(&s.home_name, &d.home_name)
        && names_likely_same(&s.away_name, &d.away_name);
    let flipped = names_likely_same(&s.home_name, &d.away_name)
        && names_likely_same(&s.away_name, &d.home_name);
    if flipped && d.has_result && !s.has_result {
        // Tükrözött variáns: az áldozat eredménye elveszne — kézi döntés kell.
        return false;
    }
    normal || flipped
}

/// S37c szigorú pár: azonos kickoff (vagy pontosan 2 óra eltérés) ÉS a
/// korosztály-jelölés elhagyásával egyező nevek. A backfill csak ezt a fajtát
/// mergeli automatikusan; a 12 órás, lazább jelölést a `is_variant_same_match`
/// adja (kézi döntéshez).
pub async fn is_strict_variant_same_match(
    pool: &PgPool,
    survivor: Uuid,
    duplicate: Uuid,
    allow_cross_competition: bool,
) -> Result<bool> {
    let Some(s) = match_row(pool, survivor).await? else {
        return Ok(false);
    };
    let Some(d) = match_row(pool, duplicate).await? else {
        return Ok(false);
    };
    Ok(strict_variant_pair_mergeable(
        &s,
        &d,
        allow_cross_competition,
    ))
}

fn strict_variant_pair_mergeable(
    s: &DuplicateMatchRow,
    d: &DuplicateMatchRow,
    allow_cross_competition: bool,
) -> bool {
    if !competitions_compatible(s, d, allow_cross_competition) {
        return false;
    }
    // Azonos nap kell, és a kickoff legfeljebb 2 órával térhet el: a források
    // egy része nyáron is CEST-eltolást használt novemberben (mért adathiba a
    // 2026-11-17-es U17/U19 sorokon), mások 30-60 perces kerekítéssel adnak
    // kezdést (pl. egyiptomi kupa 16:00 vs 17:00 ugyanarra a fixture-re).
    // `date_only` sornál a placeholder kickoff miatt 36 óra az ablak.
    if !kickoff_within_window(s, d, 2) {
        return false;
    }
    let normal = names_strictly_same(&s.home_name, &d.home_name)
        && names_strictly_same(&s.away_name, &d.away_name);
    let flipped = names_strictly_same(&s.home_name, &d.away_name)
        && names_strictly_same(&s.away_name, &d.home_name);
    if flipped && d.has_result {
        // A tükrözött pár eredménye csak kézi döntéssel vihető át.
        return false;
    }
    normal || flipped
}

/// Mergelehető-e a pár (a túlélő és az áldozat)? Ugyanaz a nap/meccs.
pub async fn is_same_match(pool: &PgPool, survivor: Uuid, duplicate: Uuid) -> Result<bool> {
    let same: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1 FROM core.match s JOIN core.match d
              ON d.id = $2
             WHERE s.id = $1
               AND s.kickoff_at = d.kickoff_at
               AND (
                 (s.home_team_id = d.home_team_id AND s.away_team_id = d.away_team_id)
                 OR (
                   s.home_team_id = d.away_team_id
                   AND s.away_team_id = d.home_team_id
                   AND (
                     EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = s.id)
                     OR NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = d.id)
                   )
                 )
               )
         )",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(pool)
    .await?;
    Ok(same)
}

/// A megadott meccsre mutató aktív match-refek lezárása (`rejected`),
/// refenként `match_ref_close` audit-eseménnyel. Akkor kell, ha a meccs sora
/// törlődik: aktív, nem létező meccsre mutató híd nem maradhat.
/// Visszatérés: a lezárt refek száma.
pub async fn close_match_refs(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    reason: &str,
) -> Result<usize> {
    let rows: Vec<(Uuid, Uuid, String)> = sqlx::query_as(
        "UPDATE identity.source_entity_ref
            SET status = 'rejected'
          WHERE entity_kind = 'match' AND entity_id = $1 AND status = 'active'
         RETURNING id, source_id, source_entity_id",
    )
    .bind(match_id)
    .fetch_all(&mut **tx)
    .await?;

    for (ref_id, source_id, source_entity_id) in &rows {
        sqlx::query(
            "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
             VALUES ($1, 'cli', 'match_ref_close', 'source_entity_ref', $2, $3)",
        )
        .bind(Uuid::now_v7())
        .bind(ref_id)
        .bind(serde_json::json!({
            "match_id": match_id,
            "source_id": source_id,
            "source_entity_id": source_entity_id,
            "reason": reason,
        }))
        .execute(&mut **tx)
        .await?;
    }

    Ok(rows.len())
}

/// Az áldozat teljes sorainak archiválása (`ops.dedupe_archive`) majd a
/// merge + törlés egy tranzakcióban. Visszatérés: audit-id.
pub async fn merge_duplicate(
    pool: &PgPool,
    survivor: Uuid,
    duplicate: Uuid,
    note: &str,
) -> Result<Uuid> {
    // 0a. Őr: a túlélő nem lehet az áldozat. Ha a két id azonos, a lépések
    //     egymást írnák felül, a végén pedig a kanonikus sor tűnne el — ez a
    //     2026-12-08-i 22:39-es téves merge osztálya. Fail-closed: hiba.
    if survivor == duplicate {
        anyhow::bail!("a túlélő és az áldozat ugyanaz a meccs (survivor = duplicate)");
    }

    let mut tx = pool.begin().await?;

    // 0. Tükrözött pár: az eredmény/orientáció-érzékeny blokkok nem másolhatók.
    //    Elutasítás csak akkor, ha a túlélőnél nincs eredmény, az áldozatnál
    //    viszont van (különben az eredmény elveszne).
    let (mirrored, survivor_result, duplicate_result): (bool, bool, bool) = sqlx::query_as(
        "SELECT (s.home_team_id = d.away_team_id AND s.away_team_id = d.home_team_id),
                EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = s.id),
                EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = d.id)
           FROM core.match s, core.match d
          WHERE s.id = $1 AND d.id = $2",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(&mut *tx)
    .await?;
    if mirrored && duplicate_result && !survivor_result {
        anyhow::bail!("tükrözött pár: az áldozat eredménye elveszne (kézi döntés kell)");
    }

    // 1. Archívum (visszaállítási út): a törlendő sor és gyermekei JSONB-ben.
    sqlx::query(
        "INSERT INTO ops.dedupe_archive (id, merged_at, survivor_id, duplicate_id, note, payload)
         SELECT $1, now(), $2, $3, $4, jsonb_build_object(
            'match', (SELECT to_jsonb(m) FROM core.match m WHERE m.id = $3),
            'gate', (SELECT COALESCE(jsonb_agg(to_jsonb(g)), '[]'::jsonb)
                       FROM ops.publish_gate g WHERE g.match_id = $3),
            'result', (SELECT to_jsonb(r) FROM core.match_result r WHERE r.match_id = $3),
            'provenance', (SELECT COALESCE(jsonb_agg(to_jsonb(p)), '[]'::jsonb)
                             FROM fact.provenance p
                            WHERE p.subject_kind='match' AND p.subject_id=$3),
            'odds_snapshot', (SELECT COALESCE(jsonb_agg(to_jsonb(o)), '[]'::jsonb)
                                FROM fact.odds_snapshot o WHERE o.match_id=$3),
            'odds_quote', (SELECT COALESCE(jsonb_agg(to_jsonb(q)), '[]'::jsonb)
                             FROM fact.odds_quote q WHERE q.match_id=$3),
            'stats', (SELECT COALESCE(jsonb_agg(to_jsonb(s)), '[]'::jsonb)
                        FROM fact.match_stats s WHERE s.match_id=$3),
            'match_insight', (SELECT COALESCE(jsonb_agg(to_jsonb(mi)), '[]'::jsonb)
                                FROM fact.match_insight mi WHERE mi.match_id=$3),
            'source_ref', (SELECT COALESCE(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
                             FROM identity.source_entity_ref r
                            WHERE r.entity_kind = 'match' AND r.entity_id = $3)
         )",
    )
    .bind(Uuid::now_v7())
    .bind(survivor)
    .bind(duplicate)
    .bind(note)
    .execute(&mut *tx)
    .await?;

    // 2. Provenance átmozgatás: selected csak akkor, ha a túlélőnél az adott
    //    mezőn nincs még selected sor.
    sqlx::query(
        "INSERT INTO fact.provenance
           (subject_kind, subject_id, field_key, observation_id, is_selected,
            policy_version, valid_from, valid_to)
         SELECT p.subject_kind, $2, p.field_key, p.observation_id,
                p.is_selected AND NOT EXISTS (
                    SELECT 1 FROM fact.provenance s
                     WHERE s.subject_kind = p.subject_kind AND s.subject_id = $2
                       AND s.field_key = p.field_key AND s.is_selected),
                p.policy_version, p.valid_from, p.valid_to
           FROM fact.provenance p
          WHERE p.subject_kind = 'match' AND p.subject_id = $1
         ON CONFLICT (subject_kind, subject_id, field_key, observation_id) DO NOTHING",
    )
    .bind(duplicate)
    .bind(survivor)
    .execute(&mut *tx)
    .await?;

    // 3. Hiányzó eredmény pótlása a túlélőnél (tükrözött párnál nincs).
    if !mirrored {
        sqlx::query(
            "INSERT INTO core.match_result
           (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
            home_pens, away_pens, decided_by)
         SELECT $2, r.home_ft, r.away_ft, r.home_ht, r.away_ht, r.home_et,
                r.away_et, r.home_pens, r.away_pens, r.decided_by
           FROM core.match_result r
          WHERE r.match_id = $1
            AND NOT EXISTS (SELECT 1 FROM core.match_result s WHERE s.match_id = $2)
         ON CONFLICT (match_id) DO NOTHING",
        )
        .bind(duplicate)
        .bind(survivor)
        .execute(&mut *tx)
        .await?;
    }

    // 3b. Ha az áldozat lezárt volt, a túlélő státuszát is zárjuk le: enélkül
    //     a pótolt eredmény mellett „scheduled" státusz maradna, és a meccs
    //     lezárt eredmény nélküli sorok közé kerülne a listán.
    sqlx::query(
        "UPDATE core.match s SET status = d.status, updated_at = now()
         FROM core.match d
        WHERE s.id = $2 AND d.id = $1
          AND s.status IN ('scheduled', 'live', 'halftime')
          AND d.status IN ('finished', 'awarded')",
    )
    .bind(duplicate)
    .bind(survivor)
    .execute(&mut *tx)
    .await?;

    // 4. Odds-blokkok átmozgatása forrásonként (additívan): a túlélő meglévő
    //    forrás-snapshotjai maradnak, az áldozat többi forrása hozzáadódik —
    //    így a merge után két független forrás is jelen lehet (trust).
    if !mirrored {
        sqlx::query(
            "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count, trust_state)
             SELECT $2, o.source_id, o.captured_at, o.market_count, o.trust_state
               FROM fact.odds_snapshot o
              WHERE o.match_id = $1
             ON CONFLICT (match_id, source_id) DO NOTHING",
        )
        .bind(duplicate)
        .bind(survivor)
        .execute(&mut *tx)
        .await?;
        sqlx::query(
            "INSERT INTO fact.odds_quote
               (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             SELECT $2, q.source_id, q.bookmaker, q.market, q.outcome, q.line, q.phase, q.price
               FROM fact.odds_quote q
              WHERE q.match_id = $1
             ON CONFLICT DO NOTHING",
        )
        .bind(duplicate)
        .bind(survivor)
        .execute(&mut *tx)
        .await?;

        // 5. Hiányzó statisztika pótlása.
        sqlx::query(
            "INSERT INTO fact.match_stats
           (match_id, source_id, captured_at, home_shots, away_shots,
            home_shots_on_target, away_shots_on_target, home_corners, away_corners,
            home_yellow, away_yellow, home_red, away_red, home_fouls, away_fouls,
            home_xg, away_xg)
         SELECT $2, s.source_id, s.captured_at, s.home_shots, s.away_shots,
                s.home_shots_on_target, s.away_shots_on_target, s.home_corners,
                s.away_corners, s.home_yellow, s.away_yellow, s.home_red,
                s.away_red, s.home_fouls, s.away_fouls, s.home_xg, s.away_xg
           FROM fact.match_stats s
          WHERE s.match_id = $1
            AND NOT EXISTS (SELECT 1 FROM fact.match_stats t WHERE t.match_id = $2)
         ON CONFLICT (match_id, source_id) DO NOTHING",
        )
        .bind(duplicate)
        .bind(survivor)
        .execute(&mut *tx)
        .await?;
    }

    // 5b. S37c: a meccs-szintű forrás-hidak átkerülnek a túlélőhöz (az
    //     entitás-azonosító nem része a unique kulcsnak, ütközés nincs).
    sqlx::query(
        "UPDATE identity.source_entity_ref SET entity_id = $2
          WHERE entity_kind = 'match' AND entity_id = $1",
    )
    .bind(duplicate)
    .bind(survivor)
    .execute(&mut *tx)
    .await?;

    // 5c. Insight átmozgatás: a `fact.match_insight` FK-ja CASCADE, ezért az
    //     áldozat sora a meccs törlésével elveszne. Előbb átkerül a túlélőre;
    //     ha ott már van ugyanabból a forrásból, a meglévő marad (az áldozat
    //     példánya az archívumban megvan). Kivétel a `forebet` blokk: azt a
    //     forebet ingest külön írja, ezért ha a túlélőnél még nincs, az áldozat
    //     értéke kiegészíti (különben a forebet ref megmarad, de a blokk
    //     elveszne a kanonikus meccsről).
    sqlx::query(
        "INSERT INTO fact.match_insight
           (match_id, source_id, captured_at, preview_hu, prediction, h2h_streaks,
            standings, season_stats, injuries, fan_poll, odds_markets, venue_details,
            match_report_hu, forebet)
         SELECT $2, mi.source_id, mi.captured_at, mi.preview_hu, mi.prediction,
                mi.h2h_streaks, mi.standings, mi.season_stats, mi.injuries,
                mi.fan_poll, mi.odds_markets, mi.venue_details, mi.match_report_hu,
                mi.forebet
           FROM fact.match_insight mi
          WHERE mi.match_id = $1
         ON CONFLICT (match_id, source_id) DO UPDATE
            SET forebet = COALESCE(fact.match_insight.forebet, EXCLUDED.forebet)",
    )
    .bind(duplicate)
    .bind(survivor)
    .execute(&mut *tx)
    .await?;

    // 6. Az áldozat gyermeksorai: a publish_gate NEM kaszkádol, ezért
    //    explicit törlés (archívumban megvan); a maradék provenance is megy.
    //    Előbb a hiányzó napi gate-eket átvisszük a túlélőre: enélkül a merge
    //    után a túlélő kiesne a napi feedből (a gate a napra szól). A meglévő
    //    túlélő-gate-et nem írjuk felül (a withheld állapot fail-closed marad).
    sqlx::query(
        "INSERT INTO ops.publish_gate
           (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
         SELECT gen_random_uuid(), $2, g.publish_date, g.state, g.rule_set_version,
                g.blockers, g.evaluated_at
           FROM ops.publish_gate g
          WHERE g.match_id = $1
            AND NOT EXISTS (
                SELECT 1 FROM ops.publish_gate s
                 WHERE s.match_id = $2 AND s.publish_date = g.publish_date
            )",
    )
    .bind(duplicate)
    .bind(survivor)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM ops.publish_gate WHERE match_id = $1")
        .bind(duplicate)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM fact.provenance WHERE subject_kind = 'match' AND subject_id = $1")
        .bind(duplicate)
        .execute(&mut *tx)
        .await?;
    // 6b. Ha a túlélő korábban leállított duplikátum-placeholder volt, a merge
    //     után már ő a kanonikus sor: a leállított státusz és a tilalom-jelölés
    //     nem maradhat rajta, különben a behozott eredmény
    //     RESULT_STATUS_INVARIANT blokkerrel withheld lenne (mért: Čelik
    //     Zenica–BSK Banja Luka, Singapore W–Bangladesh Women, 2026-12-07).
    sqlx::query(
        "UPDATE core.match m
            SET status = d.status,
                duplicate_placeholder = false,
                updated_at = now()
           FROM core.match d
          WHERE m.id = $1 AND d.id = $2
            AND m.duplicate_placeholder AND m.status = 'canceled'
            AND NOT d.duplicate_placeholder AND d.status <> 'canceled'",
    )
    .bind(survivor)
    .bind(duplicate)
    .execute(&mut *tx)
    .await?;
    // 6c. Őr a törlés előtt: ha bármely aktív match-ref mégis az áldozatra
    //     mutat (az 5b áthelyezés után elvileg nem marad ilyen), azt nem
    //     hagyjuk lógva: lezárjuk, auditáltan. Így nem keletkezhet aktív,
    //     meccs nélküli híd a törléssel.
    close_match_refs(&mut tx, duplicate, "merge: az áldozat meccs törlése").await?;

    // 6d. Az áldozat meccs törlésével a hozzá tartozó fact.conflict sorok sem
    //     maradhatnak unresolved (a táblában nincs FK a match-re, így örökösen
    //     nyitva maradnának). Automatikus lezárás, auditált módon.
    sqlx::query(
        "UPDATE fact.conflict
            SET status='resolved_auto',
                resolved_at=now(),
                resolution_reason='a duplikátum meccs törölve (dedupe merge)'
          WHERE subject_kind='match'
            AND subject_id=$1
            AND status='unresolved'",
    )
    .bind(duplicate)
    .execute(&mut *tx)
    .await?;

    sqlx::query("DELETE FROM core.match WHERE id = $1")
        .bind(duplicate)
        .execute(&mut *tx)
        .await?;

    // 7. Audit.
    let audit_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
         VALUES ($1, 'cli', 'match_dedupe_merge', 'match', $2, $3)",
    )
    .bind(audit_id)
    .bind(survivor)
    .bind(serde_json::json!({ "duplicate_id": duplicate, "note": note }))
    .execute(&mut *tx)
    .await?;

    tx.commit().await?;
    let _ = crate::repositories::integrity::mark_integrity_cache_stale(pool).await;
    Ok(audit_id)
}

// ---------------------------------------------------------------------------
// S26 — Fixture-szintű rekonciliáció: azonos verseny + szezon + csapat-pár +
// UTC-nap, de eltérő kickoff (a v1 import és a footballdata backfill párhuzamos
// sorai). A kulcs szándékosan nem tartalmaz kickoffot; az auto-merge őr az
// orientáció-helyes eredmény-egyezés (vagy az egyik eredmény hiánya).
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, serde::Serialize, sqlx::FromRow)]
pub struct FixtureMatchRow {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub season_id: Uuid,
    pub season_label: String,
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub home_name: String,
    pub away_name: String,
    pub kickoff_at: DateTime<Utc>,
    pub created_at: DateTime<Utc>,
    pub provenance_count: i64,
    pub has_result: bool,
    pub has_odds: bool,
    pub gate_state: Option<String>,
    /// A provenance-láncon keresztüli forrás-kódok (vesszővel), a túlélő-
    /// prioritáshoz (footballdata > v1-import).
    pub source_codes: String,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
    pub kickoff_precision: String,
}

/// Fixture-túlélő prioritás (nagyobb = jobb túlélő): eredmény, pontos
/// kickoff (a `date_only` placeholder csak végső esetben maradjon meg),
/// footballdata-forrás, odds, provenance-szám, végül a legkorábbi sor.
fn fixture_survivor_key(
    m: &FixtureMatchRow,
) -> (
    bool,
    bool,
    bool,
    bool,
    i64,
    std::cmp::Reverse<DateTime<Utc>>,
) {
    (
        m.has_result,
        m.kickoff_precision != "date_only",
        m.source_codes.split(',').any(|c| c == "footballdata"),
        m.has_odds,
        m.provenance_count,
        std::cmp::Reverse(m.created_at),
    )
}

/// Kiválasztja a fixture-csoport túlélő sorát. A korábbi `created_at`-alapú
/// döntés megtartotta a v1 `date_only` placeholder sort a pontosabb research
/// sor helyett; itt a pontos kickoff (és az eredmény) előbbre kerül.
pub fn select_fixture_survivor(matches: &[FixtureMatchRow]) -> Option<&FixtureMatchRow> {
    matches.iter().max_by_key(|m| fixture_survivor_key(m))
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct FixtureGroup {
    pub key: String,
    pub matches: Vec<FixtureMatchRow>,
}

/// Fixture-szintű duplikált csoportok (competition + season + csapat-pár +
/// UTC-nap). Opcionális dátumtartomány és verseny-név szűrő.
pub async fn duplicate_fixture_groups(
    pool: &PgPool,
    from: Option<chrono::NaiveDate>,
    to: Option<chrono::NaiveDate>,
    competition: Option<&str>,
) -> Result<Vec<FixtureGroup>> {
    let rows = sqlx::query_as::<_, FixtureMatchRow>(
        "WITH keyed AS (
            SELECT m.id, m.competition_id, m.season_id, m.home_team_id, m.away_team_id,
                   m.kickoff_at, m.created_at, m.kickoff_precision,
                   LEAST(m.home_team_id, m.away_team_id) AS lo,
                   GREATEST(m.home_team_id, m.away_team_id) AS hi,
                   (m.kickoff_at AT TIME ZONE 'UTC')::date AS kd
              FROM core.match m
             -- A nap-szűrő szándékosan ITT van, nem kívül: egy duplikátum-
             -- csoport minden tagja ugyanarra a UTC-napra esik, ezért a
             -- beszűkítés szemantikailag azonos, viszont az idx_match_kickoff
             -- indexre támaszkodhat (a korábbi változat minden tickben az
             -- egész core.match-et aggregálta: ~1,5 s / hívás).
             WHERE ($1::date IS NULL
                    OR m.kickoff_at >= (($1::date)::timestamp AT TIME ZONE 'UTC'))
               AND ($2::date IS NULL
                    OR m.kickoff_at < ((($2::date + 1))::timestamp AT TIME ZONE 'UTC'))
               -- S319: csak élő sor lehet fixture-duplikátum jelölt. A
               -- canceled sor leállított/elmaradt meccs, a placeholder
               -- archivált duplikátum; egyiket sem szabad túlélőként
               -- megtartani vagy élő sorral összeolvasztani.
               AND m.status <> 'canceled'
               AND NOT m.duplicate_placeholder
        ),
        grp AS (
            -- S97b: a szezon NEM része a duplikátum-kulcsnak. Ugyanaz a
            -- verseny + csapatpár + UTC-nap nem lehet két külön szezonban
            -- valódi (a szezon-eltérés jellemzően forrás-hiba, pl. a másik
            -- forrás más season_id-t oldott fel ugyanarra a fixture-re).
            SELECT competition_id, lo, hi, kd
              FROM keyed
             GROUP BY 1, 2, 3, 4
            HAVING count(*) > 1
        )
        SELECT k.id AS match_id, k.competition_id, c.name AS competition_name,
               k.season_id, s.label AS season_label,
               k.home_team_id, k.away_team_id, h.name AS home_name, a.name AS away_name,
               k.kickoff_at, k.created_at, k.kickoff_precision,
               (SELECT count(*) FROM fact.provenance p
                 WHERE p.subject_kind = 'match' AND p.subject_id = k.id)::bigint AS provenance_count,
               EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = k.id) AS has_result,
               EXISTS (SELECT 1 FROM fact.odds_snapshot o WHERE o.match_id = k.id) AS has_odds,
               g.state AS gate_state,
               COALESCE((SELECT string_agg(DISTINCT src.code, ',' ORDER BY src.code)
                           FROM fact.provenance p
                           JOIN stage.observation o ON o.id = p.observation_id
                           JOIN ops.source src ON src.id = o.source_id
                          WHERE p.subject_kind = 'match' AND p.subject_id = k.id), '') AS source_codes,
               r.home_ft, r.away_ft
          FROM keyed k
          JOIN grp ON grp.competition_id = k.competition_id
                  AND grp.lo = k.lo AND grp.hi = k.hi AND grp.kd = k.kd
          JOIN core.competition c ON c.id = k.competition_id
          JOIN core.season s ON s.id = k.season_id
          JOIN core.team h ON h.id = k.home_team_id
          JOIN core.team a ON a.id = k.away_team_id
          LEFT JOIN core.match_result r ON r.match_id = k.id
          LEFT JOIN LATERAL (
              SELECT state FROM ops.publish_gate
               WHERE match_id = k.id ORDER BY publish_date DESC LIMIT 1
          ) g ON true
         WHERE ($1::date IS NULL OR k.kd >= $1)
           AND ($2::date IS NULL OR k.kd <= $2)
           AND ($3::text IS NULL OR c.name = $3)
         ORDER BY k.kd, c.name, s.label, h.name, a.name, k.created_at",
    )
    .bind(from)
    .bind(to)
    .bind(competition)
    .fetch_all(pool)
    .await?;

    let mut order: Vec<String> = Vec::new();
    let mut by_key: std::collections::HashMap<String, Vec<FixtureMatchRow>> =
        std::collections::HashMap::new();
    for row in rows {
        let (lo, hi) = if row.home_team_id < row.away_team_id {
            (row.home_team_id, row.away_team_id)
        } else {
            (row.away_team_id, row.home_team_id)
        };
        let key = format!(
            "{}|{}|{}|{}",
            row.competition_id,
            lo,
            hi,
            row.kickoff_at.date_naive()
        );
        if !by_key.contains_key(&key) {
            order.push(key.clone());
        }
        by_key.entry(key).or_default().push(row);
    }
    let groups = order
        .into_iter()
        .map(|key| FixtureGroup {
            matches: by_key.remove(&key).unwrap_or_default(),
            key,
        })
        .collect();
    Ok(groups)
}

/// Auto-merge őr fixture-párra: azonos verseny/csapat-pár/UTC-nap,
/// AZONOS orientáció (tükrözött pár → false, kézi döntés), és az eredmények
/// egyeznek vagy az egyik hiányzik. Eltérő eredmény → false (fail-closed).
///
/// S97b/S319: a szezon szándékosan NEM része az azonosságnak — ugyanaz a
/// verseny + csapatpár + UTC-nap nem lehet két külön szezonban valódi, a
/// season_id eltérés forrás-feloldási hiba. A csoportosító kulcs is így
/// számol; korábban az őr emiatt utasította el a valódi párokat (mért:
/// ~400 pár a 2026-os fixture-dedupe körben).
pub async fn is_same_fixture(pool: &PgPool, survivor: Uuid, duplicate: Uuid) -> Result<bool> {
    let same: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1
              FROM core.match s
              JOIN core.match d ON d.id = $2
              LEFT JOIN core.match_result rs ON rs.match_id = s.id
              LEFT JOIN core.match_result rd ON rd.match_id = d.id
             WHERE s.id = $1
               AND s.competition_id = d.competition_id
               AND (s.kickoff_at AT TIME ZONE 'UTC')::date = (d.kickoff_at AT TIME ZONE 'UTC')::date
               AND s.home_team_id = d.home_team_id
               AND s.away_team_id = d.away_team_id
               AND (rs.match_id IS NULL OR rd.match_id IS NULL
                    OR (rs.home_ft IS NOT DISTINCT FROM rd.home_ft
                        AND rs.away_ft IS NOT DISTINCT FROM rd.away_ft))
        )",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(pool)
    .await?;
    Ok(same)
}

/// S97b: azonos pillanatú fixture-azonosság — ugyanaz a verseny, ugyanaz a
/// csapatpár ugyanabban az irányban, PONTOSAN ugyanabban a kickoff-pillanatban,
/// és egyező (vagy az egyik oldalon hiányzó) eredmény. A szezont szándékosan
/// nem nézi: két szezon nem játszhatja ugyanazt a meccset ugyanabban a
/// pillanatban, ezért az eltérő `season_id` forrás-feloldási hiba, nem valódi
/// különbség. Ellentétes orientáció (tükrözött pár) továbbra sem megy át.
pub async fn is_same_instant_fixture(
    pool: &PgPool,
    survivor: Uuid,
    duplicate: Uuid,
) -> Result<bool> {
    let same: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1
              FROM core.match s
              JOIN core.match d ON d.id = $2
              LEFT JOIN core.match_result rs ON rs.match_id = s.id
              LEFT JOIN core.match_result rd ON rd.match_id = d.id
             WHERE s.id = $1
               AND s.competition_id = d.competition_id
               AND s.kickoff_at = d.kickoff_at
               AND s.home_team_id = d.home_team_id
               AND s.away_team_id = d.away_team_id
               AND (rs.match_id IS NULL OR rd.match_id IS NULL
                    OR (rs.home_ft IS NOT DISTINCT FROM rd.home_ft
                        AND rs.away_ft IS NOT DISTINCT FROM rd.away_ft))
        )",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(pool)
    .await?;
    Ok(same)
}

/// Felülvizsgált kockázatos párok azonossága: verseny+szezon+csapat-pár+UTC-nap,
/// eredmény-őr nélkül. Csak akkor használandó, ha a túlélő eredményét külső
/// bizonyíték igazolta (a hívó `--review-note` indoklást ír az archívumba).
pub async fn same_fixture_identity(pool: &PgPool, survivor: Uuid, duplicate: Uuid) -> Result<bool> {
    let same: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1 FROM core.match s JOIN core.match d ON d.id=$2
             WHERE s.id=$1
               AND s.competition_id=d.competition_id
               AND s.season_id=d.season_id
               AND (s.kickoff_at AT TIME ZONE 'UTC')::date=(d.kickoff_at AT TIME ZONE 'UTC')::date
               AND s.home_team_id=d.home_team_id
               AND s.away_team_id=d.away_team_id
        )",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(pool)
    .await?;
    Ok(same)
}

/// Dátumon átnyúló, felülvizsgált fixture-pár azonossága: verseny+szezon+
/// csapat-pár, UTC-nap nélkül. Kizárólag akkor használandó, ha a két időpont
/// 24 órán belül van és a review bizonyítja a halasztást (a CLI a jegyzetet
/// az archívumba írja).
pub async fn same_fixture_identity_any_day(
    pool: &PgPool,
    survivor: Uuid,
    duplicate: Uuid,
) -> Result<bool> {
    let same: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1 FROM core.match s JOIN core.match d ON d.id=$2
             WHERE s.id=$1
               AND s.competition_id=d.competition_id
               AND s.season_id=d.season_id
               AND s.home_team_id=d.home_team_id
               AND s.away_team_id=d.away_team_id
               AND abs(extract(epoch FROM (s.kickoff_at - d.kickoff_at))) < 86400
        )",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(pool)
    .await?;
    Ok(same)
}

// ---------------------------------------------------------------------------
// S319b — dátumon átnyúló (24 órán belüli) fixture-duplikátumok
// ---------------------------------------------------------------------------
//
// A források eltérő dátum-pontossággal dolgoznak: a v1-import sokszor csak a
// HELYI dátumot ismeri (date_only, 14:00/00:00 UTC placeholder idővel), a
// research sor a pontos UTC-kickoffot. Amerikai/ázsiai esti meccseknél a két
// dátum egy UTC-nappal elcsúszik, ezért a nap-kulcsú csoportosítás nem látja
// őket — a duplikátum a naptárban két egymást követő napon jelenik meg.

/// Egy dátumon átnyúló duplikátum-pár egy oldala.
#[derive(Debug, Clone, serde::Serialize)]
pub struct StraddlingSide {
    pub match_id: Uuid,
    pub kickoff_at: DateTime<Utc>,
    pub kickoff_precision: String,
    pub status: String,
    pub created_at: DateTime<Utc>,
    pub provenance_count: i64,
    pub source_codes: String,
    pub gate_state: Option<String>,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
}

impl StraddlingSide {
    /// Csak akkor van eredmény, ha mindkét félidő-érték megvan.
    pub fn has_result(&self) -> bool {
        self.home_ft.is_some() && self.away_ft.is_some()
    }
}

/// Azonos verseny + csapatpár + orientáció, 24 órán belüli kickoff, DE eltérő
/// UTC-nap. Az `earlier` a korábbi kickoffú sor.
#[derive(Debug, Clone, serde::Serialize)]
pub struct StraddlingFixturePair {
    pub competition_name: String,
    pub home_name: String,
    pub away_name: String,
    pub earlier: StraddlingSide,
    pub later: StraddlingSide,
    pub mirrored: bool,
}

#[derive(sqlx::FromRow)]
struct StraddlingFlatRow {
    competition_name: String,
    home_name: String,
    away_name: String,
    mirrored: bool,
    a_id: Uuid,
    a_kickoff: DateTime<Utc>,
    a_precision: String,
    a_status: String,
    a_created: DateTime<Utc>,
    a_sources: String,
    a_prov: i64,
    a_gate: Option<String>,
    a_home_ft: Option<i16>,
    a_away_ft: Option<i16>,
    b_id: Uuid,
    b_kickoff: DateTime<Utc>,
    b_precision: String,
    b_status: String,
    b_created: DateTime<Utc>,
    b_sources: String,
    b_prov: i64,
    b_gate: Option<String>,
    b_home_ft: Option<i16>,
    b_away_ft: Option<i16>,
}

/// Dátumon átnyúló, élő fixture-duplikátum párok. Csak élő sorok (nem
/// leállított, nem archivált placeholder), és csak 24 órán belüli, de más
/// UTC-napra eső kickoffok.
pub async fn straddling_fixture_pairs(
    pool: &PgPool,
    from: Option<chrono::NaiveDate>,
    to: Option<chrono::NaiveDate>,
) -> Result<Vec<StraddlingFixturePair>> {
    let rows = sqlx::query_as::<_, StraddlingFlatRow>(
        "WITH live AS (
            SELECT m.id, m.competition_id, m.home_team_id, m.away_team_id,
                   m.kickoff_at, m.kickoff_precision, m.status, m.created_at,
                   LEAST(m.home_team_id, m.away_team_id) AS lo,
                   GREATEST(m.home_team_id, m.away_team_id) AS hi,
                   (m.kickoff_at AT TIME ZONE 'UTC')::date AS kd
              FROM core.match m
             WHERE m.status <> 'canceled'
               AND NOT m.duplicate_placeholder
               AND ($1::date IS NULL
                    OR (m.kickoff_at AT TIME ZONE 'UTC')::date >= ($1::date - 1))
               AND ($2::date IS NULL
                    OR (m.kickoff_at AT TIME ZONE 'UTC')::date <= ($2::date + 1))
         )
         SELECT c.name AS competition_name, th.name AS home_name, ta.name AS away_name,
                (a.home_team_id = b.away_team_id
                 AND a.away_team_id = b.home_team_id) AS mirrored,
                a.id AS a_id, a.kickoff_at AS a_kickoff,
                a.kickoff_precision AS a_precision, a.status AS a_status,
                a.created_at AS a_created,
                COALESCE((SELECT string_agg(DISTINCT src.code, ',' ORDER BY src.code)
                            FROM fact.provenance p
                            JOIN stage.observation o ON o.id = p.observation_id
                            JOIN ops.source src ON src.id = o.source_id
                           WHERE p.subject_kind = 'match' AND p.subject_id = a.id), '') AS a_sources,
                (SELECT count(*) FROM fact.provenance p
                  WHERE p.subject_kind = 'match' AND p.subject_id = a.id)::bigint AS a_prov,
                (SELECT g.state FROM ops.publish_gate g WHERE g.match_id = a.id
                  ORDER BY g.publish_date DESC LIMIT 1) AS a_gate,
                ra.home_ft AS a_home_ft, ra.away_ft AS a_away_ft,
                b.id AS b_id, b.kickoff_at AS b_kickoff,
                b.kickoff_precision AS b_precision, b.status AS b_status,
                b.created_at AS b_created,
                COALESCE((SELECT string_agg(DISTINCT src.code, ',' ORDER BY src.code)
                            FROM fact.provenance p
                            JOIN stage.observation o ON o.id = p.observation_id
                            JOIN ops.source src ON src.id = o.source_id
                           WHERE p.subject_kind = 'match' AND p.subject_id = b.id), '') AS b_sources,
                (SELECT count(*) FROM fact.provenance p
                  WHERE p.subject_kind = 'match' AND p.subject_id = b.id)::bigint AS b_prov,
                (SELECT g.state FROM ops.publish_gate g WHERE g.match_id = b.id
                  ORDER BY g.publish_date DESC LIMIT 1) AS b_gate,
                rb.home_ft AS b_home_ft, rb.away_ft AS b_away_ft
           FROM live a
           JOIN live b
             ON b.competition_id = a.competition_id
            AND b.lo = a.lo AND b.hi = a.hi
            AND b.kickoff_at > a.kickoff_at
            AND b.kickoff_at - a.kickoff_at < interval '24 hours'
            AND b.kd <> a.kd
           JOIN core.competition c ON c.id = a.competition_id
           JOIN core.team th ON th.id = a.home_team_id
           JOIN core.team ta ON ta.id = a.away_team_id
           LEFT JOIN core.match_result ra ON ra.match_id = a.id
           LEFT JOIN core.match_result rb ON rb.match_id = b.id
          ORDER BY a.kickoff_at, c.name",
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await?;

    Ok(rows
        .into_iter()
        .map(|r| StraddlingFixturePair {
            competition_name: r.competition_name,
            home_name: r.home_name,
            away_name: r.away_name,
            mirrored: r.mirrored,
            earlier: StraddlingSide {
                match_id: r.a_id,
                kickoff_at: r.a_kickoff,
                kickoff_precision: r.a_precision,
                status: r.a_status,
                created_at: r.a_created,
                provenance_count: r.a_prov,
                source_codes: r.a_sources,
                gate_state: r.a_gate,
                home_ft: r.a_home_ft,
                away_ft: r.a_away_ft,
            },
            later: StraddlingSide {
                match_id: r.b_id,
                kickoff_at: r.b_kickoff,
                kickoff_precision: r.b_precision,
                status: r.b_status,
                created_at: r.b_created,
                provenance_count: r.b_prov,
                source_codes: r.b_sources,
                gate_state: r.b_gate,
                home_ft: r.b_home_ft,
                away_ft: r.b_away_ft,
            },
        })
        .collect())
}

/// Dátumon átnyúló (24 órán belüli) duplikátum-pár biztonsági őre. Akkor igaz,
/// ha azonos verseny + csapatpár + orientáció, a kickoff 24 órán belül van,
/// mindkét sor él, ÉS az eredmények nem mondanak ellent:
///   * mindkettőnek van eredménye és azonos, vagy
///   * csak az egyiknek van eredménye, a másik date_only (durva dátum), vagy
///   * egyiknek sincs eredménye.
///
/// A szezon szándékosan nem feltétel (S97b/S319): az eltérő season_id
/// forrás-feloldási hiba, nem valódi különbség.
pub async fn same_fixture_any_day(pool: &PgPool, survivor: Uuid, duplicate: Uuid) -> Result<bool> {
    let same: bool = sqlx::query_scalar(
        "SELECT EXISTS(
            SELECT 1
              FROM core.match s
              JOIN core.match d ON d.id = $2
              LEFT JOIN core.match_result rs ON rs.match_id = s.id
              LEFT JOIN core.match_result rd ON rd.match_id = d.id
             WHERE s.id = $1
               AND s.competition_id = d.competition_id
               AND s.home_team_id = d.home_team_id
               AND s.away_team_id = d.away_team_id
               AND s.status <> 'canceled' AND d.status <> 'canceled'
               AND NOT s.duplicate_placeholder AND NOT d.duplicate_placeholder
               AND s.kickoff_at <> d.kickoff_at
               AND abs(extract(epoch FROM (s.kickoff_at - d.kickoff_at))) < 86400
               AND (
                 (rs.match_id IS NOT NULL AND rd.match_id IS NOT NULL
                  AND rs.home_ft IS NOT DISTINCT FROM rd.home_ft
                  AND rs.away_ft IS NOT DISTINCT FROM rd.away_ft)
                 OR (rs.match_id IS NULL AND rd.match_id IS NULL)
                 OR (rs.match_id IS NOT NULL AND rd.match_id IS NULL
                     AND d.kickoff_precision = 'date_only')
                 OR (rs.match_id IS NULL AND rd.match_id IS NOT NULL
                     AND s.kickoff_precision = 'date_only')
               )
        )",
    )
    .bind(survivor)
    .bind(duplicate)
    .fetch_one(pool)
    .await?;
    Ok(same)
}
// ---------------------------------------------------------------------------
// S96 — cross-source csapatnév-változat duplikátumok (bizonyíték-alapú)
// ---------------------------------------------------------------------------
//
// A kézi S96-takarítás automatizálása: ugyanaz a valós meccs két forrásból
// eltérő csapatnévvel (pl. „FC Cologne” / „FC Koln”) két kanonikus sorként él.
// Bizonyíték-szabály:
//   1. pontos `kickoff_at`-egyezés, azonos `fold_name(competition.name)`, azonos
//      `status` és azonos eredmény (mindkettő NULL, vagy ugyanaz a home/away FT),
//      valamint legalább az egyik soron provenance > 0;
//   2. az egyik oldalon (home vagy away) AZONOS csapat-entitás a horgony, a
//      másik oldalon eltérő entitások, amelyek foldolt nevének hasonlósága
//      legalább `min_similarity`, és a kontextusuk (country_id, gender,
//      age_group, branch) azonos;
//   3. a két oldal-hasonlóság maximuma >= 0.99 („az egyik név gyakorlatilag
//      azonos”). A horgony-oldal azonos entitás, tehát a neve is azonos, így a
//      horgony-oldali hasonlóság 1.0 — a szigorítás e mellett automatikusan
//      teljesül, és akkor véd, ha a horgony-kikötést később valaki név-egyezésre
//      lazítja. A névváltozat oldalára SZÁNDÉKOSAN nem tesszük: egy valódi pár
//      (FC Cologne / FC Koln) foldolt hasonlósága csak ~0.67, a 0.99 ott minden
//      valódi találatot kizárna.
//
// A hamis pozitívok (azonos kickoffú, de VALÓBAN különböző meccsek: U17-torna
// különböző mérkőzései, Serie D más párosai) elleni fő védelem a kötelező
// azonos csapat-entitás horgony: egy csapat ugyanabban a pillanatban nem
// játszhat két különböző meccset, ezért a horgony + pontos kickoff + azonos
// verseny/eredmény együtt már bizonyíték. A név-hasonlóság csak a névváltozat
// azonosítására kell, nem a meccs-identitás bizonyítására.
//
// S97 — MÁSODIK bizonyíték-osztály („same-instant twin fixture”): amikor a két
// forrás TELJESEN más nevet használ ugyanarra a klubra (pl. „Vegalta Sendai W”
// / „Mynavi Sendai Ladies (W)”), a név-hasonlóság a küszöb alatt marad, a
// fixture mégis ugyanaz. Feltétel: azonos `competition_id`, azonos `kickoff_at`
// ÉS mindkét soron `kickoff_precision='exact'`, pontosan az egyik oldalon azonos
// csapat-entitás, azonos `status` és azonos FT-eredmény (mindkettő NULL is
// azonosnak számít; ha csak az egyiknek van eredménye, NEM twin), valamint a
// két eltérő csapat-entitás még nincs egymásba merge-elve (ezt a row-SELECT
// `merged_into_id IS NULL` szűrője garantálja). Ez az osztály SZÁNDÉKOSAN
// független a név-hasonlóságtól és a csapat-kontextustól: a fixture-identitást
// a közös pillanat + közös ellenfél bizonyítja. Ilyenkor CSAK a fixture merge-
// elődik (`merge_duplicate`); a csapat-entitások külön maradnak (AGENTS.md:
// automatikus fuzzy entitás-összevonás tilos).

/// A csapatnév-fold a cross-source hasonlósághoz: ékezet- és írásjel-mentes,
/// kisbetűs, a női jelölőktől („(W)”, „women”, „női”) megtisztított alak.
///
/// A fold a `fold_keep_separators`-ra épül (ugyanaz a karaktertábla, mint az
/// exact kulcsnál), majd minden nem alfanumerikus karaktert szóközzé alakít, a
/// női jelölő tokeneket eldobja, végül szóköz nélkül fűzi össze. Így
/// „Deportivo de A Coruña (W)” és „Deportivo de A Coruna W” ugyanaz lesz.
pub fn fold_team_name(name: &str) -> String {
    let folded: String = fold_keep_separators(name)
        .chars()
        .map(|c| if c.is_alphanumeric() { c } else { ' ' })
        .collect();
    let mut tokens: Vec<&str> = folded.split_whitespace().collect();
    // A „(W)”/„ W” toldalék a név végén: csak a záró „w” tokent dobjuk el, hogy
    // a „W Connection” típusú klubnevek elejét ne csonkítsuk.
    if tokens.last() == Some(&"w") {
        tokens.pop();
    }
    tokens
        .into_iter()
        .filter(|token| {
            !matches!(
                *token,
                "women" | "womans" | "woman" | "womens" | "noi" | "noei"
            )
        })
        .collect::<Vec<_>>()
        .join("")
}

/// difflib-jellegű normalizált hasonlóság: `2 * LCS / (|a| + |b|)`.
///
/// Az LCS-alapú arány azért jobb itt, mint a Levenshtein `1 - dist/max(len)`,
/// mert a valódi forrás-névváltozatok gyakran toldalékoltak („Sogdiana” /
/// „Sogdiyona Jizzax”), és a beszúrásokat nem bünteti olyan szigorúan.
pub fn team_name_similarity(a: &str, b: &str) -> f64 {
    let a: Vec<char> = a.chars().collect();
    let b: Vec<char> = b.chars().collect();
    if a.is_empty() && b.is_empty() {
        return 1.0;
    }
    if a.is_empty() || b.is_empty() {
        return 0.0;
    }
    let lcs = longest_common_subsequence(&a, &b);
    (2.0 * lcs as f64) / ((a.len() + b.len()) as f64)
}

/// Két nyers csapatnév foldolt hasonlósága.
pub fn fold_name_similarity(a: &str, b: &str) -> f64 {
    team_name_similarity(&fold_team_name(a), &fold_team_name(b))
}

fn longest_common_subsequence(a: &[char], b: &[char]) -> usize {
    // Gördülő sor: O(min(|a|,|b|)) memória.
    let (short, long) = if a.len() <= b.len() { (a, b) } else { (b, a) };
    let mut prev = vec![0usize; short.len() + 1];
    let mut cur = vec![0usize; short.len() + 1];
    for &ch in long {
        for (j, &other) in short.iter().enumerate() {
            cur[j + 1] = if ch == other {
                prev[j] + 1
            } else {
                prev[j + 1].max(cur[j])
            };
        }
        std::mem::swap(&mut prev, &mut cur);
    }
    prev[short.len()]
}

/// A csoport névváltozat-oldala: melyik oldalon tér el a két csapat.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
pub enum AliasTeamSide {
    Home,
    Away,
}

impl AliasTeamSide {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Home => "home",
            Self::Away => "away",
        }
    }
}

/// A cross-source páros bizonyíték-osztálya.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub enum CrossSourceAliasEvidence {
    /// A mai (S96) szabály: a két eltérő csapatnév foldolt hasonlósága eléri a
    /// küszöböt, és a csapat-kontextus is egyezik. Ilyenkor a csapat-entitás és
    /// a fixture is merge-elődik.
    NameSimilarity,
    /// S97 same-instant twin fixture: a név-hasonlóságtól független, strukturális
    /// bizonyíték. Ilyenkor CSAK a fixture merge-elődik.
    SameInstantTwin,
}

impl CrossSourceAliasEvidence {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::NameSimilarity => "name_similarity",
            Self::SameInstantTwin => "same_instant_twin",
        }
    }

    /// Csak a név-hasonlóság-úton olvasztjuk össze a csapat-entitást; a
    /// twin-osztály szándékosan nem (fuzzy entitás-merge tilos).
    pub fn merges_team_entity(self) -> bool {
        matches!(self, Self::NameSimilarity)
    }
}

/// Egy meccs bizonyíték-sora a cross-source alias-kereséshez (a csapatok
/// entitás-azonosítójával és kontextusával együtt).
#[derive(Debug, Clone, serde::Serialize, sqlx::FromRow)]
pub struct CrossSourceMatchRow {
    pub match_id: Uuid,
    pub competition_id: Uuid,
    pub competition_name: String,
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub home_entity_id: Uuid,
    pub away_entity_id: Uuid,
    pub home_name: String,
    pub away_name: String,
    pub home_country_id: Option<Uuid>,
    pub away_country_id: Option<Uuid>,
    pub home_gender: String,
    pub away_gender: String,
    pub home_age_group: String,
    pub away_age_group: String,
    pub home_branch: String,
    pub away_branch: String,
    pub kickoff_at: DateTime<Utc>,
    /// `exact` vagy `date_only`; a same-instant twin bizonyíték csak `exact`-nál él.
    pub kickoff_precision: String,
    pub status: String,
    pub created_at: DateTime<Utc>,
    pub provenance_count: i64,
    pub home_ft: Option<i16>,
    pub away_ft: Option<i16>,
}

impl CrossSourceMatchRow {
    fn entity_id_on(&self, side: AliasTeamSide) -> Uuid {
        match side {
            AliasTeamSide::Home => self.home_entity_id,
            AliasTeamSide::Away => self.away_entity_id,
        }
    }

    fn name_on(&self, side: AliasTeamSide) -> &str {
        match side {
            AliasTeamSide::Home => &self.home_name,
            AliasTeamSide::Away => &self.away_name,
        }
    }
}

/// Egy cross-source névváltozat-duplikátum csoport: a túlélő és az áldozat
/// meccs, valamint a névváltozat oldala és hasonlósága.
#[derive(Debug, Clone, serde::Serialize)]
pub struct CrossSourceAliasGroup {
    pub kickoff_at: DateTime<Utc>,
    pub competition_name: String,
    pub status: String,
    pub similarity: f64,
    pub side: AliasTeamSide,
    /// S97: melyik bizonyíték-osztály fogta össze a csoportot.
    pub evidence: CrossSourceAliasEvidence,
    pub survivor: CrossSourceMatchRow,
    pub duplicate: CrossSourceMatchRow,
}

impl CrossSourceAliasGroup {
    /// A névváltozat-oldali csapat, amelyik marad (a túlélő meccs csapata).
    pub fn survivor_team_entity_id(&self) -> Uuid {
        self.survivor.entity_id_on(self.side)
    }

    /// A névváltozat-oldali csapat, amelyik beolvad (az áldozat meccs csapata).
    pub fn duplicate_team_entity_id(&self) -> Uuid {
        self.duplicate.entity_id_on(self.side)
    }

    pub fn survivor_team_name(&self) -> &str {
        self.survivor.name_on(self.side)
    }

    pub fn duplicate_team_name(&self) -> &str {
        self.duplicate.name_on(self.side)
    }

    /// A közös (horgony-) oldal csapatneve: ez azonos entitás, tehát a két
    /// forrásban ugyanaz a név.
    pub fn anchor_team_name(&self) -> &str {
        match self.side {
            AliasTeamSide::Home => &self.survivor.away_name,
            AliasTeamSide::Away => &self.survivor.home_name,
        }
    }

    /// Az azonos FT-eredmény emberi alakja (a két soron egyezik).
    pub fn result_text(&self) -> String {
        match (self.survivor.home_ft, self.survivor.away_ft) {
            (Some(home), Some(away)) => format!("{home}-{away}"),
            _ => "nincs eredmény".to_string(),
        }
    }

    /// A csoport bizonyíték-szövege (a CLI és az archív-note használja).
    pub fn evidence_text(&self) -> String {
        match self.evidence {
            CrossSourceAliasEvidence::NameSimilarity => cross_source_alias_evidence_text(
                self.survivor_team_name(),
                self.duplicate_team_name(),
            ),
            CrossSourceAliasEvidence::SameInstantTwin => format!(
                "S97: same-instant twin fixture ({} {}; azonos ellenfél: {}; azonos eredmény: {}); a két csapatnév eltér, csapat-entitás NEM merge-elve",
                self.competition_name,
                self.kickoff_at.format("%Y-%m-%d %H:%M UTC"),
                self.anchor_team_name(),
                self.result_text(),
            ),
        }
    }

    /// A fixture-merge archív/audit note-ja az osztály szerint.
    pub fn fixture_merge_note(&self) -> &'static str {
        match self.evidence {
            CrossSourceAliasEvidence::NameSimilarity => {
                "S96 dedupe (cross-source névváltozat duplikátum)"
            }
            CrossSourceAliasEvidence::SameInstantTwin => "S97 dedupe (same-instant twin fixture)",
        }
    }
}

/// A bizonyíték-szöveg, amivel a csapat-merge a meglévő identity merge úton
/// (`via_alias`) történik — a kézi S96-jelöléssel azonos formában.
pub fn cross_source_alias_evidence_text(name_a: &str, name_b: &str) -> String {
    format!(
        "S96: cross-source névváltozat duplikátum ({name_a} / {name_b}); azonos verseny+kickoff+eredmény"
    )
}

/// A két sor KÖZÖS, osztály-független alapja: azonos pillanat, azonos státusz,
/// azonos FT-eredmény, és pontosan az egyik oldalon azonos csapat-entitás
/// (a horgony). A `differing_similarity` a két eltérő csapatnév foldolt
/// hasonlósága, az `anchor_similarity` a horgony-oldali név hasonlósága.
struct AliasPairBasis {
    side: AliasTeamSide,
    differing_similarity: f64,
    anchor_similarity: f64,
}

fn alias_pair_basis(a: &CrossSourceMatchRow, b: &CrossSourceMatchRow) -> Option<AliasPairBasis> {
    // Az eredmény-egyezés mindkét NULL-t azonosnak veszi; ha csak az egyik
    // soron van eredmény, a tuple különbözik -> nem pár.
    if a.match_id == b.match_id
        || a.kickoff_at != b.kickoff_at
        || a.status != b.status
        || (a.home_ft, a.away_ft) != (b.home_ft, b.away_ft)
    {
        return None;
    }

    // Horgony: az egyik oldalon azonos entitás, a másikon eltérő entitás.
    let home_same = a.home_entity_id == b.home_entity_id;
    let away_same = a.away_entity_id == b.away_entity_id;
    let home_similarity = fold_name_similarity(&a.home_name, &b.home_name);
    let away_similarity = fold_name_similarity(&a.away_name, &b.away_name);
    match (home_same, away_same) {
        (false, true) => Some(AliasPairBasis {
            side: AliasTeamSide::Home,
            differing_similarity: home_similarity,
            anchor_similarity: away_similarity,
        }),
        (true, false) => Some(AliasPairBasis {
            side: AliasTeamSide::Away,
            differing_similarity: away_similarity,
            anchor_similarity: home_similarity,
        }),
        // Mindkét oldal azonos: klasszikus duplikátum, nem névváltozat.
        // Egyik oldal sem azonos: nincs csapat-horgony, nem bizonyítható pár.
        _ => None,
    }
}

/// S96, ELSŐ osztály — a mai név-hasonlóság-szabály (változatlan):
/// azonos foldolt versenynév, legalább az egyik soron provenance, a névváltozat
/// hasonlósága eléri a küszöböt, a nagyobbik oldal >= 0.99, a kontextus azonos,
/// és a nevek nem üresek.
fn name_similarity_evidence(
    a: &CrossSourceMatchRow,
    b: &CrossSourceMatchRow,
    min_similarity: f64,
) -> Option<(AliasTeamSide, f64)> {
    let basis = alias_pair_basis(a, b)?;
    if fold_name(&a.competition_name) != fold_name(&b.competition_name) {
        return None;
    }
    // Legalább az egyik soron van forrás-bizonyíték (provenance).
    if a.provenance_count <= 0 && b.provenance_count <= 0 {
        return None;
    }
    let side = basis.side;
    let differing_similarity = basis.differing_similarity;
    if differing_similarity < min_similarity {
        return None;
    }
    // A „nagyobbik oldali hasonlóság >= 0.99” szigorítás (lásd a modul-fej
    // indoklását): a horgony-oldal azonos entitás, így a neve is azonos, a
    // maximum 1.0. A névváltozat oldalán a 0.99 nem követelmény.
    if basis.anchor_similarity.max(differing_similarity) < 0.99 {
        return None;
    }

    // A névváltozat-oldali két csapat kontextusa azonos kell legyen.
    let (country_a, country_b, gender_a, gender_b, age_a, age_b, branch_a, branch_b) = match side {
        AliasTeamSide::Home => (
            a.home_country_id,
            b.home_country_id,
            &a.home_gender,
            &b.home_gender,
            &a.home_age_group,
            &b.home_age_group,
            &a.home_branch,
            &b.home_branch,
        ),
        AliasTeamSide::Away => (
            a.away_country_id,
            b.away_country_id,
            &a.away_gender,
            &b.away_gender,
            &a.away_age_group,
            &b.away_age_group,
            &a.away_branch,
            &b.away_branch,
        ),
    };
    if country_a != country_b || gender_a != gender_b || age_a != age_b || branch_a != branch_b {
        return None;
    }
    // Üres fold (pl. „W” nevű sor) ne adjon 1.0 hasonlóságot.
    let folded_a = fold_team_name(a.name_on(side));
    let folded_b = fold_team_name(b.name_on(side));
    if folded_a.is_empty() || folded_b.is_empty() {
        return None;
    }

    Some((side, differing_similarity))
}

/// S97, MÁSODIK osztály — same-instant twin fixture: azonos `competition_id`,
/// azonos `kickoff_at` ÉS mindkét soron `kickoff_precision='exact'`, pontosan az
/// egyik oldalon azonos csapat-entitás (ezt az `alias_pair_basis` adja), azonos
/// `status` és azonos FT-eredmény (szintén az alapból). A név-hasonlóság és a
/// csapat-kontextus SZÁNDÉKOSAN nem feltétel: a fixture-identitást a közös
/// pillanat + közös ellenfél bizonyítja.
///
/// A „két eltérő csapat-entitás még nincs egymásba merge-elve” feltételt a
/// `CROSS_SOURCE_ALIAS_ROW_SELECT` `merged_into_id IS NULL` szűrője garantálja.
fn same_instant_twin_evidence(
    a: &CrossSourceMatchRow,
    b: &CrossSourceMatchRow,
) -> Option<(AliasTeamSide, f64)> {
    let basis = alias_pair_basis(a, b)?;
    if a.competition_id != b.competition_id {
        return None;
    }
    if a.kickoff_precision != "exact" || b.kickoff_precision != "exact" {
        return None;
    }
    Some((basis.side, basis.differing_similarity))
}

/// A tiszta osztályozó: a két meccs bizonyíték-sora cross-source pár-e, és ha
/// igen, melyik oldalon, mekkora hasonlósággal és melyik bizonyíték-osztállyal.
///
/// A név-hasonlóság-osztály az elsőbbséget élvezi (mai viselkedés: csapat- és
/// fixture-merge); csak ha az nem áll fenn, jön a twin-osztály (fixture-only).
fn cross_source_alias_evidence(
    a: &CrossSourceMatchRow,
    b: &CrossSourceMatchRow,
    min_similarity: f64,
) -> Option<(AliasTeamSide, f64, CrossSourceAliasEvidence)> {
    if let Some((side, similarity)) = name_similarity_evidence(a, b, min_similarity) {
        return Some((side, similarity, CrossSourceAliasEvidence::NameSimilarity));
    }
    same_instant_twin_evidence(a, b)
        .map(|(side, similarity)| (side, similarity, CrossSourceAliasEvidence::SameInstantTwin))
}

/// A jelöltekből determinisztikus csoportválasztás.
///
/// Egy meccsre több jelölt is lehet; a sorrend: bizonyíték-osztály (a
/// név-hasonlóság-merge előbb), majd nagyobb hasonlóság, majd nagyobb
/// provenance-szám, végül a stabil sorindex (a sorok kickoff, majd id szerint
/// rendezettek). Az elsőként kiválasztott pár „viszi” a meccseit, így egy meccs
/// legfeljebb egy merge-ben szerepel. A túlélő a nagyobb provenance, egyenlőségnél
/// a korábbi `created_at`, végül a kisebb id.
fn select_cross_source_alias_groups(
    rows: &[CrossSourceMatchRow],
    min_similarity: f64,
) -> Vec<CrossSourceAliasGroup> {
    use std::collections::HashMap;

    // Csoportkulcs: kickoff + státusz + eredmény (+ verseny az evidence-ben).
    type BucketKey = (DateTime<Utc>, String, (Option<i16>, Option<i16>));
    let mut buckets: HashMap<BucketKey, Vec<usize>> = HashMap::new();
    for (index, row) in rows.iter().enumerate() {
        buckets
            .entry((
                row.kickoff_at,
                row.status.clone(),
                (row.home_ft, row.away_ft),
            ))
            .or_default()
            .push(index);
    }

    // (osztály-rang, hasonlóság, provenance, i, j, oldal, osztály)
    let mut candidates: Vec<(
        u8,
        f64,
        i64,
        usize,
        usize,
        AliasTeamSide,
        CrossSourceAliasEvidence,
    )> = Vec::new();
    for indices in buckets.values() {
        for (position, &i) in indices.iter().enumerate() {
            for &j in &indices[position + 1..] {
                if let Some((side, similarity, evidence)) =
                    cross_source_alias_evidence(&rows[i], &rows[j], min_similarity)
                {
                    let provenance = rows[i].provenance_count.max(rows[j].provenance_count);
                    let rank = match evidence {
                        CrossSourceAliasEvidence::NameSimilarity => 0,
                        CrossSourceAliasEvidence::SameInstantTwin => 1,
                    };
                    candidates.push((rank, similarity, provenance, i, j, side, evidence));
                }
            }
        }
    }
    candidates.sort_by(|x, y| {
        x.0.cmp(&y.0)
            .then_with(|| y.1.total_cmp(&x.1))
            .then_with(|| y.2.cmp(&x.2))
            .then_with(|| x.3.cmp(&y.3))
            .then_with(|| x.4.cmp(&y.4))
    });

    let mut used = vec![false; rows.len()];
    let mut groups = Vec::new();
    for (_rank, similarity, _provenance, i, j, side, evidence) in candidates {
        if used[i] || used[j] {
            continue;
        }
        used[i] = true;
        used[j] = true;
        let (first, second) = (i, j);
        let (survivor, duplicate) = if rows[first].provenance_count > rows[second].provenance_count
        {
            (first, second)
        } else if rows[second].provenance_count > rows[first].provenance_count {
            (second, first)
        } else if rows[first].created_at < rows[second].created_at {
            (first, second)
        } else if rows[second].created_at < rows[first].created_at {
            (second, first)
        } else if rows[first].match_id < rows[second].match_id {
            (first, second)
        } else {
            (second, first)
        };
        groups.push(CrossSourceAliasGroup {
            kickoff_at: rows[first].kickoff_at,
            competition_name: rows[first].competition_name.clone(),
            status: rows[first].status.clone(),
            similarity,
            side,
            evidence,
            survivor: rows[survivor].clone(),
            duplicate: rows[duplicate].clone(),
        });
    }
    groups.sort_by(|a, b| {
        a.kickoff_at
            .cmp(&b.kickoff_at)
            .then_with(|| a.competition_name.cmp(&b.competition_name))
            .then_with(|| a.survivor.match_id.cmp(&b.survivor.match_id))
    });
    groups
}

/// A cross-source névváltozat-keresés közös SELECT-je.
const CROSS_SOURCE_ALIAS_ROW_SELECT: &str = "SELECT
            m.id AS match_id,
            m.competition_id,
            c.name AS competition_name,
            m.home_team_id,
            m.away_team_id,
            he.id AS home_entity_id,
            ae.id AS away_entity_id,
            h.name AS home_name,
            a.name AS away_name,
            h.country_id AS home_country_id,
            a.country_id AS away_country_id,
            h.gender AS home_gender,
            a.gender AS away_gender,
            h.age_group AS home_age_group,
            a.age_group AS away_age_group,
            h.branch AS home_branch,
            a.branch AS away_branch,
            m.kickoff_at,
            m.kickoff_precision,
            m.status,
            m.created_at,
            (SELECT count(*) FROM fact.provenance p
              WHERE p.subject_kind = 'match' AND p.subject_id = m.id)::bigint AS provenance_count,
            r.home_ft,
            r.away_ft
         FROM core.match m
         JOIN core.competition c ON c.id = m.competition_id
         JOIN core.team h ON h.id = m.home_team_id
         JOIN core.team a ON a.id = m.away_team_id
         JOIN core.entity he ON he.id = h.entity_id
         JOIN core.entity ae ON ae.id = a.entity_id
         LEFT JOIN core.match_result r ON r.match_id = m.id
         WHERE (m.kickoff_at AT TIME ZONE 'UTC')::date BETWEEN $1 AND $2
           AND he.merged_into_id IS NULL
           AND ae.merged_into_id IS NULL
         ORDER BY m.kickoff_at, m.id";

/// S96: cross-source (eltérő forrás-nevű) csapatduplikátumok által okozott
/// meccs-duplikátumok keresése egy dátumtartományban, bizonyíték-alapon.
///
/// A párosítás a tiszta `cross_source_alias_evidence` szabályon megy, a
/// csoportválasztás determinisztikus (`select_cross_source_alias_groups`).
pub async fn find_cross_source_alias_duplicates(
    pool: &PgPool,
    from: chrono::NaiveDate,
    to: chrono::NaiveDate,
    min_similarity: f64,
) -> Result<Vec<CrossSourceAliasGroup>> {
    let rows = sqlx::query_as::<_, CrossSourceMatchRow>(CROSS_SOURCE_ALIAS_ROW_SELECT)
        .bind(from)
        .bind(to)
        .fetch_all(pool)
        .await?;
    Ok(select_cross_source_alias_groups(&rows, min_similarity))
}

/// Az entitás-végpont feloldása a `merged_into_id` láncon (ha közben egy másik
/// csoport már merge-ölte). `None`, ha az entitás nem létezik.
async fn resolve_entity(pool: &PgPool, entity_id: Uuid) -> Result<Option<Uuid>> {
    let mut current = entity_id;
    for _ in 0..64 {
        let row: Option<(Option<Uuid>,)> =
            sqlx::query_as("SELECT merged_into_id FROM core.entity WHERE id = $1")
                .bind(current)
                .fetch_optional(pool)
                .await?;
        match row {
            None => return Ok(None),
            Some((None,)) => return Ok(Some(current)),
            Some((Some(next),)) => current = next,
        }
    }
    anyhow::bail!("ciklikus merged_into lánc: {entity_id}");
}

/// Egy csoport végrehajtása: (1) a két fixture összevonása a meglévő
/// `merge_duplicate` úton, (2) ha a bizonyíték-osztály engedi (S96
/// név-hasonlóság), a névváltozat-oldali két csapat-entitás összevonása a
/// meglévő identity merge úton `via_alias` bizonyítékkal. S97 twin-osztálynál a
/// (2) lépés SZÁNDÉKOSAN kimarad: a csapat-entitások külön maradnak (AGENTS.md:
/// automatikus fuzzy entitás-összevonás tilos).
///
/// A sorrend kötelező, és szándékosan a fixture-merge jön előbb: a csapat-merge
/// `UPDATE core.match SET home_team_id/away_team_id` lépése az `uq_match_natural_key`
/// egyedi indexbe ütközne, ha a két meccs azonos verseny+szezon+kör+kickoff
/// mellett csak a merge-ölendő csapatban tér el (a körcímke nem NULL). A
/// fixture-merge viszont előbb törli az áldozat meccs-sorát, így a csapat-merge
/// már nem tud kulcsütközést okozni. Ha a csapatot közben egy másik csoport már
/// beolvasztotta a túlélőbe, a csapat-merge kimarad (a lánc feloldásával), és
/// csak a fixture-ök merge-elődnek.
pub struct CrossSourceAliasApplyReport {
    pub survivor_entity_id: Uuid,
    pub merged_entity_id: Option<Uuid>,
    pub match_audit_id: Uuid,
}

pub async fn apply_cross_source_alias_group(
    pool: &PgPool,
    group: &CrossSourceAliasGroup,
) -> Result<CrossSourceAliasApplyReport> {
    // 1. Fixture-merge: az áldozat meccs-sora (és a hozzá tartozó eredmény,
    //    provenance, gate) archiválva törlődik — ez oldja fel az egyedi
    //    natural-key ütközést a következő lépés előtt.
    let match_audit_id = merge_duplicate(
        pool,
        group.survivor.match_id,
        group.duplicate.match_id,
        group.fixture_merge_note(),
    )
    .await?;

    // 2. Csapat-merge CSAK a név-hasonlóság-osztálynál; a twin-osztálynál a két
    //    eltérő csapat-entitás szándékosan külön marad.
    let survivor_entity = resolve_entity(pool, group.survivor_team_entity_id())
        .await?
        .ok_or_else(|| anyhow::anyhow!("a túlélő csapat-entitás nem létezik"))?;
    let merged_entity_id = if group.evidence.merges_team_entity() {
        let duplicate_entity = resolve_entity(pool, group.duplicate_team_entity_id())
            .await?
            .ok_or_else(|| anyhow::anyhow!("az áldozat csapat-entitás nem létezik"))?;
        if survivor_entity == duplicate_entity {
            None
        } else {
            let evidence = cross_source_alias_evidence_text(
                group.survivor_team_name(),
                group.duplicate_team_name(),
            );
            crate::repositories::identity_merge::merge_team_via_alias(
                pool,
                survivor_entity,
                duplicate_entity,
                &evidence,
            )
            .await?;
            Some(duplicate_entity)
        }
    } else {
        None
    };

    Ok(CrossSourceAliasApplyReport {
        survivor_entity_id: survivor_entity,
        merged_entity_id,
        match_audit_id,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    fn at(day: u32, hour: u32) -> DateTime<Utc> {
        Utc.with_ymd_and_hms(2026, 11, day, hour, 0, 0)
            .single()
            .expect("érvényes teszt-időpont")
    }

    /// Cross-competition nélkül is összevonható alap-sor (azonos verseny).
    fn row(match_id: u128) -> DuplicateMatchRow {
        DuplicateMatchRow {
            match_id: Uuid::from_u128(match_id),
            competition_id: Uuid::from_u128(100),
            competition_name: "Cymru Premier".to_string(),
            competition_country_code: Some("GB".to_string()),
            competition_priority: 13,
            home_team_id: Uuid::from_u128(1_000 + match_id),
            away_team_id: Uuid::from_u128(2_000 + match_id),
            home_name: "Bahrain".to_string(),
            away_name: "Kyrgyzstan U17".to_string(),
            home_gender: "male".to_string(),
            away_gender: "male".to_string(),
            home_age_group: "senior".to_string(),
            away_age_group: "u17".to_string(),
            home_branch: "senior".to_string(),
            away_branch: "youth".to_string(),
            kickoff_at: at(20, 18),
            kickoff_precision: "exact".to_string(),
            created_at: at(20, 10),
            provenance_count: 1,
            has_result: false,
            has_odds: false,
            gate_state: None,
        }
    }

    #[test]
    fn variant_pair_merges_within_the_same_competition() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = a.competition_id;
        assert!(variant_pair(&a, &b, false));
        assert!(variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_accepts_same_teams_across_competitions() {
        // Ugyanaz a két csapat két verseny-entitás alatt, eltérő (lokalizált)
        // névvel: a csapat-identitás a bizonyíték, nem a név-hasonlóság.
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.competition_name = "Primera Federacion - Group 2".to_string();
        b.home_team_id = a.home_team_id;
        b.away_team_id = a.away_team_id;
        b.home_name = "St. Pölten".to_string();
        b.away_name = "Voitsberg".to_string();
        assert!(
            !variant_pair(&a, &b, false),
            "cross-competition nélkül nem pár"
        );
        assert!(variant_pair(&a, &b, true));
        assert!(variant_pair_mergeable(&a, &b, true));
    }

    #[test]
    fn variant_pair_same_teams_same_competition_needs_the_exact_path() {
        let a = row(1);
        let mut b = row(2);
        b.home_team_id = a.home_team_id;
        b.away_team_id = a.away_team_id;
        assert!(!variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_same_teams_same_competition_with_different_kickoff() {
        let a = row(1);
        let mut b = row(2);
        b.home_team_id = a.home_team_id;
        b.away_team_id = a.away_team_id;
        b.kickoff_at = a.kickoff_at + chrono::Duration::minutes(60);
        assert!(variant_pair(&a, &b, false));
        assert!(variant_pair_mergeable(&a, &b, false));
        assert!(strict_variant_pair_mergeable(&a, &b, false));
    }

    #[test]
    fn variant_pair_same_teams_flip_with_result_is_manual() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_team_id = a.away_team_id;
        b.away_team_id = a.home_team_id;
        b.has_result = true;
        assert!(variant_pair(&a, &b, true));
        assert!(!variant_pair_mergeable(&a, &b, true));
    }

    #[test]
    fn variant_pair_requires_flag_for_cross_competition() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.competition_name = "Premier League".to_string();
        assert!(!variant_pair(&a, &b, false));
        assert!(variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_rejects_different_countries() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.competition_country_code = Some("ES".to_string());
        assert!(!variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_compares_normalized_country_codes() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.competition_country_code = Some("GBR".to_string());
        assert!(variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_rejects_womens_against_mens() {
        // A csapat `gender` oszlopa mindkét oldalon `male`, de a női csapat
        // nevét a `W` jelölő elárulja: nem olvadhat össze férfi meccsel.
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.competition_name = "Premiere Ligue Femenine".to_string();
        b.away_name = "Kyrgyzstan U17 W".to_string();
        assert!(!variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_allows_matching_womens_markers() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_name = a.home_name.clone();
        b.away_name = a.away_name.clone();
        assert!(variant_pair(&a, &b, true));
    }

    #[test]
    fn one_sided_age_marker_never_matches_a_senior_team() {
        let mut a = row(1);
        a.home_name = "Real Madrid".to_string();
        a.away_name = "PSV Eindhoven".to_string();
        a.home_age_group = "senior".to_string();
        a.away_age_group = "senior".to_string();
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_name = "Real Madrid U19".to_string();
        b.away_name = "PSV Eindhoven U19".to_string();
        b.home_age_group = "u19".to_string();
        b.away_age_group = "u19".to_string();
        assert!(!variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_rejects_different_team_context() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_gender = "female".to_string();
        assert!(!variant_pair(&a, &b, true));

        let mut c = row(3);
        c.competition_id = Uuid::from_u128(200);
        c.away_age_group = "u19".to_string();
        c.away_name = "Kyrgyzstan U19".to_string();
        assert!(!variant_pair(&a, &c, true));

        let mut d = row(4);
        d.competition_id = Uuid::from_u128(200);
        d.home_branch = "reserve".to_string();
        assert!(!variant_pair(&a, &d, true));
    }

    /// S270 regresszió: a ma bizonyított 4 BL-duplikátum-pár, verseny-független
    /// detektorral. A 3 azonos nevű/prefixű pár `Strong`, a fordított városnevű
    /// (Praha/Prague) `Weak` — utóbbit szándékosan csak jelezzük, nem vonjuk össze.
    #[test]
    fn same_day_pair_finds_four_champions_league_pairs() {
        fn cl(id: u128, home: &str, away: &str, home_id: u128, away_id: u128) -> DuplicateMatchRow {
            let mut r = row(id);
            r.competition_id = Uuid::from_u128(if id.is_multiple_of(2) { 100 } else { 200 });
            r.competition_name = if id.is_multiple_of(2) {
                "Champions League".to_string()
            } else {
                "UEFA Champions League".to_string()
            };
            r.competition_country_code = Some("XX".to_string());
            r.home_team_id = Uuid::from_u128(home_id);
            r.away_team_id = Uuid::from_u128(away_id);
            r.home_name = home.to_string();
            r.away_name = away.to_string();
            r.home_gender = "male".to_string();
            r.away_gender = "male".to_string();
            r.home_age_group = "senior".to_string();
            r.away_age_group = "senior".to_string();
            r.home_branch = "senior".to_string();
            r.away_branch = "senior".to_string();
            r.kickoff_at = at(8, 20);
            r
        }

        // 1–2: azonos csapat-azonosító (Barcelona, Napoli).
        let barca = cl(1, "Barcelona", "Manchester City", 10, 11);
        let barca2 = cl(2, "Barcelona", "Manchester City", 10, 11);
        assert_eq!(
            same_day_pair_confidence(&barca, &barca2),
            Some(PairConfidence::Strong)
        );
        let napoli = cl(3, "Napoli", "Club Brugge", 12, 13);
        let napoli2 = cl(4, "Napoli", "Club Brugge", 12, 13);
        assert_eq!(
            same_day_pair_confidence(&napoli, &napoli2),
            Some(PairConfidence::Strong)
        );

        // 3: prefix (Feyenoord / Feyenoord Rotterdam).
        let viking = cl(5, "Viking", "Feyenoord", 14, 15);
        let viking2 = cl(6, "Viking", "Feyenoord Rotterdam", 14, 16);
        assert_eq!(
            same_day_pair_confidence(&viking, &viking2),
            Some(PairConfidence::Strong)
        );

        // 4: fordított városnév (Slavia Praha / Slavia Prague) → csak Weak.
        let bayern = cl(7, "Bayern Munich", "Slavia Praha", 17, 18);
        let bayern2 = cl(8, "Bayern Munich", "Slavia Prague", 17, 19);
        assert_eq!(
            same_day_pair_confidence(&bayern, &bayern2),
            Some(PairConfidence::Weak)
        );
        // Fordított oldalakkal is ugyanaz.
        let flipped = cl(10, "Slavia Prague", "Bayern Munich", 19, 17);
        assert_eq!(
            same_day_pair_confidence(&bayern, &flipped),
            Some(PairConfidence::Weak)
        );
    }

    /// A detektor ne jelölje a külön klubokat csak azért, mert közös
    /// város/állam-prefixet vagy egy kilógó szót (Western/Jong/Rkav) osztanak.
    /// A 2026-08..11-es futás 8 téves same-day jelzése regresszióként.
    #[test]
    fn same_day_pair_ignores_distinct_clubs_with_similar_place_names() {
        fn mk(
            id: u128,
            comp: u128,
            home: &str,
            away: &str,
            hid: u128,
            aid: u128,
        ) -> DuplicateMatchRow {
            let mut r = row(id);
            r.competition_id = Uuid::from_u128(comp);
            r.home_team_id = Uuid::from_u128(hid);
            r.away_team_id = Uuid::from_u128(aid);
            r.home_name = home.to_string();
            r.away_name = away.to_string();
            r.home_gender = "male".to_string();
            r.away_gender = "male".to_string();
            r.home_age_group = "senior".to_string();
            r.away_age_group = "senior".to_string();
            r.home_branch = "senior".to_string();
            r.away_branch = "senior".to_string();
            r.kickoff_at = at(8, 20);
            r
        }
        let cases: [(&str, &str, &str, &str); 8] = [
            (
                "Florida",
                "Florida State",
                "Florida International",
                "North Florida",
            ),
            (
                "Gimnasia Concepción",
                "Independiente Chivilcoy",
                "Independiente",
                "Gimnasia Mendoza",
            ),
            ("Utah Tech", "Colorado State", "Colorado", "Utah State"),
            (
                "Chiangmai FC",
                "Nakhon Mae Sot United",
                "Nakhon Ratchasima FC",
                "Chiangmai United",
            ),
            (
                "Western Kentucky",
                "Southeast Missouri State",
                "Missouri",
                "Kentucky",
            ),
            (
                "Rkav Volendam",
                "Jong Almere City FC",
                "Almere City FC",
                "FC Volendam",
            ),
            (
                "Wellington Olympic",
                "Auckland United FC",
                "Auckland FC",
                "Wellington Phoenix",
            ),
            (
                "Botev Vratsa",
                "CSKA 1948 Sofia",
                "Botev Plovdiv",
                "CSKA Sofia",
            ),
        ];
        for (i, (h1, a1, h2, a2)) in cases.iter().enumerate() {
            let base = (i as u128 + 1) * 100;
            let a = mk(base + 1, 100, h1, a1, base + 11, base + 12);
            let b = mk(base + 2, 200, h2, a2, base + 21, base + 22);
            assert_eq!(
                same_day_pair_confidence(&a, &b),
                None,
                "téves same-day találat: {h1}–{a1} vs {h2}–{a2}"
            );
        }
    }

    /// A detektor nem jelöl: más nap, más korosztály, vagy semmi név-kapcsolat.
    #[test]
    fn same_day_pair_ignores_other_day_context_and_unrelated_names() {
        let a = row(20);
        let mut other_day = a.clone();
        other_day.match_id = Uuid::from_u128(21);
        other_day.competition_id = Uuid::from_u128(200);
        other_day.kickoff_at = at(21, 18);
        assert_eq!(same_day_pair_confidence(&a, &other_day), None);

        let mut u19 = a.clone();
        u19.match_id = Uuid::from_u128(22);
        u19.competition_id = Uuid::from_u128(200);
        u19.away_age_group = "u19".to_string();
        assert_eq!(same_day_pair_confidence(&a, &u19), None);

        let mut unrelated = a.clone();
        unrelated.match_id = Uuid::from_u128(23);
        unrelated.competition_id = Uuid::from_u128(200);
        unrelated.home_name = "Zrinjski".to_string();
        unrelated.away_name = "Borac".to_string();
        unrelated.home_team_id = Uuid::from_u128(500);
        unrelated.away_team_id = Uuid::from_u128(501);
        assert_eq!(same_day_pair_confidence(&a, &unrelated), None);
    }

    #[test]
    fn variant_pair_same_team_ids_requires_cross_competition() {
        // S41: azonos csapatpár különböző verseny-entitás alatt cross módban
        // pár; cross nélkül marad a régi, konzervatív viselkedés.
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_team_id = a.home_team_id;
        b.away_team_id = a.away_team_id;
        assert!(!variant_pair(&a, &b, false));
        assert!(variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_accepts_flipped_names() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_name = a.away_name.clone();
        b.away_name = a.home_name.clone();
        b.home_age_group = a.away_age_group.clone();
        b.away_age_group = a.home_age_group.clone();
        b.home_branch = a.away_branch.clone();
        b.away_branch = a.home_branch.clone();
        assert!(variant_pair(&a, &b, true));
    }

    #[test]
    fn variant_pair_rejects_more_than_twelve_hours() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.kickoff_at = at(21, 7); // 13 óra
        assert!(!variant_pair(&a, &b, true));

        let mut c = row(3);
        c.competition_id = Uuid::from_u128(200);
        c.kickoff_at = at(21, 6); // pontosan 12 óra — engedett
        assert!(variant_pair(&a, &c, true));
    }

    #[test]
    fn loose_mergeable_rejects_mirrored_variant_without_survivor_result() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.home_name = a.away_name.clone();
        b.away_name = a.home_name.clone();
        b.home_age_group = a.away_age_group.clone();
        b.away_age_group = a.home_age_group.clone();
        b.home_branch = a.away_branch.clone();
        b.away_branch = a.home_branch.clone();
        b.has_result = true;
        assert!(!variant_pair_mergeable(&a, &b, true));

        let mut survivor_with_result = a.clone();
        survivor_with_result.has_result = true;
        assert!(variant_pair_mergeable(&survivor_with_result, &b, true));
    }

    #[test]
    fn strict_pair_accepts_up_to_two_hour_delta() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        assert!(strict_variant_pair_mergeable(&a, &b, true));

        let mut two_hours = row(3);
        two_hours.competition_id = Uuid::from_u128(200);
        two_hours.kickoff_at = at(20, 20);
        assert!(strict_variant_pair_mergeable(&a, &two_hours, true));

        let mut one_hour = row(4);
        one_hour.competition_id = Uuid::from_u128(200);
        one_hour.kickoff_at = at(20, 19);
        assert!(strict_variant_pair_mergeable(&a, &one_hour, true));

        let mut three_hours = row(5);
        three_hours.competition_id = Uuid::from_u128(200);
        three_hours.kickoff_at = at(20, 23);
        assert!(!strict_variant_pair_mergeable(&a, &three_hours, true));
    }

    #[test]
    fn strict_pair_rejects_cross_competition_without_matching_country() {
        let a = row(1);
        let mut b = row(2);
        b.competition_id = Uuid::from_u128(200);
        b.competition_country_code = Some("PL".to_string());
        assert!(!strict_variant_pair_mergeable(&a, &b, true));
    }

    // --- S96: cross-source névváltozat-duplikátumok -------------------------

    fn alias_row(match_id: u128) -> CrossSourceMatchRow {
        CrossSourceMatchRow {
            match_id: Uuid::from_u128(match_id),
            competition_id: Uuid::from_u128(100),
            competition_name: "Liga A".to_string(),
            home_team_id: Uuid::from_u128(10_000 + match_id),
            away_team_id: Uuid::from_u128(20_000 + match_id),
            home_entity_id: Uuid::from_u128(10_000 + match_id),
            away_entity_id: Uuid::from_u128(20_000 + match_id),
            home_name: format!("Hazai {match_id}"),
            away_name: format!("Vendég {match_id}"),
            home_country_id: Some(Uuid::from_u128(1)),
            away_country_id: Some(Uuid::from_u128(1)),
            home_gender: "male".to_string(),
            away_gender: "male".to_string(),
            home_age_group: "senior".to_string(),
            away_age_group: "senior".to_string(),
            home_branch: "senior".to_string(),
            away_branch: "senior".to_string(),
            kickoff_at: at(20, 18),
            kickoff_precision: "exact".to_string(),
            status: "finished".to_string(),
            created_at: at(20, 10) + chrono::Duration::minutes(match_id as i64),
            provenance_count: 1,
            home_ft: Some(2),
            away_ft: Some(1),
        }
    }

    /// Horgony (azonos vendég-entitás) + eltérő hazai csapatnevek.
    fn alias_pair(name_a: &str, name_b: &str) -> (CrossSourceMatchRow, CrossSourceMatchRow) {
        let mut a = alias_row(1);
        let mut b = alias_row(2);
        let anchor = Uuid::from_u128(9_999);
        for row in [&mut a, &mut b] {
            row.away_team_id = anchor;
            row.away_entity_id = anchor;
            row.away_name = "Fortuna Köln".to_string();
        }
        a.home_name = name_a.to_string();
        b.home_name = name_b.to_string();
        (a, b)
    }

    #[test]
    fn alias_fold_normalizes_accents_punctuation_and_womens_markers() {
        assert_eq!(fold_team_name("FC Köln"), "fckoln");
        assert_eq!(fold_team_name("FC Cologne"), "fccologne");
        assert_eq!(fold_team_name("Levante Badalona (W)"), "levantebadalona");
        assert_eq!(fold_team_name("Levante Badalona Women"), "levantebadalona");
        assert_eq!(
            fold_team_name("Deportivo de A Coruña (W)"),
            "deportivodeacoruna"
        );
        assert_eq!(fold_team_name("Deportivo La Coruna W"), "deportivolacoruna");
        let sim = fold_name_similarity("FC Cologne", "FC Köln");
        assert!((0.55..0.99).contains(&sim), "FC Cologne/FC Koln sim={sim}");
        assert_eq!(fold_name_similarity("FC Köln", "FC Köln"), 1.0);
        let reverse = fold_name_similarity("FC Köln", "FC Cologne");
        assert!((sim - reverse).abs() < 1e-12, "a hasonlóság szimmetrikus");
    }

    #[test]
    fn alias_evidence_accepts_real_fc_cologne_pair() {
        let (mut a, b) = alias_pair("FC Cologne", "FC Koln");
        // A versenynév nyers szövege eltérhet, a fold-egyezés a bizonyíték.
        a.competition_name = "Liga-A".to_string();
        let (side, similarity, evidence) =
            cross_source_alias_evidence(&a, &b, 0.55).expect("valódi pár");
        assert_eq!(side, AliasTeamSide::Home);
        assert_eq!(evidence, CrossSourceAliasEvidence::NameSimilarity);
        assert!(
            (0.55..0.99).contains(&similarity),
            "a névváltozat hasonlósága: {similarity}"
        );
    }

    #[test]
    fn alias_evidence_accepts_womens_suffix_variant() {
        let (mut a, mut b) = alias_pair("Levante Badalona (W)", "Levante Badalona W");
        for row in [&mut a, &mut b] {
            row.home_gender = "female".to_string();
            row.home_branch = "women".to_string();
        }
        let (side, similarity, evidence) =
            cross_source_alias_evidence(&a, &b, 0.55).expect("női névváltozat pár");
        assert_eq!(side, AliasTeamSide::Home);
        assert_eq!(evidence, CrossSourceAliasEvidence::NameSimilarity);
        assert!(
            (similarity - 1.0).abs() < 1e-12,
            "a (W)/women toldalékot a fold eltávolítja: {similarity}"
        );
    }

    #[test]
    fn alias_evidence_rejects_same_kickoff_but_different_matches() {
        // Ugyanaz a kickoff/verseny/eredmény, de nincs közös csapat-entitás:
        // két VALÓBAN különböző meccs (pl. U17-torna két mérkőzése).
        let (a, mut b) = alias_pair("Mohun Bagan SG", "Mohun Bagan Super Giant");
        b.away_entity_id = Uuid::from_u128(9_998);
        b.away_team_id = b.away_entity_id;
        b.away_name = "Mohun Bagan SG".to_string();
        assert!(cross_source_alias_evidence(&a, &b, 0.55).is_none());
    }

    #[test]
    fn alias_evidence_rejects_different_competition() {
        let (a, mut b) = alias_pair("FC Cologne", "FC Koln");
        b.competition_name = "Frauen Bundesliga".to_string();
        b.competition_id = Uuid::from_u128(200);
        assert!(name_similarity_evidence(&a, &b, 0.55).is_none());
        assert!(cross_source_alias_evidence(&a, &b, 0.55).is_none());
    }

    #[test]
    fn alias_evidence_rejects_different_result() {
        let (a, mut b) = alias_pair("FC Cologne", "FC Koln");
        b.home_ft = Some(3);
        assert!(cross_source_alias_evidence(&a, &b, 0.55).is_none());

        let (a, mut b) = alias_pair("FC Cologne", "FC Koln");
        b.home_ft = None;
        b.away_ft = None;
        assert!(
            cross_source_alias_evidence(&a, &b, 0.55).is_none(),
            "eredmény vs eredmény nélküli sor nem pár"
        );
    }

    #[test]
    fn alias_evidence_rejects_different_context_gender() {
        let (a, mut b) = alias_pair("FC Cologne", "FC Koln");
        b.home_gender = "female".to_string();
        // A kontextus csak a név-hasonlóság-osztály feltétele; a twin-osztály
        // strukturális, ezért itt a név-hasonlóság-utótagot teszteljük.
        assert!(name_similarity_evidence(&a, &b, 0.55).is_none());
    }

    #[test]
    fn alias_evidence_requires_provenance_on_one_side() {
        let (mut a, mut b) = alias_pair("FC Cologne", "FC Koln");
        a.provenance_count = 0;
        b.provenance_count = 0;
        // A provenance csak a név-hasonlóság-osztály feltétele (a twin nem).
        assert!(name_similarity_evidence(&a, &b, 0.55).is_none());
        b.provenance_count = 1;
        assert!(name_similarity_evidence(&a, &b, 0.55).is_some());
    }

    #[test]
    fn alias_evidence_accepts_same_instant_twin_with_dissimilar_names() {
        // S97: a két forrás teljesen más nevet használ ugyanarra a klubra; a
        // fixture-identitást a közös pillanat + közös ellenfél bizonyítja.
        let (a, b) = alias_pair("Vegalta Sendai W", "Mynavi Sendai Ladies (W)");
        let below_threshold = fold_name_similarity(&a.home_name, &b.home_name);
        assert!(
            below_threshold < 0.55,
            "a twin-tesztnek küszöb alatti hasonlóság kell: {below_threshold}"
        );
        assert!(name_similarity_evidence(&a, &b, 0.55).is_none());
        let (side, similarity, evidence) =
            cross_source_alias_evidence(&a, &b, 0.55).expect("twin pár");
        assert_eq!(side, AliasTeamSide::Home);
        assert_eq!(evidence, CrossSourceAliasEvidence::SameInstantTwin);
        assert!(!evidence.merges_team_entity(), "twin nem olvaszt entitást");
        assert!((similarity - below_threshold).abs() < 1e-12);
    }

    #[test]
    fn alias_evidence_twin_requires_exact_kickoff_precision() {
        let (a, mut b) = alias_pair("Vegalta Sendai W", "Mynavi Sendai Ladies (W)");
        b.kickoff_precision = "date_only".to_string();
        assert!(same_instant_twin_evidence(&a, &b).is_none());
        assert!(cross_source_alias_evidence(&a, &b, 0.55).is_none());
    }

    #[test]
    fn alias_evidence_twin_requires_same_competition_id() {
        let (a, mut b) = alias_pair("Vegalta Sendai W", "Mynavi Sendai Ladies (W)");
        b.competition_id = Uuid::from_u128(200);
        assert!(same_instant_twin_evidence(&a, &b).is_none());
        assert!(cross_source_alias_evidence(&a, &b, 0.55).is_none());
    }

    #[test]
    fn alias_evidence_twin_requires_a_shared_team_entity() {
        let (a, mut b) = alias_pair("Vegalta Sendai W", "Mynavi Sendai Ladies (W)");
        b.away_entity_id = Uuid::from_u128(9_998);
        b.away_team_id = b.away_entity_id;
        b.away_name = "Cerezo Osaka Sakai W".to_string();
        assert!(same_instant_twin_evidence(&a, &b).is_none());
        assert!(cross_source_alias_evidence(&a, &b, 0.55).is_none());
    }

    #[test]
    fn alias_evidence_text_matches_the_s96_manual_format() {
        assert_eq!(
            cross_source_alias_evidence_text("FC Cologne", "FC Koln"),
            "S96: cross-source névváltozat duplikátum (FC Cologne / FC Koln); azonos verseny+kickoff+eredmény"
        );
    }

    #[test]
    fn twin_group_evidence_text_describes_the_proof() {
        let (a, b) = alias_pair("Vegalta Sendai W", "Mynavi Sendai Ladies (W)");
        let groups = select_cross_source_alias_groups(&[a, b], 0.55);
        assert_eq!(groups.len(), 1);
        assert_eq!(
            groups[0].evidence,
            CrossSourceAliasEvidence::SameInstantTwin
        );
        let text = groups[0].evidence_text();
        assert!(text.contains("same-instant twin fixture"), "{text}");
        assert!(text.contains("Liga A"), "verseny: {text}");
        assert!(text.contains("2026-11-20 18:00 UTC"), "kezdés: {text}");
        assert!(text.contains("Fortuna Köln"), "azonos ellenfél: {text}");
        assert!(text.contains("2-1"), "eredmény: {text}");
        assert_eq!(
            groups[0].fixture_merge_note(),
            "S97 dedupe (same-instant twin fixture)"
        );
    }

    #[test]
    fn alias_selection_prefers_the_most_similar_candidate() {
        // Az 1. meccshez két jelölt tartozik; a nagyobb hasonlóságú nyer.
        let anchor = Uuid::from_u128(9_999);
        let mut one = alias_row(1);
        one.away_entity_id = anchor;
        one.away_team_id = anchor;
        one.home_entity_id = Uuid::from_u128(11);
        one.home_name = "FC Cologne".to_string();
        one.away_name = "Fortuna Koln".to_string();
        let mut two = alias_row(2);
        two.away_entity_id = anchor;
        two.away_team_id = anchor;
        two.home_entity_id = Uuid::from_u128(12);
        two.home_name = "FC Koln".to_string();
        two.away_name = "Fortuna Koln".to_string();
        let mut three = alias_row(3);
        three.away_entity_id = anchor;
        three.away_team_id = anchor;
        three.home_entity_id = Uuid::from_u128(13);
        three.home_name = "FC Cologne 1".to_string();
        three.away_name = "Fortuna Koln".to_string();

        let groups = select_cross_source_alias_groups(&[one.clone(), two, three.clone()], 0.55);
        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].survivor.match_id, one.match_id);
        assert_eq!(groups[0].duplicate.match_id, three.match_id);
    }

    #[test]
    fn alias_selection_breaks_similarity_tie_by_provenance() {
        let anchor = Uuid::from_u128(9_999);
        let mut one = alias_row(1);
        one.away_entity_id = anchor;
        one.away_team_id = anchor;
        one.home_entity_id = Uuid::from_u128(11);
        one.home_name = "FC Cologne".to_string();
        one.away_name = "Fortuna Koln".to_string();
        let mut two = alias_row(2);
        two.away_entity_id = anchor;
        two.away_team_id = anchor;
        two.home_entity_id = Uuid::from_u128(12);
        two.home_name = "FC Koln".to_string();
        two.away_name = "Fortuna Koln".to_string();
        let mut three = alias_row(3);
        three.away_entity_id = anchor;
        three.away_team_id = anchor;
        // A 2. és 3. sor ugyanazt a csapat-entitást hordozza (két duplikált
        // sor ugyanarról a meccsről), ezért egymással nem párosíthatók: a
        // (2,3) pár mindkét oldalon azonos entitás. Az 1. sorral viszont mindkettő
        // azonos hasonlóságú jelölt, így a provenance dönt.
        three.home_entity_id = Uuid::from_u128(12);
        three.home_name = "FC Koln".to_string();
        three.away_name = "Fortuna Koln".to_string();
        three.provenance_count = 4;

        let groups = select_cross_source_alias_groups(&[one.clone(), two, three.clone()], 0.55);
        assert_eq!(groups.len(), 1);
        // Nagyobb provenance = túlélő (a 3. sor), az 1. sor az áldozat.
        assert_eq!(groups[0].survivor.match_id, three.match_id);
        assert_eq!(groups[0].duplicate.match_id, one.match_id);
    }

    #[test]
    fn alias_selection_survivor_tie_uses_earlier_created_at() {
        let (a, b) = alias_pair("FC Cologne", "FC Koln");
        let groups = select_cross_source_alias_groups(&[a.clone(), b.clone()], 0.55);
        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0].survivor.match_id, a.match_id);
        assert_eq!(groups[0].duplicate.match_id, b.match_id);
    }
}
