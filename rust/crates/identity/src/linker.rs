//! Fail-closed linker: forrás-entitás feloldása kanonikus entitásra.
//!
//! A spec §3.1 feloldási sorrendje:
//! 1. egzakt külső ID (aktív ref) → Exact,
//! 2. crosswalk-lánc (csak strong/medium; weak teljesen kihagyva) → Exact,
//! 3. reviewed alias kontextus-szűrővel, pontosan 1 entitás → Exact,
//! 4. egzakt foldolt név kontextus-szűrővel, `entity_kind`-ra szűrve,
//!    pontosan 1 → Exact. Női kontextusban a csapat-ág a név jelölésformájától
//!    függetlenül próbálja az egzakt kulcsokat: a záró női jelölőt levágva az
//!    alapnévre foldol, majd az alapnévből és marker-változataiból ("…",
//!    "…w", "…women") képzett kulcsokat kérdezi, mert a katalógus a női
//!    csapatokat jelölővel tárolja,
//! 5. fuzzy jelöltek (token_overlap ≥ FUZZY_THRESHOLD, kontextus- és
//!    fajtaszűrve, soha nem Exact) → Candidates,
//! 6. NotFound.
//!
//! A 4-5. lépés a kért entitás-fajta katalógusán dolgozik (nem fixen a
//! csapatokon): a csapat-ág viselkedése változatlan, a játékvezető-ág saját
//! katalógust lát. A játékvezető-ágon a 4. lépés csak TELJES név egyezésénél
//! linkel automatikusan; a rövid alak (vezetéknév + kezdőbetű) az AGENTS.md §6
//! szerint csak review-jelölt lehet (lásd `is_full_person_name`).
//!
//! A Candidates és a NotFound mindig pending review-sort nyit (upsert), és
//! visszaadja annak queue_id-ját. DB-hiba `IdentityError::Db` — a hívó
//! fail-closed módon kezelje.

use std::collections::HashSet;

use football_domain::identity::{
    Candidate, FUZZY_THRESHOLD, IdentityContext, Resolution, ResolveMethod, context_matches,
    fold_keep_separators, fold_name, merge_name_markers, token_overlap,
};
use football_storage::repositories::identity as repo;
use sqlx::PgPool;
use uuid::Uuid;

use crate::error::IdentityError;

/// Felold egy forrás-entitást a kanonikus entitás-térbe a fail-closed
/// sorrend szerint. A `source_slug` a crosswalk szöveges forrás-kulcsa.
pub async fn resolve(
    pool: &PgPool,
    source_id: Uuid,
    source_slug: &str,
    entity_kind: &str,
    source_entity_id: &str,
    proposed_name: &str,
    ctx: &IdentityContext,
) -> Result<Resolution, IdentityError> {
    resolve_with_options(
        pool,
        source_id,
        source_slug,
        entity_kind,
        source_entity_id,
        proposed_name,
        ctx,
        ResolveOptions::default(),
    )
    .await
}

/// A `resolve` viselkedés-kapcsolói.
#[derive(Debug, Clone, Copy)]
pub struct ResolveOptions {
    /// Nyisson-e pending review-sort, ha nincs egzakt találat. `false` arra a
    /// forrásra való, amelynek a neve csak megjelenítésre kell (a forrás által
    /// kimondott alakot a hívó máshol, pl. `fact.match_official`-ban tárolja),
    /// és nincs hozzá katalógus/policy — így nem termel napi százas nagyságrendű
    /// feldolgozatlan review-t.
    pub open_review: bool,
}

impl Default for ResolveOptions {
    fn default() -> Self {
        Self { open_review: true }
    }
}

/// `resolve` kiterjesztett változata: a review-nyitás kapcsolható.
#[allow(clippy::too_many_arguments)]
pub async fn resolve_with_options(
    pool: &PgPool,
    source_id: Uuid,
    source_slug: &str,
    entity_kind: &str,
    source_entity_id: &str,
    proposed_name: &str,
    ctx: &IdentityContext,
    options: ResolveOptions,
) -> Result<Resolution, IdentityError> {
    // A `{:#}` alternate form megőrzi a sqlx gyökérokot is a hibaláncban
    // (a review.rs db_err-jével azonos formátum).
    let db = |e: anyhow::Error| IdentityError::Db(format!("{e:#}"));

    // S259: a foldolt név már itt kell (hazai-kontextus ellenőrzéshez).
    let folded = fold_name(proposed_name);

    // S266: a csapatnév jelölői (U17/U19/U20/U21, „W”/„Women”) a kontextus
    // részei — ugyanaz a levezetés, amit az approve-create és a repair használ.
    // Enélkül a review-sor kontextusa senior marad, és az ifjúsági csapat
    // később senior entitásként jönne létre (vagy a link `ContextConflict`-ba
    // futna). A számítás a jelölt-szűrés előtt történik, hogy a jelöltlista
    // is a helyes korosztályt lássa.
    let derived_ctx = if entity_kind == "team" {
        Some(merge_name_markers(proposed_name, ctx).0)
    } else {
        None
    };
    let ctx = derived_ctx.as_ref().unwrap_or(ctx);

    // 1. egzakt külső ID
    // S259: hazai ligában, ha az aktív ref egy idegen országú entitásra mutat,
    // ÉS létezik azonos (foldolt) nevű hazai entitás a kért országban, akkor
    // NEM linkelünk csendben a rossz (idegen) entitásra — helyette pending
    // review-sort nyitunk (identity review). Ez akadályozza meg, hogy pl. egy
    // spanyol versenyben az argentin "Colón" entitás kössön a spanyol "Colón"
    // (vagy a forrás által tévesen küldött idegen csapat) helyett.
    let active = repo::active_ref(pool, source_id, entity_kind, source_entity_id)
        .await
        .map_err(db)?;
    let mut force_review = false;
    let mut skip_ref = false;
    // S318: a forrás-ref csak akkor linkelhet, ha a cél-entitás kontextusa
    // (nem/korosztály/ág) illeszkedik a megfigyelt kontextushoz. A tipplap és
    // a footballdata ugyanazt a csapat-slugot használja a férfi és a női
    // csapatra (pl. `granada`, `manchester-city`), ezért a ref önmagában
    // férfi entitásra mutat a női ligában. Ilyenkor a refet kihagyjuk, és a
    // név+kontextus lépés dönt (női entitás vagy review).
    // Az ország NEM része ennek az ellenőrzésnek: az ország-ütközést a fenti
    // S259 `force_review` kezeli (csak hazai azonos nevű entitás esetén), különben
    // egy stabil forrás-ID külföldi versenysorban (pl. sudani csapat ruandai
    // ligában) minden catchupnál új duplikált csapatot hozna létre.
    if let Some((entity_id, _method)) = &active
        && entity_kind == "team"
        && let Ok(Some(entity_ctx)) = repo::entity_context(pool, *entity_id).await
        && !context_matches(
            &IdentityContext {
                country_code: None,
                ..ctx.clone()
            },
            &IdentityContext {
                country_code: None,
                ..entity_ctx
            },
        )
    {
        // Csak a refet hagyjuk ki; a név+kontextus lépés dönthet (női
        // entitás vagy review). A force_review a country-ütközésre marad.
        skip_ref = true;
    }
    if let Some((entity_id, _method)) = &active
        && entity_kind == "team"
        && let Some(cc_raw) = ctx
            .country_code
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
    {
        let ctx_cc = cc_raw.to_uppercase();
        if let Ok(Some(entity_cc)) = repo::entity_country_code(pool, *entity_id).await
            && entity_cc.trim().to_uppercase() != ctx_cc
            && let Ok(hits) = repo::entities_by_normalized_name(pool, entity_kind, &folded).await
            && hits.iter().any(|e| {
                e.country_code
                    .as_deref()
                    .map(|c| c.trim().to_uppercase() == ctx_cc)
                    .unwrap_or(false)
            })
        {
            force_review = true;
        }
    }
    if !force_review
        && !skip_ref
        && let Some((entity_id, method)) = active
    {
        let m = match method.as_str() {
            "manual_review" => ResolveMethod::ManualReview,
            _ => ResolveMethod::ExactExternalId,
        };
        return Ok(Resolution::Exact {
            entity_id,
            method: m,
        });
    }

    // 2. crosswalk-lánc (strong/medium; minden elem aktív). A weak rung
    // sem Exact-et, sem jelöltet nem ad. S259: force_review esetén kihagyva.
    if !force_review && !skip_ref {
        for cw in repo::active_crosswalk(pool, source_slug, source_entity_id)
            .await
            .map_err(db)?
        {
            if cw.rung == "weak" {
                continue;
            }
            if let Some(target_source) = repo::source_id_by_code(pool, &cw.right_source)
                .await
                .map_err(db)?
                && let Some((entity_id, _)) =
                    repo::active_ref(pool, target_source, entity_kind, &cw.right_external_id)
                        .await
                        .map_err(db)?
            {
                return Ok(Resolution::Exact {
                    entity_id,
                    method: ResolveMethod::CrosswalkChain,
                });
            }
        }
    }

    // S1: az exact kulcs a foldolt név (ékezet + írásjel + whitespace nélkül);
    // a fuzzy jelöltképzés továbbra is a normalize_name/token_overlap marad.
    // (`folded` már a fenti S259-blokkban számolva.)

    // 3. review-olt alias + kontextus (pontosan 1 különböző entitás)
    let aliases = repo::reviewed_aliases_by_name(pool, &folded)
        .await
        .map_err(db)?;
    let alias_entities: HashSet<Uuid> = aliases
        .iter()
        .filter(|a| context_matches(ctx, &a.context()))
        .map(|a| a.entity_id)
        .collect();
    if !force_review
        && alias_entities.len() == 1
        && let Some(&entity_id) = alias_entities.iter().next()
    {
        return Ok(Resolution::Exact {
            entity_id,
            method: ResolveMethod::ReviewedAlias,
        });
    }

    // 4. egzakt foldolt név + kontextus, a kért fajta katalógusán
    // (pontosan 1).
    //
    // Referee-ág: csak TELJES név egyezése linkelhet automatikusan. A rövid
    // alak (pl. "M Oliver", "Fyfe, I. M.") egy másik játékvezetőre is
    // illeszkedhet, ezért az AGENTS.md §6 tiltja az automatikus fuzzy
    // entitás-összevonást — ilyenkor a találat csak review-jelölt lesz.
    // Női csapatnevek: a források ugyanazt a csapatot jelölő nélkül ("Granada"),
    // "W"/"Women" alakban ("Juventus W", "Granada Women") vagy zárójelesen
    // ("Juventus (W)") is küldhetik, a kanonikus katalógus pedig jelölővel
    // tárolja. A `fold_name` minden elválasztót és szóközt eldob, ezért
    // `granada` ≠ `granadaw`, és a 4. lépés nem talál. 2026-11-22-én 26 ilyen
    // pending team-sor volt (mind női csapat, gender=female/branch=women
    // kontextussal), a katalógusban pedig 17 markerelt női csapatnév.
    //
    // A jelölés FORMÁTUMÁTól függetlenül ugyanarra az egzakt kulcs-készletre
    // jutunk: a záró jelölő tokent levágva az alapnévre foldolunk, majd az
    // alapnévből képzett `fold(base)`, `fold(base)+"w"`,
    // `fold(base)+"women"` kulcsokat kérdezzük ki — a mai
    // `fold(proposed_name)` kulcs mellett. Ez nem fuzzy merge (AGENTS.md §6),
    // hanem további EGZAKT string-kulcs, amit a kontextus-egyezés és az
    // egyértelműség (pontosan 1 különböző entitás) tesz linkelhetővé. A férfi
    // ág viselkedése változatlan (egyetlen kulcs).
    let keys: Vec<String> = if entity_kind == "team" {
        exact_team_name_keys(proposed_name, ctx)
    } else {
        vec![folded.clone()]
    };
    let mut entities: Vec<repo::EntityRow> = Vec::new();
    for key in &keys {
        for entity in repo::entities_by_normalized_name(pool, entity_kind, key)
            .await
            .map_err(db)?
        {
            if !entities
                .iter()
                .any(|existing| existing.entity_id == entity.entity_id)
            {
                entities.push(entity);
            }
        }
    }
    let mut all_entities: Option<Vec<repo::EntityRow>> = None;
    let context_hits = |list: &[repo::EntityRow]| -> Vec<usize> {
        list.iter()
            .enumerate()
            .filter_map(|(index, e)| context_matches(ctx, &e.context()).then_some(index))
            .collect()
    };
    let mut name_hit_indices: Vec<usize> = context_hits(&entities);
    // Fordított klub-szó/marker egyezés: a tárolt kanonikus név is
    // `FK Sileks` / `Pyramids FC` / `Benfica II` / `Kolding IF W` alakú lehet,
    // miközben a forrás rövidebben (vagy más tartalékjelöléssel) küldi. A
    // meglévő exact kulcsok metszetét keressük a kontextus-egyezésű
    // entitásokon; továbbra sincs fuzzy merge.
    if entity_kind == "team" && name_hit_indices.is_empty() {
        let all = repo::entities_of_kind(pool, entity_kind)
            .await
            .map_err(db)?;
        let proposed_keys: std::collections::HashSet<&str> =
            keys.iter().map(String::as_str).collect();
        for entity in &all {
            if !context_matches(ctx, &entity.context()) {
                continue;
            }
            let stored_keys = exact_team_name_keys(&entity.canonical_name, ctx);
            if stored_keys
                .iter()
                .any(|key| proposed_keys.contains(key.as_str()))
                && !entities
                    .iter()
                    .any(|existing| existing.entity_id == entity.entity_id)
            {
                let new_index = entities.len();
                entities.push(entity.clone());
                name_hit_indices.push(new_index);
            }
        }
        all_entities = Some(all);
    }
    let name_hits: Vec<_> = name_hit_indices
        .iter()
        .map(|&index| &entities[index])
        .collect();
    let auto_link_exact = entity_kind != "referee" || is_full_person_name(proposed_name);
    if !force_review && name_hits.len() == 1 && auto_link_exact {
        return Ok(Resolution::Exact {
            entity_id: name_hits[0].entity_id,
            method: ResolveMethod::ExactName,
        });
    }

    // 5. fuzzy jelöltek (soha Exact) + többértelmű név jelöltjei
    let mut candidates: Vec<Candidate> = Vec::new();
    if name_hits.len() > 1 {
        for e in &name_hits {
            candidates.push(Candidate {
                entity_id: e.entity_id,
                score: 1.0,
                reason: "multiple_candidates",
            });
        }
    } else if let Some(hit) = name_hits.first().filter(|_| !auto_link_exact) {
        // Egzakt nevű, de nem linkelhető (rövid alakú) találat: a fajtaszűrt
        // jelöltlistán review-jelöltként jelenik meg, nem linkel.
        candidates.push(Candidate {
            entity_id: hit.entity_id,
            score: 1.0,
            reason: "fuzzy_candidate",
        });
    }
    let fuzzy_entities = match all_entities {
        Some(list) => list,
        None => repo::entities_of_kind(pool, entity_kind)
            .await
            .map_err(db)?,
    };
    for e in &fuzzy_entities {
        if !context_matches(ctx, &e.context()) {
            continue;
        }
        let score = token_overlap(proposed_name, &e.canonical_name);
        if score >= FUZZY_THRESHOLD && !candidates.iter().any(|c| c.entity_id == e.entity_id) {
            candidates.push(Candidate {
                entity_id: e.entity_id,
                score,
                reason: "fuzzy_candidate",
            });
        }
    }

    // 6. Candidates / NotFound — mindkettő pending review-sort nyit, kivéve ha
    // a hívó kifejezetten megjelenítés-only módot kért.
    if !options.open_review {
        return Ok(if candidates.is_empty() {
            Resolution::NotFound {
                queue_id: Uuid::nil(),
            }
        } else {
            Resolution::Candidates {
                candidates,
                queue_id: Uuid::nil(),
            }
        });
    }
    let reason = if force_review {
        "foreign_entity_in_domestic_context"
    } else if !candidates.is_empty() {
        if name_hits.len() > 1 {
            "multiple_candidates"
        } else {
            "fuzzy_candidate"
        }
    } else {
        "no_exact_match"
    };
    let candidate_ids: Vec<Uuid> = candidates.iter().map(|c| c.entity_id).collect();
    let queue_id = repo::upsert_pending_review(
        pool,
        &repo::NewReview {
            source_id: Some(source_id),
            entity_kind: entity_kind.into(),
            source_entity_id: source_entity_id.into(),
            candidate_entity_ids: serde_json::to_value(&candidate_ids)
                .map_err(|e| IdentityError::Db(e.to_string()))?,
            reason: reason.into(),
            proposed_name: proposed_name.into(),
            // Az IdentityContext nem Serialize (a domain crate tiszta marad),
            // ezért a kontextus JSON-t itt állítjuk elő, mezőnként.
            context: serde_json::json!({
                "country_code": ctx.country_code,
                "gender": ctx.gender,
                "age_group": ctx.age_group,
                "branch": ctx.branch,
            }),
        },
    )
    .await
    .map_err(db)?;
    if candidates.is_empty() {
        Ok(Resolution::NotFound { queue_id })
    } else {
        Ok(Resolution::Candidates {
            candidates,
            queue_id,
        })
    }
}

/// Igaz, ha a név TELJES személynévnek tekinthető: legalább két token, és
/// egyik token sem kezdőbetű (1 karakteres). A rövid alak — vezetéknév +
/// kezdőbetű, pl. "M Oliver", "Fyfe, I. M.", "P. A. Durkin" — tehát hamis,
/// csakúgy, mint az egytokenes (monogramm) név: ezeket konzervatívan nem
/// linkeljük automatikusan (AGENTS.md §6).
fn is_full_person_name(name: &str) -> bool {
    let folded = fold_keep_separators(name);
    let tokens: Vec<&str> = folded
        .split(|c: char| !c.is_alphanumeric())
        .filter(|token| !token.is_empty())
        .collect();
    tokens.len() >= 2 && tokens.iter().all(|token| token.chars().count() >= 2)
}

/// Igaz, ha a kontextus női meccset/versenyt jelez: `gender = "female"` vagy
/// `branch = "women"` (a séma a `core.team.gender`-t 'male'/'female'/'unknown',
/// a `core.team.branch`-t 'senior'/'reserve'/'youth'/'women' értékkel ismeri).
/// Csak ebben az irányban bővítjük a név-kulcsot jelölővel (lásd a 4. lépés).
fn is_women_context(ctx: &IdentityContext) -> bool {
    ctx.gender.as_deref() == Some("female") || ctx.branch.as_deref() == Some("women")
}

/// A női csapatnév záró jelölő-tokenjei FOLDOLT alakban: "W", "Women",
/// "Frauen", "Femenino"/"Femenina", "Femminile", "Női". Csak a név VÉGÉN,
/// önálló tokenként (szóközzel vagy zárójellel határolva) számítanak — így a
/// "Wolverhampton" vagy a "Juventus U19" érintetlen marad.
const WOMEN_NAME_MARKERS: [&str; 7] = [
    "w",
    "women",
    "frauen",
    "femenino",
    "femenina",
    "femminile",
    "noi",
];

/// A záró női jelölő nélküli alapnév, ha a NYERS név ilyet hordoz; egyébként
/// `None`. A visszaadott alak foldolatlan (a hívó foldolja), és csak akkor
/// nem üres, ha a jelölő levágása után maradt érdemi név.
///
/// A jelölés formátuma nem számít: "Juventus (W)", "Juventus(W)",
/// "Juventus W", "Juventus Women", "Ferencváros Női" → "Juventus",
/// "Ferencváros".
fn strip_women_marker(name: &str) -> Option<&str> {
    let trimmed = name.trim();
    // Zárójeles alak a név végén.
    if let Some(before_close) = trimmed.strip_suffix(')')
        && let Some(open) = before_close.rfind('(')
        && is_women_marker_token(&before_close[open + 1..])
    {
        let base = before_close[..open].trim_end();
        return (!base.is_empty()).then_some(base);
    }
    // Szóközzel határolt záró token.
    if let Some((before, last)) = trimmed.rsplit_once(char::is_whitespace)
        && is_women_marker_token(last)
    {
        let base = before.trim_end();
        return (!base.is_empty()).then_some(base);
    }
    None
}

/// Igaz, ha a token a szélein lévő írásjelek nélkül női jelölő ("W",
/// "(W)", "W)", "Women", "Női", …).
fn is_women_marker_token(token: &str) -> bool {
    let cleaned = token.trim_matches(|c: char| !c.is_alphanumeric());
    !cleaned.is_empty() && WOMEN_NAME_MARKERS.contains(&fold_keep_separators(cleaned).as_str())
}

/// Egzakt team-név kulcsok mindkét irányú, determinisztikus egyezéshez:
/// teljes fold, klub-szó nélküli alak, női marker-variánsok (női kontextusban)
/// és tartalékjelölő-variánsok (II <-> 2 <-> B). Csak exact string-kulcsok,
/// a kontextus-egyezés és az egyértelműség továbbra is kötelező.
fn exact_team_name_keys(name: &str, ctx: &IdentityContext) -> Vec<String> {
    let mut keys = vec![fold_name(name)];
    if let Some(base) = football_domain::identity::fold_name_without_club_tokens(name)
        && !keys.contains(&base)
    {
        keys.push(base);
    }
    if is_women_context(ctx) {
        let base = strip_women_marker(name).unwrap_or(name);
        let base_folded = fold_name(base);
        if !base_folded.is_empty() {
            for marker in ["", "w", "women", "noi"] {
                let key = format!("{base_folded}{marker}");
                if !keys.contains(&key) {
                    keys.push(key);
                }
            }
        }
    }
    // Tartalékcsapat-jelölő variánsok: csak ha a név utolsó tokenje jelölő.
    let trimmed = name.trim();
    if let Some((before, last)) = trimmed.rsplit_once(char::is_whitespace) {
        let last_folded = fold_keep_separators(last.trim_matches(|c: char| !c.is_alphanumeric()));
        if matches!(last_folded.as_str(), "ii" | "2" | "b") {
            for marker in ["II", "2", "B"] {
                let key = fold_name(&format!("{} {marker}", before.trim_end()));
                if !keys.contains(&key) {
                    keys.push(key);
                }
            }
        }
    }
    keys
}

#[cfg(test)]
mod tests {
    use super::{is_full_person_name, is_women_context, strip_women_marker};
    use football_domain::identity::IdentityContext;

    #[test]
    fn full_names_are_accepted() {
        assert!(is_full_person_name("Felix Zwayer"));
        assert!(is_full_person_name("Félix Zwayer"));
        assert!(is_full_person_name("Dr. Felix Zwayer"));
        assert!(is_full_person_name("van der Berg"));
    }

    #[test]
    fn short_forms_are_rejected() {
        assert!(!is_full_person_name("M. Oliver"));
        assert!(!is_full_person_name("M Oliver"));
        assert!(!is_full_person_name("A Beaton"));
        assert!(!is_full_person_name("Fyfe, I. M."));
        assert!(!is_full_person_name("Rowbotham, J"));
        assert!(!is_full_person_name("Zwayer"));
        assert!(!is_full_person_name(""));
    }

    #[test]
    fn women_context_is_detected_by_gender_or_branch() {
        let by_gender = IdentityContext {
            gender: Some("female".into()),
            ..Default::default()
        };
        let by_branch = IdentityContext {
            branch: Some("women".into()),
            ..Default::default()
        };
        let men = IdentityContext {
            gender: Some("male".into()),
            branch: Some("senior".into()),
            ..Default::default()
        };
        assert!(is_women_context(&by_gender));
        assert!(is_women_context(&by_branch));
        assert!(!is_women_context(&men));
        assert!(!is_women_context(&IdentityContext::default()));
    }

    #[test]
    fn women_marker_is_stripped_only_as_a_trailing_token() {
        for (name, base) in [
            ("Juventus (W)", "Juventus"),
            ("Juventus(W)", "Juventus"),
            ("Juventus (w)", "Juventus"),
            ("Juventus W", "Juventus"),
            ("Juventus Women", "Juventus"),
            ("Juventus Frauen", "Juventus"),
            ("Juventus Femenino", "Juventus"),
            ("Juventus Femenina", "Juventus"),
            ("Juventus Femminile", "Juventus"),
            ("Ferencváros Női", "Ferencváros"),
            ("FC Twente (W)", "FC Twente"),
            ("KIF Örebro (W)", "KIF Örebro"),
        ] {
            assert_eq!(strip_women_marker(name), Some(base), "név: {name}");
        }
        for name in [
            "Juventus",
            "Wolverhampton",
            "Juventus U19",
            "Juventus (U19)",
            "Juventus W FC",
            "Juventus Women's",
            "W",
            "",
        ] {
            assert_eq!(strip_women_marker(name), None, "név: {name}");
        }
    }
}
