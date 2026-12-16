use anyhow::{Context, Result};
use chrono::{DateTime, Utc};
use football_domain::{MatchResultSnapshot, MatchSnapshot, MatchStatus};
use sqlx::PgPool;
use uuid::Uuid;

use crate::normalized::{NormalizedDay, NormalizedMatch, NormalizedTeam};

pub struct Canonicalizer;

#[derive(Debug, Clone)]
pub struct MaterializedMatch {
    pub match_id: Uuid,
    /// A materializált meccshez mindkét csapat feloldott (fixture-seed ref
    /// vagy linker Exact) — konstrukció szerint igaz.
    pub identity_exact: bool,
    pub home_team_id: Uuid,
    pub away_team_id: Uuid,
    pub snapshot: MatchSnapshot,
    pub observation_ids: Vec<Uuid>,
}

#[derive(Debug, Clone)]
pub struct MaterializedDay {
    pub matches: Vec<MaterializedMatch>,
}

/// A forrás-sor melyik kanonikus meccshez kerül (S37b).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum MatchLink {
    /// Pontos natural-key találat vagy új meccs: a kanonikus sor írható.
    Exact { id: Uuid, reversed: bool },
    /// Név-variáns alapján linkelt sor: a kanonikus meccs adatai
    /// érintetlenek, csak a forrás-hozzájárulás és az odds kerül rá.
    Variant { id: Uuid, reversed: bool },
    /// S86: cross-source fixture-híd. A forrás verseny-neve (és/vagy a másik
    /// csapat neve) eltér, ezért a versenyen belüli keresés nem találta meg;
    /// az ország + kickoff + ID-szerint egyező csapat alapján linkelünk.
    Bridge(BridgeLink),
    /// S289: ugyanannak a forrás-rekordnak a folytatása (a forrás napokon át
    /// frissítheti ugyanazt a rekordot, pl. kickoff-eltolással). A kanonikus
    /// adatok érintetlenek: csak a forrás-hozzájárulás kerül a meccsre.
    Continuation { id: Uuid },
}

/// A híd által megtalált túlélő meccs (S86) a hozzá tartozó verseny/season és
/// csapat-azonosítókkal, hogy a materialize a túlélő kontextusába írjon.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct BridgeLink {
    id: Uuid,
    reversed: bool,
    competition_id: Uuid,
    season_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
}

/// A híd oldalhatásainak bemenete (a hívás helyén ismert kontextus).
struct BridgeResolution<'a> {
    bridge: BridgeLink,
    home: Uuid,
    away: Uuid,
    home_name: &'a str,
    away_name: &'a str,
    /// A most feloldott (esetleg újonnan létrehozott) verseny.
    resolved_competition_id: Uuid,
    /// A feloldott versenyt ebben a tranzakcióban hoztuk létre.
    competition_created: bool,
    /// A materialize indulásakor feloldott verseny (a merge-guardhoz).
    original_competition_id: Uuid,
    /// A megfigyelt verseny-név (a túlélő entitás aliasa).
    observed_competition_name: &'a str,
}

impl MatchLink {
    fn id(self) -> Uuid {
        match self {
            MatchLink::Exact { id, .. }
            | MatchLink::Variant { id, .. }
            | MatchLink::Continuation { id } => id,
            MatchLink::Bridge(bridge) => bridge.id,
        }
    }

    fn reversed(self) -> bool {
        match self {
            MatchLink::Exact { reversed, .. } | MatchLink::Variant { reversed, .. } => reversed,
            MatchLink::Bridge(bridge) => bridge.reversed,
            MatchLink::Continuation { .. } => false,
        }
    }

    fn writes_canonical(self) -> bool {
        matches!(self, MatchLink::Exact { .. })
    }
}

/// A meccs-identitás keresésének bemenete (natural-key + név-variáns).
struct MatchLookup<'a> {
    competition_id: Uuid,
    season_id: Uuid,
    /// A megfigyelt verseny neve (S249: NULL country hídjánál foldolt név).
    competition_name: String,
    fixture: &'a NormalizedMatch,
    /// A nap forrásának kódja (a forrás-rekord folytonosságához, S289).
    source_code: &'a str,
    home: Uuid,
    away: Uuid,
    home_name: &'a str,
    away_name: &'a str,
}

impl Canonicalizer {
    /// clubelo-pillanatkép upsertje `fact.club_elo`-ba (as-of + kötelező
    /// provenance; a klub-entitás kapcsolás a crosswalk későbbi lépése).
    pub async fn materialize_elo(
        pool: &PgPool,
        day: &crate::normalized::ClubEloDay,
    ) -> Result<usize> {
        let mut tx = pool.begin().await?;
        let mut written = 0usize;
        for row in &day.rows {
            sqlx::query(
                "INSERT INTO fact.club_elo
                 (country_code, club_name, as_of, elo, provenance, source, captured_at)
                 VALUES ($1,$2,$3,$4,$5,$6,$7)
                 ON CONFLICT (country_code, club_name, as_of) DO UPDATE SET
                   elo = EXCLUDED.elo,
                   provenance = EXCLUDED.provenance,
                   source = EXCLUDED.source,
                   captured_at = EXCLUDED.captured_at",
            )
            .bind(&row.country_code)
            .bind(&row.club_name)
            .bind(day.as_of)
            .bind(row.elo)
            .bind(&row.provenance)
            .bind(&day.source_code)
            .bind(day.captured_at)
            .execute(&mut *tx)
            .await?;
            written += 1;
        }
        tx.commit().await?;
        Ok(written)
    }

    pub async fn materialize(pool: &PgPool, day: &NormalizedDay) -> Result<MaterializedDay> {
        let mut tx = pool.begin().await?;

        // S21: a megfigyelt verseny-cím kanonizálása fix szótárral, hogy a
        // lokalizált/név-változat címek ne hozzanak létre új entitást.
        let competition = crate::competitions::canonicalize(&day.competition);

        // S9: a verseny országa ismeretlen lehet (kupa/nemzetközi) — ilyenkor
        // NULL; csak ismert kódnál hozunk létre ország-sort.
        // S42: a brit hazai nemzeteket a forrás `GB` kóddal, de a hazai névvel
        // adja („Anglia", „Skócia", „Wales"); a kódot a névvel együtt oldjuk
        // fel, hogy ne „Egyesült Királyság" alá kerüljön az angol liga.
        // Ha a forrás csak az ország nevét adja (pl. openfoot: "Iran", üres kóddal),
        // a névből oldjuk fel a kódot, hogy ne NULL országú verseny keletkezzen.
        let mut canonical_country = football_domain::identity::canonical_country_code_with_name(
            &competition.country_code,
            &competition.country_name,
        );
        if canonical_country.is_empty()
            && !competition.country_name.trim().is_empty()
            && let Some((code, _)) = crate::countries::by_english_name(&competition.country_name)
                .or_else(|| crate::countries::by_localized_title(&competition.country_name))
        {
            canonical_country = football_domain::identity::canonical_country_code(code);
        }
        // S317: a semleges kód (INT/XX/UNK/ZZ) nem valódi ország. Korábban
        // ilyenkor is létrejött egy ország-sor, és a verseny source-ref
        // lookupja emiatt kiszűrte a helyes, valódi országú versenyt
        // (pl. ESPN „Première Ligue|INT" → férfi Ligue 1). A semleges kód
        // ország-kontextus nélkül megy tovább, a név-alias pedig ország
        // nélkül csak azonos országú versenyt fogadhat el.
        let neutral_country =
            football_domain::identity::alias_country_code(Some(canonical_country.as_str()))
                .is_none();
        let country_id: Option<Uuid> = if canonical_country.is_empty() || neutral_country {
            None
        } else {
            Some(upsert_country(&mut tx, &canonical_country, &competition.country_name).await?)
        };
        let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code=$1")
            .bind(&day.source_code)
            .fetch_one(&mut *tx)
            .await
            .with_context(|| format!("ismeretlen forrás: {}", day.source_code))?;
        // S38: a research forrás create-on-miss módban új kanonikus csapatot
        // hozhat létre (név+ország+forrás-ID); ütközésnél (fuzzy jelölt)
        // marad a review. Más forrásokon a szigorú fail-closed marad.
        let identity_mode: String =
            sqlx::query_scalar("SELECT identity_mode FROM ops.source WHERE id=$1")
                .bind(source_id)
                .fetch_one(&mut *tx)
                .await
                .context("forrás identity_mode")?;
        let create_on_miss = identity_mode == "create_on_miss";

        // S81: a verseny-identitás egyetlen find-or-create szabálya a storage
        // helperben él (source-ref → fold alias → természetes kulcs → create);
        // id-hint is csak lookup után számít, vak create nincs. A forrás saját
        // verseny-azonosítóját is átadjuk, hogy az első létrehozáskor
        // source_entity_ref íródjon.
        let competition_resolution =
            football_storage::repositories::competition_identity::find_or_create_competition(
                &mut tx,
                &football_storage::repositories::competition_identity::CompetitionIdentity {
                    id_hint: competition.id,
                    name: &competition.name,
                    country_id,
                    country_code: if canonical_country.is_empty() {
                        None
                    } else {
                        Some(canonical_country.as_str())
                    },
                    tier: Some(competition.tier),
                    priority: Some(competition.priority),
                    source_id: Some(source_id),
                    source_entity_id: competition.source_entity_id.as_deref(),
                },
            )
            .await?;
        let mut competition_id = competition_resolution.competition_id;
        // S86: a cross-source híd csak az ebben a tranzakcióban létrehozott
        // versenyt olvaszthatja be a túlélőbe; a guardhoz kell az eredeti id.
        let original_competition_id = competition_id;
        // 2026-12-12: a forrás verseny-országa gyakran hiányzik (research:
        // "INT"), viszont a kanonikus verseny-entitás már tudja az országot
        // (pl. Liga MX → MX). A csapat-kontextushoz ezt kell használni,
        // különben egy azonos nevű külföldi klub rossz identitás-kontextust
        // ad, a helyes forrás-ref review-ba kerül, és a meccs eredménye
        // soha nem érkezik meg.
        let resolved_competition_country: String = sqlx::query_scalar(
            "SELECT COALESCE(co.code, '')
               FROM core.competition c
               LEFT JOIN core.country co ON co.id = c.country_id
              WHERE c.id = $1",
        )
        .bind(competition_id)
        .fetch_one(&mut *tx)
        .await?;
        let team_context_competition = if canonical_country.is_empty()
            || canonical_country == "INT"
            || canonical_country == "XX"
        {
            resolved_competition_country
        } else {
            canonical_country.clone()
        };

        let mut season_id = match day.season.id {
            Some(id) => id,
            None => sqlx::query_scalar(
                "SELECT id FROM core.season WHERE competition_id=$1 AND label=$2 LIMIT 1",
            )
            .bind(competition_id)
            .bind(&day.season.label)
            .fetch_optional(&mut *tx)
            .await?
            .unwrap_or_else(Uuid::now_v7),
        };

        sqlx::query(
            "INSERT INTO core.season (id, competition_id, label)
             VALUES ($1,$2,$3)
             ON CONFLICT (id) DO UPDATE SET label = EXCLUDED.label",
        )
        .bind(season_id)
        .bind(competition_id)
        .bind(&day.season.label)
        .execute(&mut *tx)
        .await?;

        let mut team_ids: std::collections::HashMap<String, Uuid> =
            std::collections::HashMap::new();
        for team in &day.teams {
            // Helyezés-placeholder (`5th ranked`): nem hozunk létre csapatot rá.
            if football_domain::identity::is_placeholder_team_name(&team.name) {
                tracing::debug!(
                    source = %day.source_code,
                    team = %team.name,
                    "helyezés-placeholder csapatnév: kihagyva"
                );
                continue;
            }
            // A csapatnév markerei (női ág, U-korosztály) felülírják a
            // versenyből származó kontextust: egy `X (W)` csapat nem kaphat
            // férfi genderű entitást csak azért, mert a verseny nevében nincs
            // női jelölő (S261). A linker és a tárolás ugyanazt látja.
            let team = &team_with_name_markers(team);
            match team.id {
                // Fixture-út: az id-hint kanonikus; a seed-ref a demóhoz tartozik.
                Some(team_id) => {
                    let team_country = team_country_id(&mut tx, team, country_id).await?;
                    upsert_team(&mut tx, team, team_country, day.source_code.as_str()).await?;
                    team_ids.insert(team.source_entity_id.clone(), team_id);
                }
                // Élő út: a fail-closed linker oldja fel; nem egzakt → kimarad.
                None => {
                    // Nemzetközi (INT/XX) versenyeknél a csapat országa a kanonikus
                    // névből jön — különben minden nemzeti csapat XX-re esne.
                    // Hazai ligában viszont a liga országa az elsődleges: a
                    // puszta név-egyezés külföldi azonos nevű klubot találhat
                    // (mért eset: mexikói "Guadalajara" → spanyol entitás).
                    let team_code = inferred_team_country_code(
                        &mut tx,
                        team,
                        &team_context_competition,
                        &competition.name,
                    )
                    .await?;
                    // A tárolt ország a **megfigyelt** kódból jön (INT → semleges,
                    // nem lesz belőle alias-ország); a liga országa csak az
                    // identitás-kontextushoz kell (team_code), hogy a helyes
                    // hazai entitást találja meg.
                    let country_team = NormalizedTeam {
                        country_code: team.country_code.clone(),
                        ..team.clone()
                    };
                    let team_country = team_country_id(&mut tx, &country_team, country_id).await?;
                    let ctx = football_domain::identity::IdentityContext {
                        country_code: if team_code.trim().is_empty() {
                            None
                        } else {
                            Some(team_code)
                        },
                        gender: Some(team.gender.clone()),
                        age_group: Some(team.age_group.clone()),
                        branch: Some(team.branch.clone()),
                    };
                    match football_identity::resolve(
                        pool,
                        source_id,
                        &day.source_code,
                        "team",
                        &team.source_entity_id,
                        &team.name,
                        &ctx,
                    )
                    .await
                    {
                        Ok(football_domain::identity::Resolution::Exact { entity_id, .. }) => {
                            // S119: a tényleges core.team.id-t használjuk (az
                            // entity_id régi adatoknál nem egyezhet a sor id-jével).
                            let live_id =
                                ensure_live_team(&mut tx, entity_id, &team.name, team_country)
                                    .await?;
                            team_ids.insert(team.source_entity_id.clone(), live_id);
                        }
                        Ok(football_domain::identity::Resolution::NotFound { queue_id })
                            if create_on_miss =>
                        {
                            let created = create_team_on_miss(
                                &mut tx,
                                &day.source_code,
                                &country_team,
                                team_country,
                                queue_id,
                            )
                            .await?;
                            team_ids.insert(team.source_entity_id.clone(), created);
                        }
                        Ok(_) => {
                            tracing::warn!(
                                source = %day.source_code,
                                team = %team.name,
                                "ismeretlen csapat: review-sor nyílt, a meccsek kimaradnak"
                            );
                        }
                        Err(err) => {
                            anyhow::bail!(
                                "identitás-feloldás hiba (fail-closed): {err} — {}",
                                team.name
                            );
                        }
                    }
                }
            }
        }

        let mut matches = Vec::new();
        let team_names: std::collections::HashMap<&str, &str> = day
            .teams
            .iter()
            .map(|t| (t.source_entity_id.as_str(), t.name.as_str()))
            .collect();

        for fixture_match in &day.matches {
            // S331: a verseny-név/szezon csak az aktuális fixture-re köthető,
            // nem szivároghat a nap többi meccsére. Csak akkor vesszük át a híd
            // versenyét a nap további meccseihez, ha a nap újonnan létrehozott
            // versenyét a híd ténylegesen beolvasztotta (különben egy létező
            // verseny cross-source hídja miatt a többi új meccs rossz
            // versenybe/szezonba íródna — 2026-12-10-es mérés: Liga 3 import
            // szétszóródott Primeira Liga / Liga 3 Group B / Zona A alá).
            let mut fixture_competition_id = competition_id;
            let mut fixture_season_id = season_id;
            let (Some(&home), Some(&away)) = (
                team_ids.get(&fixture_match.home_source_entity_id),
                team_ids.get(&fixture_match.away_source_entity_id),
            ) else {
                tracing::warn!(
                    source = %day.source_code,
                    home = %fixture_match.home_source_entity_id,
                    away = %fixture_match.away_source_entity_id,
                    "feloldatlan csapat: a meccs kimarad"
                );
                continue;
            };
            if home == away {
                tracing::warn!(
                    source = %day.source_code,
                    home = %fixture_match.home_source_entity_id,
                    away = %fixture_match.away_source_entity_id,
                    "azonos csapat mindkét oldalon: a meccs kimarad"
                );
                continue;
            }
            // Bracket-placeholder (`5th ranked`, `Winner of Group A`): nem
            // valódi fixture, a későbbi, feltöltött meccs majd bejön.
            let home_display = team_names
                .get(fixture_match.home_source_entity_id.as_str())
                .copied()
                .unwrap_or_default();
            let away_display = team_names
                .get(fixture_match.away_source_entity_id.as_str())
                .copied()
                .unwrap_or_default();
            if football_domain::identity::is_placeholder_team_name(home_display)
                || football_domain::identity::is_placeholder_team_name(away_display)
            {
                tracing::debug!(
                    source = %day.source_code,
                    home = home_display,
                    away = away_display,
                    "helyezés-placeholder csapat: a meccs kimarad"
                );
                continue;
            }

            // Fail-closed: ha ehhez a forrás-rekordhoz már van **rejected**
            // match-ref, a fixture kimarad. Nem hozunk létre és nem módosítunk
            // meccset, a ref `rejected` marad — különben a forrás újraküldése
            // visszanyitná a lezárt hidat (2026-12-10-i mérés). Audit:
            // `match_ref_rejected_skip`, naponta egyszer refenként.
            let rejected_ref: Option<Uuid> = sqlx::query_scalar(
                "SELECT id FROM identity.source_entity_ref
                  WHERE source_id = $1 AND entity_kind = 'match'
                    AND source_entity_id = $2 AND status = 'rejected'",
            )
            .bind(source_id)
            .bind(&fixture_match.source_match_id)
            .fetch_optional(&mut *tx)
            .await?;
            if let Some(ref_id) = rejected_ref {
                sqlx::query(
                    "INSERT INTO ops.audit_event
                       (id, actor, action, subject_kind, subject_id, detail)
                     SELECT $1, 'ingest', 'match_ref_rejected_skip', 'source_entity_ref', $2, $3
                      WHERE NOT EXISTS (
                        SELECT 1 FROM ops.audit_event e
                         WHERE e.action = 'match_ref_rejected_skip'
                           AND e.subject_id = $2
                           AND (e.created_at AT TIME ZONE 'UTC')::date = (now() AT TIME ZONE 'UTC')::date)",
                )
                .bind(Uuid::now_v7())
                .bind(ref_id)
                .bind(serde_json::json!({
                    "source_code": day.source_code,
                    "source_entity_id": fixture_match.source_match_id,
                    "reason": "rejected match-ref: a fixture kimarad (fail-closed)",
                }))
                .execute(&mut *tx)
                .await?;
                tracing::warn!(
                    source = %day.source_code,
                    match_ref = %fixture_match.source_match_id,
                    "lezárt match-ref: a fixture kimarad (fail-closed)"
                );
                continue;
            }

            // `reversed`: a forrás a meccset fordított hazai/vendég oldallal
            // listázza; ilyenkor a meglévő kanonikus sor az igazság, az
            // eredmény/statisztika nem írható, az odds oldalt cserélve megy.
            let home_name = team_names
                .get(fixture_match.home_source_entity_id.as_str())
                .copied()
                .unwrap_or_default();
            let away_name = team_names
                .get(fixture_match.away_source_entity_id.as_str())
                .copied()
                .unwrap_or_default();
            let link = match fixture_match.id {
                Some(id) => MatchLink::Exact {
                    id,
                    reversed: false,
                },
                None => match find_or_insert_match_id(
                    &mut tx,
                    &MatchLookup {
                        competition_id,
                        season_id,
                        competition_name: competition.name.clone(),
                        fixture: fixture_match,
                        source_code: &day.source_code,
                        home,
                        away,
                        home_name,
                        away_name,
                    },
                )
                .await?
                {
                    Some(link) => link,
                    None => continue,
                },
            };

            // S86: cross-source híd — a forrás más verseny-/csapatnévvel
            // hozza ugyanazt a fixture-t. A túlélő meccs kontextusába írunk:
            // a híd által feloldott másik csapatnévre pending alias, más
            // versenynél reviewed alias a túlélő versenyre, és a most
            // létrehozott 0 meccses versenyt beolvasztjuk, hogy ne maradjon
            // ghost verseny.
            if let MatchLink::Bridge(bridge) = link {
                let day_competition_merged = apply_cross_source_bridge(
                    &mut tx,
                    &BridgeResolution {
                        bridge,
                        home,
                        away,
                        home_name,
                        away_name,
                        resolved_competition_id: competition_id,
                        competition_created: competition_resolution.created,
                        original_competition_id,
                        observed_competition_name: &day.competition.name,
                    },
                )
                .await?;
                if bridge.competition_id != fixture_competition_id {
                    fixture_competition_id = bridge.competition_id;
                    fixture_season_id = bridge.season_id;
                    if day_competition_merged {
                        competition_id = bridge.competition_id;
                        season_id = bridge.season_id;
                    }
                } else if bridge.season_id != fixture_season_id {
                    fixture_season_id = bridge.season_id;
                    if day_competition_merged {
                        season_id = bridge.season_id;
                    }
                }
            }

            let match_id = link.id();
            let reversed = link.reversed();
            let status = parse_status(&fixture_match.status)?;

            // S90: a kanonikus státusz korrekciós szabálya. A forrás státusza
            // akkor írható a kanonikus sorra, ha a jelenlegi NEM eredményt
            // hordozó terminális (`finished`/`awarded`): a védett irány tehát
            // nem „minden terminális”, hanem a lejátszott, eredményes meccs.
            // Így a forrás javíthatja pl. a `canceled` → `postponed` vagy a
            // `postponed` → `finished` téves besorolást, de a már lejátszott
            // meccset nem viszi vissza nyitott/le nem játszott állapotba.
            // S228: a S216 által leállított placeholder sorokat a forrás
            // későbbi `canceled -> postponed` javítása sem élesztheti újra.
            let current: Option<(String, bool)> = sqlx::query_as(
                "SELECT status, duplicate_placeholder FROM core.match WHERE id = $1",
            )
            .bind(match_id)
            .fetch_optional(&mut *tx)
            .await?;
            let (current_status, duplicate_placeholder) = match current {
                Some((status, protected)) => (Some(status), protected),
                None => (None, false),
            };
            // S262: elavult payload újrajátszása nem veszítheti el a már
            // megfigyelt terminus eredményt. A provenance-kiválasztás a
            // legfrissebb megfigyelést követi; ha a futás payloadja nyitott,
            // de a forrás-kulcshoz tartozó legfrissebb eredményes terminus
            // megfigyelés lezárt, abból számolunk. A merge-szabály marad a
            // döntőbíró: terminálisból nyitottba továbbra sincs visszalépés.
            let mut incoming_status = status_db(status);
            let mut stored_terminal: Option<(MatchStatus, MatchResultSnapshot)> = None;
            if current_status.as_deref().is_some_and(is_open_status) {
                let row: Option<(String, serde_json::Value)> = sqlx::query_as(
                    "SELECT o.normalized_payload->>'status', o.normalized_payload->'result'
                       FROM stage.observation o
                       JOIN ops.source s ON s.id = o.source_id
                      WHERE s.code = $1 AND o.entity_kind = 'match'
                        AND o.aspect = 'match_core' AND o.source_record_key = $2
                        AND o.normalized_payload->>'status' IN ('finished','awarded')
                        AND o.normalized_payload->'result' IS NOT NULL
                        AND o.normalized_payload->'result' <> 'null'::jsonb
                      ORDER BY o.observed_at DESC LIMIT 1",
                )
                .bind(&day.source_code)
                .bind(&fixture_match.source_match_id)
                .fetch_optional(&mut *tx)
                .await?;
                if let Some((stored_status, value)) = row
                    && let Some(snapshot) = stored_result_snapshot(&value)
                {
                    let parsed = parse_status(&stored_status)?;
                    let stored_db = status_db(parsed);
                    if matches!(
                        merge_status_guarded(
                            current_status.as_deref(),
                            stored_db,
                            duplicate_placeholder
                        ),
                        StatusMerge::Write(_)
                    ) {
                        tracing::info!(
                            source = %day.source_code,
                            match_id = %match_id,
                            payload_status = incoming_status,
                            stored_status = stored_db,
                            "elavult payload: a tárolt terminus megfigyelésből számolok"
                        );
                        incoming_status = stored_db;
                        stored_terminal = Some((parsed, snapshot));
                    }
                }
            }
            let merge = merge_status_guarded(
                current_status.as_deref(),
                incoming_status,
                duplicate_placeholder,
            );
            // Ha a szabály nem engedi a felülírást, a jelenlegi kanonikus
            // státusz marad az effektív állapot (nem az érkező).
            let effective_status = match merge {
                StatusMerge::Write(status) => status,
                StatusMerge::Unchanged | StatusMerge::Frozen => {
                    current_status.as_deref().unwrap_or(incoming_status)
                }
            };
            // A link bizalmi szintje a naplózáshoz: Exact = 1.0, variáns/híd = 0.9.
            let link_confidence = if link.writes_canonical() { 1.0 } else { 0.9 };
            match merge {
                StatusMerge::Frozen => {
                    if let Some(current) = current_status.as_deref() {
                        tracing::warn!(
                            source = %day.source_code,
                            match_id = %match_id,
                            old = current,
                            new = incoming_status,
                            ok = if duplicate_placeholder {
                                "S216 duplikátum-placeholder védett"
                            } else {
                                "eredményt hordozó terminálisból nincs visszalépés"
                            },
                            link_confidence,
                            "kanonikus státusz fagyasztva"
                        );
                    }
                }
                StatusMerge::Write(status) => {
                    if let Some(current) = current_status.as_deref()
                        && current != status
                    {
                        tracing::info!(
                            source = %day.source_code,
                            match_id = %match_id,
                            old = current,
                            new = status,
                            link_confidence,
                            "kanonikus státusz frissítve a forrás szerint"
                        );
                    }
                }
                StatusMerge::Unchanged => {}
            }

            if reversed {
                tracing::warn!(
                    source = %day.source_code,
                    match_id = %match_id,
                    home = %fixture_match.home_source_entity_id,
                    away = %fixture_match.away_source_entity_id,
                    "fordított oldalú forrás-sor: a kanonikus meccs adatai érintetlenek"
                );
            } else if matches!(link, MatchLink::Bridge(_)) {
                tracing::info!(
                    source = %day.source_code,
                    match_id = %match_id,
                    home = %fixture_match.home_source_entity_id,
                    away = %fixture_match.away_source_entity_id,
                    "cross-source fixture-híd: a kanonikus meccshez linkelve, az adatai érintetlenek (S86)"
                );
            } else if matches!(link, MatchLink::Continuation { .. }) {
                tracing::info!(
                    source = %day.source_code,
                    match_id = %match_id,
                    "forrás-rekord folytonosság: a meglévő kanonikus meccshez linkelve, az adatai érintetlenek (S289)"
                );
            } else if !link.writes_canonical() {
                tracing::warn!(
                    source = %day.source_code,
                    match_id = %match_id,
                    home = %fixture_match.home_source_entity_id,
                    away = %fixture_match.away_source_entity_id,
                    "név-variáns forrás-sor: a kanonikus meccshez linkelve, az adatai érintetlenek (S37b)"
                );
            } else {
                sqlx::query(
                    "INSERT INTO core.match
                 (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                  kickoff_at, kickoff_precision, competition_timezone, status)
                 VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
                 ON CONFLICT (id) DO UPDATE SET
                   -- S211: a források, amelyek nem adnak fordulót, nem
                   -- törölhetik a már rögzítettet (NULL felülírás ellen).
                   round_label = COALESCE(EXCLUDED.round_label, core.match.round_label),
                   home_team_id = EXCLUDED.home_team_id,
                   away_team_id = EXCLUDED.away_team_id,
                   -- S153: az `exact` nem ragadó — ha a tárolt érték maga
                   -- éjfél UTC (placeholder) és a forrás `date_only`-ra javítja,
                   -- azt át kell venni. A valódi, nem-éjféli időt továbbra sem
                   -- írja felül egy bizonytalabb forrás.
                   kickoff_at = CASE
                     WHEN EXCLUDED.kickoff_precision = 'exact'
                       OR core.match.kickoff_precision = 'date_only'
                       OR (core.match.kickoff_at AT TIME ZONE 'UTC')::time = '00:00:00'
                     THEN EXCLUDED.kickoff_at ELSE core.match.kickoff_at END,
                   kickoff_precision = CASE
                     WHEN EXCLUDED.kickoff_precision = 'exact' THEN 'exact'
                     WHEN core.match.kickoff_precision = 'date_only' THEN 'date_only'
                     WHEN (core.match.kickoff_at AT TIME ZONE 'UTC')::time = '00:00:00'
                       THEN 'date_only'
                     ELSE 'exact' END,
                   status = EXCLUDED.status,
                   updated_at = now()",
                )
                .bind(match_id)
                .bind(fixture_competition_id)
                .bind(fixture_season_id)
                .bind(&fixture_match.round_label)
                .bind(home)
                .bind(away)
                .bind(fixture_match.kickoff_at)
                .bind(&fixture_match.kickoff_precision)
                .bind(&fixture_match.competition_timezone)
                .bind(effective_status)
                .execute(&mut *tx)
                .await?;
            }

            // S86/S37b: híd- és név-variáns linknél a kanonikus sor már
            // létezik (a link a kanonikus id-t hordozza), ezért a kickoff-,
            // csapat- és versenymezeit nem írjuk felül — de a monoton
            // státuszt igen, különben a lezárt meccs örökre `scheduled`
            // marad, miközben a forrás eredményt ad (S90).
            // A státusz orientációfüggetlen: tükrözött linknél is írható.
            if !link.writes_canonical()
                && let StatusMerge::Write(merged) = merge
            {
                sqlx::query("UPDATE core.match SET status = $2, updated_at = now() WHERE id = $1")
                    .bind(match_id)
                    .bind(merged)
                    .execute(&mut *tx)
                    .await?;
            }

            // S236: a híd/név-variáns út eddig csak a státuszt írta, ezért egy
            // helyőrző 00:00Z `exact` sor `exact` maradt, miközben minden
            // linkelt obszerváció `date_only`-t mond. A pontosságot monoton
            // módon rontjuk: csak a 00:00Z placeholdert és csak exact→date_only
            // irányban; valódi időt nem írunk felül.
            if !link.writes_canonical() && fixture_match.kickoff_precision == "date_only" {
                sqlx::query(
                    "UPDATE core.match
                     SET kickoff_precision = 'date_only', updated_at = now()
                     WHERE id = $1
                       AND kickoff_precision = 'exact'
                       AND (kickoff_at AT TIME ZONE 'UTC')::time = '00:00:00'",
                )
                .bind(match_id)
                .execute(&mut *tx)
                .await?;
            }

            // S-S260: a visszafelé irányú (S236) rontás után a pontos forrás
            // visszaállíthatja a valódi időt a MEGLEVŐ entitáson. Kizárólag
            // akkor, ha a beadott forrás `exact`, a tárolt sor `date_only` és
            // a link már híd/név-variáns révén ugyanarra a meccsre mutat
            // (tehát nem insert és nem false-positive híd). A kickoff dátuma
            // egyezik; a pontos időt a forrás adja, nem mi találjuk ki.
            if !link.writes_canonical() && fixture_match.kickoff_precision == "exact" {
                sqlx::query(
                    "UPDATE core.match
                     SET kickoff_at = $2, kickoff_precision = 'exact', updated_at = now()
                     WHERE id = $1
                       AND kickoff_precision = 'date_only'
                       AND (kickoff_at AT TIME ZONE 'UTC')::date = $2::date",
                )
                .bind(match_id)
                .bind(fixture_match.kickoff_at)
                .execute(&mut *tx)
                .await?;
            }

            // S37b: meccs-szintű forrás-híd (eddig csak csapat-szintű volt).
            // Név-variáns linknél alacsonyabb bizalmi szint, hogy a
            // későbbi audit lássa, nem ID-egyezés hozta létre.
            let ref_confidence = if link.writes_canonical() { 1.0 } else { 0.9 };
            sqlx::query(
                "INSERT INTO identity.source_entity_ref
                 (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence)
                 VALUES ($1,$2,'match',$3,$4,'exact_external_id',$5)
                 ON CONFLICT (source_id, entity_kind, source_entity_id)
                 DO UPDATE SET entity_id = EXCLUDED.entity_id,
                               status = 'active',
                               confidence = EXCLUDED.confidence
                  WHERE source_entity_ref.status = 'active'",
            )
            .bind(Uuid::now_v7())
            .bind(source_id)
            .bind(&fixture_match.source_match_id)
            .bind(match_id)
            .bind(ref_confidence)
            .execute(&mut *tx)
            .await?;

            // A snapshot a kanonikus, effektív állapotot írja le: terminus
            // megfigyelésből származó eredménynél annak státuszát, különben a
            // payloadét (S262).
            let status = stored_terminal
                .as_ref()
                .map(|(stored, _)| *stored)
                .unwrap_or(status);
            let mut result = match &stored_terminal {
                Some((_, snapshot)) => Some(snapshot.clone()),
                None => fixture_match.result.as_ref().map(|r| MatchResultSnapshot {
                    home_ft: r.home_ft,
                    away_ft: r.away_ft,
                    home_ht: r.home_ht,
                    away_ht: r.away_ht,
                    home_et: r.home_et,
                    away_et: r.away_et,
                    home_pens: r.home_pens,
                    away_pens: r.away_pens,
                    validity: football_domain::StoredResultValidity::Valid,
                }),
            };
            // A forrás saját orientációjában adja az eredményt. Ha a link
            // tükrözött (a forrás home/away oldala a kanonikushoz képest
            // fordított), a gólszámokat a kanonikus orientációra kell
            // fordítani — enélkül a lezárt eredmény eldobódna vagy rossz
            // oldalra kerülne. A csapatpár ugyanaz, ezért a csere
            // determinisztikus, nem találgatás.
            if reversed && let Some(snapshot) = result.as_mut() {
                std::mem::swap(&mut snapshot.home_ft, &mut snapshot.away_ft);
                std::mem::swap(&mut snapshot.home_ht, &mut snapshot.away_ht);
                std::mem::swap(&mut snapshot.home_et, &mut snapshot.away_et);
                std::mem::swap(&mut snapshot.home_pens, &mut snapshot.away_pens);
            }
            // Terminus megfigyelésből származó eredménynél nincs payload-oldali
            // döntési mód (a forrás csak a gólszámot adja).
            let decided_by = if stored_terminal.is_some() {
                None
            } else {
                fixture_match
                    .result
                    .as_ref()
                    .and_then(|r| r.decided_by.as_deref())
            };

            // S90: az eredmény csak konzisztens státusz mellett írható. A
            // név-variáns és híd-linkelt forrás-sor eddig mindenképp kiírta
            // az eredményt, miközben a kanonikus státusz `scheduled` maradt
            // (26 meccs 2026-11-21-én, pl. Real Sociedad B–Cadiz). Most a
            // státusz és az eredmény együtt mozog: élő/terminális státusz
            // mellett írunk eredményt, nyitott státusz mellett pedig csak az
            // Exact forrás törölheti a régi eredményt (a variáns forrás nem
            // a kanonikus sor pillanatképe).
            let result_consistent = status_admits_result(effective_status);
            let frozen = matches!(merge, StatusMerge::Frozen);
            if reversed && result.is_some() {
                tracing::info!(
                    source = %day.source_code,
                    match_id = %match_id,
                    "fordított oldalú eredmény: a kanonikus orientációra fordítva írjuk"
                );
            }
            match (result.as_ref(), result_consistent) {
                (Some(_), true) if frozen => {
                    // Védett terminális: a forrás ellentmondó eredménye nem
                    // írhatja felül a lejátszott meccs eredményét.
                    tracing::warn!(
                        source = %day.source_code,
                        match_id = %match_id,
                        status = effective_status,
                        "eredményt hordozó terminális meccs eredményét nem írjuk felül"
                    );
                }
                (Some(snapshot), true) => {
                    persist_result(&mut tx, match_id, Some(snapshot), decided_by).await?;
                }
                (Some(_), false) => {
                    tracing::warn!(
                        source = %day.source_code,
                        match_id = %match_id,
                        status = effective_status,
                        "a forrás eredményt ad, de a kanonikus státusz nem engedi: nem írjuk"
                    );
                }
                (None, false) if link.writes_canonical() => {
                    // Exact forrás, nyitott státusz: nincs (még) eredmény.
                    persist_result(&mut tx, match_id, None, None).await?;
                }
                (None, _) => {}
            }

            let observation_ids =
                observations_for_match(&mut tx, &day.source_code, &fixture_match.source_match_id)
                    .await?;

            for field in [
                "home_team_id",
                "away_team_id",
                "kickoff_at",
                "status",
                "result",
            ] {
                // A csapat- és kickoff-mezők tükrözött forrásnál a forrás
                // saját orientációját hordozzák, ezért azokra nem írunk
                // provenance-t; a státusz és az eredmény orientációfüggetlen.
                if reversed && matches!(field, "home_team_id" | "away_team_id" | "kickoff_at") {
                    continue;
                }
                if let Some(observation_id) = observation_ids.first() {
                    // S149: a mező értékét a legfrissebb obszerváció írta felül
                    // (UPSERT), ezért az audit-kijelölésnek is hozzá kell igazodnia.
                    // Régen a legelső sor maradt `is_selected=true`, így a
                    // provenance elavult értékre mutatott (pl. kickoff 13:15,
                    // mikor a forrás már 14:00-at adott). Két lépés: az
                    // `uq_provenance_selected_field` miatt előbb ki kell
                    // jelölni a régit, csak utána lehet az újat kiválasztani.
                    sqlx::query(
                        "UPDATE fact.provenance p
                         SET is_selected=false
                         WHERE p.subject_kind='match' AND p.subject_id=$1
                           AND p.field_key=$2 AND p.is_selected
                           AND p.observation_id <> $3
                           AND (SELECT o.observed_at FROM stage.observation o
                                WHERE o.id=p.observation_id)
                               < (SELECT o.observed_at FROM stage.observation o
                                  WHERE o.id=$3)",
                    )
                    .bind(match_id)
                    .bind(field)
                    .bind(observation_id)
                    .execute(&mut *tx)
                    .await?;

                    sqlx::query(
                        "INSERT INTO fact.provenance
                         (subject_kind, subject_id, field_key, observation_id,
                          is_selected, policy_version, valid_from)
                         VALUES (
                           'match',$1,$2,$3,
                           NOT EXISTS (
                             SELECT 1 FROM fact.provenance p
                             WHERE p.subject_kind='match' AND p.subject_id=$1
                               AND p.field_key=$2 AND p.is_selected
                               AND p.observation_id <> $3
                           ),
                           'fixture-1.0',$4
                         )
                         ON CONFLICT (subject_kind, subject_id, field_key, observation_id)
                         DO UPDATE SET is_selected=EXCLUDED.is_selected,
                                       valid_from=EXCLUDED.valid_from",
                    )
                    .bind(match_id)
                    .bind(field)
                    .bind(observation_id)
                    .bind(Utc::now())
                    .execute(&mut *tx)
                    .await?;
                }
            }

            matches.push(MaterializedMatch {
                match_id,
                identity_exact: true,
                home_team_id: home,
                away_team_id: away,
                snapshot: MatchSnapshot {
                    id: match_id,
                    home_team_id: home,
                    away_team_id: away,
                    kickoff_at: fixture_match.kickoff_at,
                    status,
                    result,
                },
                observation_ids,
            });

            // Odds csak a materializált meccshez (a kimaradóknak nincs kanonikus
            // sora → FK-sértés lenne).
            if let Some(odds) = &fixture_match.odds {
                write_odds(
                    &mut tx,
                    match_id,
                    source_id,
                    day.captured_at,
                    odds,
                    reversed,
                )
                .await?;
            }
            // S90: a stadion és az időjárás nem oldal-függő (a `reversed`
            // csak a hazai/vendég szerepet cseréli), ezért a fordított oldalú
            // forrás-sor is adhatja — a stats-cal ellentétben.
            if let Some(environment) = &fixture_match.environment
                && !environment.is_empty()
            {
                write_environment(&mut tx, match_id, source_id, environment).await?;
            }
            // S113: a research gazdag szekciói; az as-of a detail saját
            // generated_at ideje, hiány esetén a napi envelope ideje.
            if let Some(insight) = &fixture_match.insight
                && insight.is_object()
            {
                let captured_at = insight
                    .get("captured_at")
                    .and_then(|v| v.as_str())
                    .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
                    .map(|d| d.with_timezone(&Utc))
                    .unwrap_or(day.captured_at);
                football_storage::repositories::match_insight::upsert(
                    &mut *tx,
                    match_id,
                    source_id,
                    captured_at,
                    insight,
                )
                .await?;
            }
            // S181: kattintható forráslinkek, ugyanazzal az as-of idővel.
            if let Some(links) = &fixture_match.links
                && links.is_array()
            {
                let captured_at = links
                    .as_array()
                    .and_then(|items| items.first())
                    .and_then(|item| item.get("captured_at"))
                    .and_then(|v| v.as_str())
                    .and_then(|s| DateTime::parse_from_rfc3339(s).ok())
                    .map(|d| d.with_timezone(&Utc))
                    .unwrap_or(day.captured_at);
                football_storage::repositories::match_link::upsert(
                    &mut *tx,
                    match_id,
                    source_id,
                    captured_at,
                    links,
                )
                .await?;
            }
            if !reversed {
                if let Some(stats) = &fixture_match.stats {
                    write_stats(&mut tx, match_id, source_id, day.captured_at, stats).await?;
                }
                if !fixture_match.team_stats.is_empty() {
                    write_team_stats(
                        &mut tx,
                        match_id,
                        source_id,
                        day.captured_at,
                        &fixture_match.team_stats,
                    )
                    .await?;
                }
                // S82: a research eseményei; fordított oldalú forrás-sornál a
                // kanonikus oldalak nem írhatók át (a stats/eredmény mintájára).
                if !fixture_match.incidents.is_empty() {
                    write_incidents(
                        &mut tx,
                        match_id,
                        source_id,
                        day.captured_at,
                        &fixture_match.incidents,
                    )
                    .await?;
                }
                if let Some(name) = &fixture_match.referee {
                    link_referee(
                        pool,
                        &mut tx,
                        RefereeLink {
                            source_id,
                            source_code: &day.source_code,
                            match_id,
                            competition_id: fixture_competition_id,
                            name,
                            country_code: fixture_match.referee_country.as_deref(),
                            captured_at: day.captured_at,
                        },
                    )
                    .await?;
                }
            }
        }

        if let Some(standings) = &day.standings {
            for standing in standings {
                let Some(&team_id) = team_ids.get(&standing.team_source_entity_id) else {
                    continue;
                };
                sqlx::query(
                    "INSERT INTO core.standing (season_id, team_id, position, source_id, captured_at)
                     VALUES ($1,$2,$3,$4,$5)
                     ON CONFLICT (season_id, team_id) DO UPDATE SET
                       position = EXCLUDED.position,
                       source_id = EXCLUDED.source_id,
                       captured_at = EXCLUDED.captured_at",
                )
                .bind(season_id)
                .bind(team_id)
                .bind(standing.position)
                .bind(source_id)
                .bind(day.captured_at)
                .execute(&mut *tx)
                .await?;
            }
        }

        tx.commit().await?;
        Ok(MaterializedDay { matches })
    }
}

async fn upsert_country(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    code: &str,
    name: &str,
) -> Result<Uuid> {
    // S41: a tárolt ország-kód kanonikus alakja (ISO3 → ISO2, brit alrégiók),
    // hogy ne keletkezzen `ESP` sor az `ES` mellett.
    let code = football_domain::identity::canonical_country_code(code);
    let name = name.trim();
    // Ha a forrás a nevet kódként adja (pl. "NED"), ne írjuk felül vele a
    // rendes megjelenített nevet.
    let code_like =
        !name.is_empty() && name.len() <= 3 && name.chars().all(|c| c.is_ascii_uppercase());
    let name = if name.is_empty() || code_like {
        code.as_str()
    } else {
        name
    };
    sqlx::query_scalar(
        "INSERT INTO core.country (id, code, name)
         VALUES ($1,$2,$3)
         ON CONFLICT (code) DO UPDATE SET name = CASE
             WHEN core.country.name IS NULL
               OR core.country.name = ''
               OR core.country.name = core.country.code
             THEN EXCLUDED.name
             ELSE core.country.name
         END
         RETURNING id",
    )
    .bind(Uuid::now_v7())
    .bind(&code)
    .bind(name)
    .fetch_one(&mut **tx)
    .await
    .map_err(Into::into)
}

async fn upsert_entity(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    id: Uuid,
    kind: &str,
    name: &str,
) -> Result<()> {
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name)
         VALUES ($1,$2,$3)
         ON CONFLICT (id) DO UPDATE SET canonical_name = EXCLUDED.canonical_name",
    )
    .bind(id)
    .bind(kind)
    // A forrásnév vezérlőkaraktert hozhat (mért eset: form feed a névben);
    // a kanonikus névbe nem kerülhet be, mert elrontja az exportokat.
    .bind(football_domain::identity::sanitize_display_name(name))
    .execute(&mut **tx)
    .await?;
    Ok(())
}

/// S38 create-on-miss: a forrás új kanonikus csapatot hoz létre. Csak akkor
/// fut, ha a linker NEM talált jelöltet (`NotFound`); fuzzy jelöltnél a
/// review-sor marad (nincs automatikus összevonás).
async fn create_team_on_miss(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    source_code: &str,
    team: &NormalizedTeam,
    country_id: Option<Uuid>,
    queue_id: Uuid,
) -> Result<Uuid> {
    let team_id = Uuid::now_v7();
    let normalized = NormalizedTeam {
        id: Some(team_id),
        source_entity_id: team.source_entity_id.clone(),
        name: team.name.clone(),
        country_code: team.country_code.clone(),
        gender: team.gender.clone(),
        age_group: team.age_group.clone(),
        branch: team.branch.clone(),
    };
    upsert_team(tx, &normalized, country_id, source_code).await?;

    // S1.6: az alias országa a kanonikus ISO2-kód (a `country_team` már a
    // kikövetkeztetett országot hordozza), semleges kódnál (XX/INT/UNK/ZZ/üres)
    // NULL — soha nem nyers INT/XX/üres. A `lang` semleges 'und' a hamis 'hu'
    // helyett; a unique kulcsot ez nem zavarja, mert a lang a kulcs része és
    // az INSERT `ON CONFLICT DO NOTHING`.
    sqlx::query(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, gender, age_group, branch,
          status, method)
         VALUES ($1,$2,$3,'und',$4,$5,$6,$7,'reviewed','import')
         ON CONFLICT DO NOTHING",
    )
    .bind(Uuid::now_v7())
    .bind(team_id)
    .bind(&team.name)
    .bind(football_domain::identity::alias_country_code(Some(
        team.country_code.as_str(),
    )))
    .bind(&team.gender)
    .bind(&team.age_group)
    .bind(&team.branch)
    .execute(&mut **tx)
    .await?;

    sqlx::query(
        "UPDATE identity.review_queue
         SET status='approved', decided_by='create_on_miss', decided_at=now(),
             candidate_entity_ids=$2,
             decision_note='S38: új csapat a forrásból (create-on-miss)'
         WHERE id=$1",
    )
    .bind(queue_id)
    .bind(serde_json::json!([team_id]))
    .execute(&mut **tx)
    .await?;

    tracing::info!(
        source = %source_code,
        team = %team.name,
        %team_id,
        "új kanonikus csapat a forrásból (create-on-miss)"
    );
    Ok(team_id)
}

/// A forrásból jövő csapat-kontextus (gender/age_group/branch) egyesítése a
/// csapatnév markereivel (női ág, U-korosztály). Egy helyen, hogy a linker és
/// a tárolás ugyanazt a kontextust lássa: `X (W)` nem válhat férfi entitássá
/// csak azért, mert a verseny nevében nincs női jelölő (S261).
fn team_with_name_markers(team: &NormalizedTeam) -> NormalizedTeam {
    let base = football_domain::identity::IdentityContext {
        country_code: None,
        gender: Some(team.gender.clone()),
        age_group: Some(team.age_group.clone()),
        branch: Some(team.branch.clone()),
    };
    let (ctx, _notes) = football_domain::identity::merge_name_markers(&team.name, &base);
    NormalizedTeam {
        gender: ctx.gender.unwrap_or_else(|| team.gender.clone()),
        age_group: ctx.age_group.unwrap_or_else(|| team.age_group.clone()),
        branch: ctx.branch.unwrap_or_else(|| team.branch.clone()),
        ..team.clone()
    }
}

async fn upsert_team(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    team: &NormalizedTeam,
    country_id: Option<Uuid>,
    source_code: &str,
) -> Result<()> {
    let team_id = team.id.unwrap_or_else(Uuid::now_v7);
    upsert_entity(tx, team_id, "team", &team.name).await?;

    sqlx::query(
        "INSERT INTO core.team
         (id, entity_id, country_id, name, gender, age_group, branch)
         VALUES ($1,$1,$2,$3,$4,$5,$6)
         -- S119: a core.team entity_id UNIQUE (team_entity_id_key); a create-
         -- on-miss mindig új id-t ad, de az entitás már létezhet (pl. egy másik
         -- forrásnap ugyanazt a csapatot hozta létre) — az id-only ON CONFLICT
         -- nem fogta, és a job `duplicate key` hibával bukott. Az entity_id-n
         -- kell ütköztetni; az id megegyezik vele ($1,$1).
         ON CONFLICT (entity_id) DO UPDATE SET
           name = EXCLUDED.name,
           country_id = COALESCE(EXCLUDED.country_id, core.team.country_id),
           gender = EXCLUDED.gender,
           age_group = EXCLUDED.age_group,
           branch = EXCLUDED.branch",
    )
    .bind(team_id)
    .bind(country_id)
    .bind(football_domain::identity::sanitize_display_name(&team.name))
    .bind(&team.gender)
    .bind(&team.age_group)
    .bind(&team.branch)
    .execute(&mut **tx)
    .await?;

    let source_id: Uuid = sqlx::query_scalar("SELECT id FROM ops.source WHERE code=$1")
        .bind(source_code)
        .fetch_one(&mut **tx)
        .await?;

    sqlx::query(
        "INSERT INTO identity.source_entity_ref
         (id, source_id, entity_kind, source_entity_id, entity_id, method)
         VALUES ($1,$2,'team',$3,$4,'fixture_seed')
         ON CONFLICT (source_id, entity_kind, source_entity_id)
         DO UPDATE SET entity_id = EXCLUDED.entity_id, status = 'active'",
    )
    .bind(Uuid::now_v7())
    .bind(source_id)
    .bind(&team.source_entity_id)
    .bind(team_id)
    .execute(&mut **tx)
    .await?;

    Ok(())
}

async fn persist_result(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    result: Option<&MatchResultSnapshot>,
    decided_by: Option<&str>,
) -> Result<()> {
    let Some(result) = result else {
        sqlx::query("DELETE FROM core.match_result WHERE match_id=$1")
            .bind(match_id)
            .execute(&mut **tx)
            .await?;
        return Ok(());
    };

    sqlx::query(
        "INSERT INTO core.match_result
         (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
          home_pens, away_pens, decided_by)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
         ON CONFLICT (match_id) DO UPDATE SET
           home_ft=EXCLUDED.home_ft, away_ft=EXCLUDED.away_ft,
           home_ht=EXCLUDED.home_ht, away_ht=EXCLUDED.away_ht,
           home_et=EXCLUDED.home_et, away_et=EXCLUDED.away_et,
           home_pens=EXCLUDED.home_pens, away_pens=EXCLUDED.away_pens,
           decided_by=EXCLUDED.decided_by",
    )
    .bind(match_id)
    .bind(result.home_ft)
    .bind(result.away_ft)
    .bind(result.home_ht)
    .bind(result.away_ht)
    .bind(result.home_et)
    .bind(result.away_et)
    .bind(result.home_pens)
    .bind(result.away_pens)
    .bind(decided_by)
    .execute(&mut **tx)
    .await?;

    Ok(())
}

/// A tárolt forrás-megfigyelés `result` payloadjából kanonikus
/// eredmény-snapshot. Hiányos FT (bármelyik oldal nélkül) nem eredmény.
fn stored_result_snapshot(value: &serde_json::Value) -> Option<MatchResultSnapshot> {
    #[derive(serde::Deserialize)]
    struct StoredResult {
        #[serde(default)]
        home_ft: Option<i16>,
        #[serde(default)]
        away_ft: Option<i16>,
        #[serde(default)]
        home_ht: Option<i16>,
        #[serde(default)]
        away_ht: Option<i16>,
        #[serde(default)]
        home_et: Option<i16>,
        #[serde(default)]
        away_et: Option<i16>,
        #[serde(default)]
        home_pens: Option<i16>,
        #[serde(default)]
        away_pens: Option<i16>,
    }
    let r: StoredResult = serde_json::from_value(value.clone()).ok()?;
    if r.home_ft.is_none() || r.away_ft.is_none() {
        return None;
    }
    Some(MatchResultSnapshot {
        home_ft: r.home_ft,
        away_ft: r.away_ft,
        home_ht: r.home_ht,
        away_ht: r.away_ht,
        home_et: r.home_et,
        away_et: r.away_et,
        home_pens: r.home_pens,
        away_pens: r.away_pens,
        validity: football_domain::StoredResultValidity::Valid,
    })
}

async fn observations_for_match(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    source_code: &str,
    source_match_id: &str,
) -> Result<Vec<Uuid>> {
    let rows = sqlx::query_scalar::<_, Uuid>(
        "SELECT o.id
         FROM stage.observation o
         JOIN ops.source s ON s.id = o.source_id
         WHERE s.code = $1 AND o.entity_kind = 'match'
           AND o.aspect = 'match_core' AND o.source_record_key = $2
         ORDER BY o.observed_at DESC",
    )
    .bind(source_code)
    .bind(source_match_id)
    .fetch_all(&mut **tx)
    .await?;
    Ok(rows)
}

/// Nemzetközi versenynél a forrás `INT`/`XX` országot ad minden csapatra
/// (pl. World Cup U17). Ilyenkor a kanonikus csapat nevére rákeresünk, és ha
/// pontosan egy, nem-XX országú entitás illeszkedik (azonos nem/kor/ággal),
/// annak kódját használjuk. Így a linker a meglévő nemzeti csapatot találja
/// meg, és nem születik párhuzamos XX-országú entitás. Több találatnál vagy
/// találat hiányában az eredeti (XX) kód marad — nincs találgatás.
async fn inferred_team_country_code(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    team: &NormalizedTeam,
    competition_country: &str,
    competition_name: &str,
) -> Result<String> {
    let canonical = football_domain::identity::canonical_country_code(&team.country_code);
    if !canonical.is_empty() && canonical != "XX" {
        return Ok(canonical);
    }
    // S2.9: a név-egyezés foldolt kulcson megy (ékezet/írásjel/kisbetű
    // független), nem `lower()`-on: "Epinal" így megtalálja az "Épinal" sort.
    let codes: Vec<String> = sqlx::query_scalar(
        "SELECT co.code FROM core.team t
         JOIN core.country co ON co.id=t.country_id
         WHERE identity.fold_name(t.name) = identity.fold_name($1)
           AND t.gender=$2 AND t.age_group=$3 AND t.branch=$4
           AND co.code IS NOT NULL AND co.code <> 'XX'",
    )
    .bind(&team.name)
    .bind(&team.gender)
    .bind(&team.age_group)
    .bind(&team.branch)
    .fetch_all(&mut **tx)
    .await?;
    let unique: std::collections::BTreeSet<String> = codes.into_iter().collect();
    let inferred = if unique.len() == 1 {
        unique.into_iter().next().unwrap_or_default()
    } else {
        String::new()
    };
    Ok(team_context_country(
        competition_country,
        &inferred,
        competition_name,
    ))
}

/// A csapat identitás-kontextusának országa, ha a forrás nem adott kódot.
///
/// A név-alapú következtetés önmagában veszélyes: az azonos nevű külföldi
/// klub rossz kontextust ad, és az identitás-őr a helyes forrás-refet is
/// „idegennek" láthatja (mért eset: mexikói Guadalajara → spanyol entitás,
/// emiatt a teljes Liga MX meccs kimaradt és nem kapott eredményt).
///
/// Ezért hazai ligában a **liga országa** nyer. Kivétel a határon átnyúló
/// liga (pl. MLS US/CA), ahol a név-alapú ország a liga tagországa lehet.
fn team_context_country(
    competition_country: &str,
    inferred: &str,
    competition_name: &str,
) -> String {
    use football_domain::identity::{canonical_country_code, cross_border_member_countries};
    let competition = canonical_country_code(competition_country);
    if competition.is_empty() || competition == "XX" {
        return inferred.to_string();
    }
    if inferred.is_empty() || inferred == competition {
        return competition;
    }
    if cross_border_member_countries(competition_name, Some(&competition))
        .is_some_and(|members| members.contains(&inferred))
    {
        return inferred.to_string();
    }
    competition
}

/// A csapat országa: a megfigyelt kód, ha van; különben a verseny országa
/// (hazai liga), kupa/nemzetközi esetén NULL.
async fn team_country_id(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    team: &NormalizedTeam,
    competition_country: Option<Uuid>,
) -> Result<Option<Uuid>> {
    // Placeholder csapatnév (`TBD Home`): hiányzó adat, ezért nem kap országot
    // — a verseny országának fallbackje félrevezetné a külföldi-csapat
    // szabályt (mért eset: Serie B [BR] TBD Home/TBD Away → US).
    if football_domain::identity::is_placeholder_team_name(&team.name) {
        return Ok(None);
    }
    if team.country_code.trim().is_empty() {
        return Ok(competition_country);
    }
    // S41: a keresés is a kanonikus kódon történik (ISO3 → ISO2), különben a
    // `ESP` megfigyelés kihagyná a meglévő `ES` sort.
    let code = football_domain::identity::canonical_country_code(&team.country_code);
    // Meglévő országot nem írunk felül a kóddal mint névvel; új kódnál a
    // kód az ideiglenes név (későbbi megfigyelés javíthatja).
    let existing: Option<Uuid> = sqlx::query_scalar("SELECT id FROM core.country WHERE code=$1")
        .bind(&code)
        .fetch_optional(&mut **tx)
        .await?;
    match existing {
        Some(id) => Ok(Some(id)),
        None => Ok(Some(upsert_country(tx, &code, &code).await?)),
    }
}

/// Élő csapat: a linkeres Exact entitáshoz létezzen core.team sor
/// (az invariáns: core.team.id == entity.id); hiányzó sor a forrás nevével
/// jön létre.
async fn ensure_live_team(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    entity_id: Uuid,
    name: &str,
    country_id: Option<Uuid>,
) -> Result<Uuid> {
    // S119: az invariáns (core.team.id == entity.id) régi adatoknál sérülhet
    // (17 sor: id != entity_id). A meccs FK-jának a TÉNYLEGES core.team.id kell,
    // ezért entity_id alapján keressük, és azt adjuk vissza — nem feltételezzük,
    // hogy az entity_id maga a sor id-je.
    let existing: Option<Uuid> = sqlx::query_scalar("SELECT id FROM core.team WHERE entity_id=$1")
        .bind(entity_id)
        .fetch_optional(&mut **tx)
        .await?;
    if let Some(team_id) = existing {
        return Ok(team_id);
    }
    sqlx::query(
        "INSERT INTO core.team
         (id, entity_id, country_id, name, gender, age_group, branch)
         VALUES ($1,$1,$2,$3,'male','senior','senior')
         -- Csonka entitás (van core.entity, nincs core.team) esetén a sor itt
         -- jön létre; entity_id UNIQUE miatt idempotens.
         ON CONFLICT (entity_id) DO UPDATE SET
           name = EXCLUDED.name,
           country_id = COALESCE(EXCLUDED.country_id, core.team.country_id)",
    )
    .bind(entity_id)
    .bind(country_id)
    .bind(name)
    .execute(&mut **tx)
    .await?;
    Ok(entity_id)
}

/// Élő meccs natural-key keresése, különben új id. A `round_label` NEM
/// része az azonosságnak (két forrás eltérő forduló-jelöléssel ugyanazt a
/// meccset írja le); megjelenítési adatként frissül.
/// S258: a gyökér-guard. A forrás-payload neve nem placeholder, de a
/// feloldott *kanonikus* csapat placeholder (`TBD Home`) — ilyenkor nem
/// hozunk létre és nem linkelünk meccset: a fixture-nek nincs még résztvevője.
async fn find_or_insert_match_id(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    lookup: &MatchLookup<'_>,
) -> Result<Option<MatchLink>> {
    let (competition_id, season_id, m) = (lookup.competition_id, lookup.season_id, lookup.fixture);
    let _ = &lookup.competition_name; // S249: a híd olvassa
    if let Some(name) = placeholder_canonical_team(tx, [lookup.home, lookup.away]).await? {
        tracing::debug!(
            source = %m.source_match_id,
            team = %name,
            "kanonikus placeholder csapat: a meccs kimarad"
        );
        return Ok(None);
    }

    // S289: forrás-rekord folytonosság. A forrás ugyanazt a rekordot napokon
    // át frissítheti (kickoff-eltolás); ilyenkor a korábbi kanonikus pár
    // erősebb azonosság-bizonyíték, mint a kickoff-közelség, ezért nem
    // hozunk létre második sort. A kanonikus adatokat nem írjuk felül.
    if let Some(id) = find_match_by_source_record(tx, lookup).await? {
        tracing::info!(
            source = %lookup.source_code,
            record = %m.source_match_id,
            match_id = %id,
            "forrás-rekord folytonosság: a meglévő kanonikus meccshez linkelve (S289)"
        );
        return Ok(Some(MatchLink::Continuation { id }));
    }

    for (h, a, reversed) in [
        (lookup.home, lookup.away, false),
        (lookup.away, lookup.home, true),
    ] {
        let existing: Option<Uuid> = sqlx::query_scalar(
            "SELECT id FROM core.match
             WHERE competition_id=$1 AND season_id=$2
               AND home_team_id=$3 AND away_team_id=$4
               AND (($6 = 'date_only' AND (kickoff_at AT TIME ZONE 'UTC')::date = $5::date)
                 OR ($6 = 'exact' AND kickoff_at = $5))
             LIMIT 1",
        )
        .bind(competition_id)
        .bind(season_id)
        .bind(h)
        .bind(a)
        .bind(m.kickoff_at)
        .bind(&m.kickoff_precision)
        .fetch_optional(&mut **tx)
        .await?;
        if let Some(id) = existing {
            // S-S260 kontroll: ha a beadott forrás ESPN ID-t hordoz, és a
            // meglévő sornak van ESPN refje, külön ID esetén NEM Exact-link
            // (nem olvadhat össze két külön ESPN-meccs).
            let incoming_espn = m
                .source_match_id
                .strip_prefix("espn:")
                .map(str::trim)
                .filter(|v| !v.is_empty());
            if let Some(incoming) = incoming_espn {
                let existing_espn: Vec<String> = sqlx::query_scalar(
                    "SELECT source_entity_id FROM identity.source_entity_ref
                     WHERE entity_id=$1 AND entity_kind='match'
                       AND source_entity_id LIKE 'espn:%'",
                )
                .bind(id)
                .fetch_all(&mut **tx)
                .await?;
                if espn_id_conflicts(Some(incoming), &existing_espn) {
                    tracing::warn!(
                        espn_id = incoming,
                        candidate = %id,
                        "külön ESPN ID a natural-key találaton: nem linkelünk (S-S260 kontroll)"
                    );
                    continue;
                }
            }
            return Ok(Some(MatchLink::Exact { id, reversed }));
        }

        // S289: date_only helyőrző és exact sor ugyanarra a fixture-re ±2
        // napon belül. Csak egyértelmű esetben linkelünk; exact↔exact párt
        // ez a szabály nem olvaszt össze (két valódi meccs is lehet 2 napon
        // belül), azt a forrás-rekord folytonosság kezeli.
        if let Some(id) = find_near_date_match(tx, lookup, h, a).await? {
            return Ok(Some(MatchLink::Exact { id, reversed }));
        }
    }

    if let Some(link) =
        find_variant_match(tx, competition_id, m, lookup.home_name, lookup.away_name).await?
    {
        return Ok(Some(link));
    }

    // S86: ha a forrás más verseny-névvel (és más csapat-névvel) hozza
    // ugyanazt a fixture-t, a versenyen belüli keresés nem talál. Ország +
    // kickoff + ID-szerint egyező csapat alapján hidat keresünk.
    if let Some(link) = find_cross_source_fixture(tx, lookup).await? {
        return Ok(Some(link));
    }

    Ok(Some(MatchLink::Exact {
        id: Uuid::now_v7(),
        reversed: false,
    }))
}

/// S289: ugyanannak a forrás-rekordnak a korábbi kanonikus párja.
///
/// A `source_record_key` a forrás oldalán stabil azonosító; ha a forrás
/// később eltolt kezdéssel adja ugyanazt a rekordot, a kickoff-közelség már
/// nem találna, és második meccs keletkezne. A csapatpár egyezését (bármely
/// irányban) itt is ellenőrizzük, hogy egy újrahasznált kulcs ne kapcsoljon
/// össze két külön meccset. A legrégebbi találat nyer, hogy a duplikátum ne
/// az eredetit írja felül.
async fn find_match_by_source_record(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    lookup: &MatchLookup<'_>,
) -> Result<Option<Uuid>> {
    let observation_ids =
        observations_for_match(tx, lookup.source_code, &lookup.fixture.source_match_id).await?;
    if observation_ids.is_empty() {
        return Ok(None);
    }
    let id: Option<Uuid> = sqlx::query_scalar(
        "SELECT m.id
         FROM fact.provenance p
         JOIN core.match m ON m.id = p.subject_id
         WHERE p.observation_id = ANY($1) AND p.subject_kind = 'match'
           AND ((m.home_team_id = $2 AND m.away_team_id = $3)
             OR (m.home_team_id = $3 AND m.away_team_id = $2))
         ORDER BY m.created_at, m.id
         LIMIT 1",
    )
    .bind(&observation_ids[..])
    .bind(lookup.home)
    .bind(lookup.away)
    .fetch_optional(&mut **tx)
    .await?;
    Ok(id)
}

/// S289: `date_only` helyőrző és `exact` sor összekapcsolása ±2 napon belül.
///
/// - `date_only` bejövő: csak pontosan egy `exact` jelölt esetén linkelünk,
///   így a helyőrző soha nem rontja le a valódi időt;
/// - `exact` bejövő: csak akkor, ha az ablakban nincs másik `exact` sor
///   (egyértelmű eset), és a legközelebbi `date_only` helyőrzőt pontosítjuk.
async fn find_near_date_match(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    lookup: &MatchLookup<'_>,
    home: Uuid,
    away: Uuid,
) -> Result<Option<Uuid>> {
    let kickoff = lookup.fixture.kickoff_at;
    let exact: Vec<Uuid> = sqlx::query_scalar(
        "SELECT id FROM core.match
         WHERE competition_id=$1 AND season_id=$2 AND home_team_id=$3 AND away_team_id=$4
           AND kickoff_precision='exact'
           AND kickoff_at BETWEEN $5 - interval '2 days' AND $5 + interval '2 days'
         ORDER BY abs(extract(epoch FROM kickoff_at - $5)), id",
    )
    .bind(lookup.competition_id)
    .bind(lookup.season_id)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .fetch_all(&mut **tx)
    .await?;

    if lookup.fixture.kickoff_precision == "date_only" {
        return Ok(if exact.len() == 1 {
            exact.first().copied()
        } else {
            None
        });
    }

    if !exact.is_empty() {
        return Ok(None);
    }
    let placeholder: Option<Uuid> = sqlx::query_scalar(
        "SELECT id FROM core.match
         WHERE competition_id=$1 AND season_id=$2 AND home_team_id=$3 AND away_team_id=$4
           AND kickoff_precision='date_only'
           AND kickoff_at BETWEEN $5 - interval '2 days' AND $5 + interval '2 days'
         ORDER BY abs(extract(epoch FROM kickoff_at - $5)), id
         LIMIT 1",
    )
    .bind(lookup.competition_id)
    .bind(lookup.season_id)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .fetch_optional(&mut **tx)
    .await?;
    Ok(placeholder)
}

/// Igaz, ha a bejövő ESPN-meccsazonosító **eltér** a jelölt ismert ESPN-ID-jétől.
///
/// Ha a jelöltnek egyáltalán nincs ESPN-refje (más forrásból, pl. livescore-ból
/// jött), az nem ütközés: a bejövő ESPN-rekord épp őt egészíti ki. A korábbi
/// szigorúbb ág emiatt hozott létre második sort ugyanarra a meccsre (mért
/// eset: Cruz Azul–Guadalajara, 2026-12-12).
fn espn_id_conflicts(incoming: Option<&str>, existing: &[String]) -> bool {
    match incoming {
        Some(id) if !existing.is_empty() => !existing
            .iter()
            .any(|value| value.strip_prefix("espn:") == Some(id)),
        _ => false,
    }
}

/// A megadott kanonikus csapatok közül az első placeholder nevet adja vissza.
async fn placeholder_canonical_team(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    ids: [Uuid; 2],
) -> Result<Option<String>> {
    let names: Vec<String> = sqlx::query_scalar("SELECT name FROM core.team WHERE id = ANY($1)")
        .bind(&ids[..])
        .fetch_all(&mut **tx)
        .await?;
    Ok(names
        .into_iter()
        .find(|n| football_domain::identity::is_placeholder_team_name(n)))
}

/// Név-variáns meccs-link (S37b): a különböző források ugyanazt a klubot
/// más néven hozzák (`SV Darmstadt 98` / `Darmstadt`, `TNS` / `The New
/// Saints`), ezért a natural-key nem talál. Ilyenkor a verseny + nap
/// kontextusában, csapatnév-hasonlítással keresünk pontosan egy jelöltet;
/// ha több van, a legkorábbihoz linkelünk (a duplikátumok merge-elése
/// külön szelet, S37c), hogy ne keletkezzen harmadik sor ugyanarra a napra.
async fn find_variant_match(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    competition_id: Uuid,
    m: &NormalizedMatch,
    home_name: &str,
    away_name: &str,
) -> Result<Option<MatchLink>> {
    if home_name.trim().is_empty() || away_name.trim().is_empty() {
        return Ok(None);
    }
    type VariantCandidate = (Uuid, chrono::DateTime<Utc>, String, String, Vec<String>);
    let candidates: Vec<VariantCandidate> = sqlx::query_as(
        "SELECT m.id, m.kickoff_at, th.name, ta.name,
                COALESCE((
                  SELECT array_agg(r.source_entity_id) FROM identity.source_entity_ref r
                   WHERE r.entity_id = m.id AND r.entity_kind='match'
                     AND r.source_entity_id LIKE 'espn:%'
                ), '{}') AS espn_ids
         FROM core.match m
         JOIN core.team th ON th.id = m.home_team_id
         JOIN core.team ta ON ta.id = m.away_team_id
         WHERE m.competition_id = $1
           AND m.kickoff_at BETWEEN $2 - interval '12 hours' AND $2 + interval '12 hours'
           AND m.status <> 'cancelled'
         ORDER BY m.kickoff_at, m.id",
    )
    .bind(competition_id)
    .bind(m.kickoff_at)
    .fetch_all(&mut **tx)
    .await?;

    let mut hits = Vec::new();
    let incoming_espn = m
        .source_match_id
        .strip_prefix("espn:")
        .map(str::trim)
        .filter(|v| !v.is_empty());
    for (id, kickoff_at, home, away, espn_ids) in candidates {
        // S-S260 kontroll: **eltérő** ESPN ID esetén nem variáns-link
        // (false-positive ellen). Ha a jelöltnek nincs ESPN-refje (más
        // forrásból, pl. livescore-ból jött), az nem ütközés: a bejövő
        // ESPN-rekord épp őt egészíti ki. A korábbi szigorú ág emiatt
        // hozott létre második sort ugyanarra a meccsre (mért eset:
        // Cruz Azul–Guadalajara, 2026-12-12).
        if espn_id_conflicts(incoming_espn, &espn_ids) {
            continue;
        }
        if football_domain::identity::names_likely_same(home_name, &home)
            && football_domain::identity::names_likely_same(away_name, &away)
        {
            hits.push((kickoff_at, id, false));
        } else if football_domain::identity::names_likely_same(home_name, &away)
            && football_domain::identity::names_likely_same(away_name, &home)
        {
            hits.push((kickoff_at, id, true));
        }
    }
    hits.sort_by_key(|(kickoff_at, id, _)| (*kickoff_at, *id));

    match hits.first() {
        None => Ok(None),
        Some((_, id, reversed)) => {
            if hits.len() > 1 {
                tracing::warn!(
                    candidates = hits.len(),
                    match_id = %id,
                    "több név-variáns jelölt: a legkorábbihoz linkelünk (S37b; merge: S37c)"
                );
            }
            Ok(Some(MatchLink::Variant {
                id: *id,
                reversed: *reversed,
            }))
        }
    }
}

/// Cross-source fixture-jelölt (S86): ugyanaz a meccs más forrásból, eltérő
/// verseny- és/vagy csapat-névvel.
#[derive(Debug, sqlx::FromRow)]
struct CrossSourceCandidate {
    id: Uuid,
    competition_id: Uuid,
    season_id: Uuid,
    home_team_id: Uuid,
    away_team_id: Uuid,
    /// A jelölt meccshez tartozó `espn:` forrás-ID-k (kontroll: külön ESPN ID nem olvad).
    espn_ids: Vec<String>,
}

/// Cross-source fixture-híd keresése (S86).
///
/// A napi envelope-ban több upstream forrás ugyanazt a meccset különböző
/// verseny- és csapatnévvel hozza; a kanonizálás versenyenként és csapatonként
/// oldja fel, ezért ugyanaz a fixture 2-3 `core.match` sorrá válik. A híd
/// szabálya:
/// - ugyanabban az országban (a feloldott verseny `country_id`-ja; NULL
///   országnál nincs híd),
/// - a kickoff legfeljebb 15 perccel tér el,
/// - legalább az egyik oldal csapata ID szerint pontosan egyezik (tükrözött
///   párt is kezelve),
/// - élő (nem merged) versenyhez tartozó, nem `canceled` meccs,
/// - pontosan egy jelölt; 0 vagy >1 esetén nincs link (a hívó a régi úton
///   megy tovább), >1 esetén figyelmeztetés.
async fn find_cross_source_fixture(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    lookup: &MatchLookup<'_>,
) -> Result<Option<MatchLink>> {
    let country_id: Option<Uuid> =
        sqlx::query_scalar("SELECT country_id FROM core.competition WHERE id = $1")
            .bind(lookup.competition_id)
            .fetch_optional(&mut **tx)
            .await?
            .flatten();

    // S249: ha a versenynek NINCS országa (pl. Coupe de France 'Nemzetközi'/
    // XX), akkor nem térünk vissza rögtön None-val. A jelöltet ilyenkor
    // kizárólag (1) a csapat-entitás ID-ira (mindkét orientáció), (2) a +-15
    // perces kickoff-ablakra, (3) a foldolt versenynév pontos egyezésére
    // keressük — a meglévő `identity.fold_name` normalizálóval, nem új
    //találgatással. Több jelöltnél a meglévő S86 'nem linkelünk' szabály él.
    let candidates: Vec<CrossSourceCandidate> = if let Some(country_id) = country_id {
        sqlx::query_as(
            "SELECT m.id, m.competition_id, m.season_id, m.home_team_id, m.away_team_id,
                    COALESCE((
                      SELECT array_agg(r.source_entity_id) FROM identity.source_entity_ref r
                       WHERE r.entity_id = m.id AND r.entity_kind='match'
                         AND r.source_entity_id LIKE 'espn:%'
                    ), '{}') AS espn_ids
             FROM core.match m
             JOIN core.competition c ON c.id = m.competition_id
             JOIN core.entity e ON e.id = c.entity_id
             WHERE c.country_id = $1
               AND e.kind = 'competition'
               AND e.merged_into_id IS NULL
               AND m.status <> 'canceled'
               AND m.kickoff_at BETWEEN $2 - interval '15 minutes'
                                    AND $2 + interval '15 minutes'
               AND (m.home_team_id IN ($3, $4) OR m.away_team_id IN ($3, $4))
             ORDER BY m.kickoff_at, m.id",
        )
        .bind(country_id)
        .bind(lookup.fixture.kickoff_at)
        .bind(lookup.home)
        .bind(lookup.away)
        .fetch_all(&mut **tx)
        .await?
    } else {
        // A keresett verseny normalizált (foldolt) neve a lookup-ban nincs
        // közvetlenül; a hívó a `day.competition.name`-et adja át a
        // `MatchLookup.competition_name` mezőben.
        let folded = football_domain::identity::fold_name(&lookup.competition_name);
        if folded.is_empty() {
            return Ok(None);
        }
        sqlx::query_as(
            "SELECT m.id, m.competition_id, m.season_id, m.home_team_id, m.away_team_id,
                    COALESCE((
                      SELECT array_agg(r.source_entity_id) FROM identity.source_entity_ref r
                       WHERE r.entity_id = m.id AND r.entity_kind='match'
                         AND r.source_entity_id LIKE 'espn:%'
                    ), '{}') AS espn_ids
             FROM core.match m
             JOIN core.competition c ON c.id = m.competition_id
             JOIN core.entity e ON e.id = c.entity_id
             WHERE identity.fold_name(e.canonical_name) = $1
               AND e.kind = 'competition'
               AND e.merged_into_id IS NULL
               AND m.status <> 'canceled'
               AND m.kickoff_at BETWEEN $2 - interval '15 minutes'
                                    AND $2 + interval '15 minutes'
               AND (m.home_team_id IN ($3, $4) OR m.away_team_id IN ($3, $4))
             ORDER BY m.kickoff_at, m.id",
        )
        .bind(folded)
        .bind(lookup.fixture.kickoff_at)
        .bind(lookup.home)
        .bind(lookup.away)
        .fetch_all(&mut **tx)
        .await?
    };

    let candidate = match candidates.as_slice() {
        [] => return Ok(None),
        [candidate] => candidate,
        _ => {
            tracing::warn!(
                candidates = candidates.len(),
                home = %lookup.home,
                away = %lookup.away,
                kickoff = %lookup.fixture.kickoff_at,
                "több cross-source fixture jelölt: nem linkelünk (S86)"
            );
            return Ok(None);
        }
    };
    // S-S260 kontroll: a beadott forrás ESPN ID-je, ha van, egyeznie kell a
    // jelölt ESPN ID-jével. Külön ESPN ID nem olvad össze (false-positive híd).
    let incoming_espn = lookup
        .fixture
        .source_match_id
        .strip_prefix("espn:")
        .map(str::trim)
        .filter(|id| !id.is_empty());
    if let Some(incoming) = incoming_espn
        && !candidate
            .espn_ids
            .iter()
            .any(|id| id.strip_prefix("espn:") == Some(incoming))
    {
        tracing::warn!(
            espn_id = incoming,
            candidate = %candidate.id,
            "külön ESPN ID: nem hidalunk (S-S260 kontroll)"
        );
        return Ok(None);
    }
    // A híd akkor is működik, ha a forrás a meccset tükrözve listázza: a
    // jelölt hazai oldala a mi vendégünk (vagy a vendég oldala a mi hazaink).
    let reversed = candidate.home_team_id == lookup.away || candidate.away_team_id == lookup.home;
    Ok(Some(MatchLink::Bridge(BridgeLink {
        id: candidate.id,
        reversed,
        competition_id: candidate.competition_id,
        season_id: candidate.season_id,
        home_team_id: candidate.home_team_id,
        away_team_id: candidate.away_team_id,
    })))
}

/// A cross-source híd oldalhatásai (S86): csapat-név alias a híd által
/// feloldott oldalra, más versenynél reviewed verseny-alias a túlélőre, és a
/// 0 meccses, ebben a tranzakcióban létrehozott verseny beolvasztása.
async fn apply_cross_source_bridge(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    resolution: &BridgeResolution<'_>,
) -> Result<bool> {
    let bridge = resolution.bridge;

    // 1) A híd által feloldott MÁSIK csapatnév: név-alias a túlélő csapat
    // entitására (pending; ez NEM entitás-merge, a meglévő reviewed aliast
    // nem írjuk felül).
    let pairs = if bridge.reversed {
        [
            (resolution.home, resolution.home_name, bridge.away_team_id),
            (resolution.away, resolution.away_name, bridge.home_team_id),
        ]
    } else {
        [
            (resolution.home, resolution.home_name, bridge.home_team_id),
            (resolution.away, resolution.away_name, bridge.away_team_id),
        ]
    };
    for (our_team, our_name, survivor_team) in pairs {
        write_bridge_team_alias(tx, our_team, our_name, survivor_team).await?;
    }

    if bridge.competition_id == resolution.resolved_competition_id {
        return Ok(false);
    }

    // 2) Csak az ebben a tranzakcióban létrehozott, 0 meccses verseny
    // olvasztható be a túlélőbe. Létező, másik verseny meccsére mutató híd
    // esetén SOHA nem írunk verseny-alias a túlélőre: korábban ez a lépés
    // minden hídnál megtette (pl. "Liga 3" / "Campeonato de Portugal Prio"
    // reviewed aliasa lett a Primeira Ligán), és későbbi importokat is oda
    // terelt. Csak tényleges beolvasztásnál kerül át a megfigyelt név.
    if !resolution.competition_created
        || resolution.resolved_competition_id != resolution.original_competition_id
    {
        return Ok(false);
    }
    let match_count: i64 =
        sqlx::query_scalar("SELECT count(*) FROM core.match WHERE competition_id = $1")
            .bind(resolution.resolved_competition_id)
            .fetch_one(&mut **tx)
            .await?;
    if match_count == 0 {
        merge_created_competition_into(
            tx,
            resolution.resolved_competition_id,
            bridge.competition_id,
        )
        .await?;
        write_bridge_competition_alias(
            tx,
            bridge.competition_id,
            resolution.observed_competition_name,
        )
        .await?;
        Ok(true)
    } else {
        tracing::warn!(
            competition_id = %resolution.resolved_competition_id,
            matches = match_count,
            "a híd miatt nem törölhető az új verseny: már van meccse (S86)"
        );
        Ok(false)
    }
}

/// Pending név-alias a híd által feloldott csapat kanonikus entitására (S86).
async fn write_bridge_team_alias(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    our_team: Uuid,
    our_name: &str,
    survivor_team: Uuid,
) -> Result<()> {
    if our_team == survivor_team || our_name.trim().is_empty() {
        return Ok(());
    }
    let row: Option<(Uuid, Option<String>)> = sqlx::query_as(
        "SELECT t.entity_id, c.code
         FROM core.team t
         LEFT JOIN core.country c ON c.id = t.country_id
         WHERE t.id = $1",
    )
    .bind(survivor_team)
    .fetch_optional(&mut **tx)
    .await?;
    let Some((entity_id, country_code)) = row else {
        return Ok(());
    };
    let country = football_domain::identity::alias_country_code(country_code.as_deref());
    insert_entity_alias(tx, entity_id, our_name, "pending", country.as_deref()).await
}

/// Reviewed verseny-név alias a túlélő verseny entitására (S86).
async fn write_bridge_competition_alias(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    survivor_competition_id: Uuid,
    observed_name: &str,
) -> Result<()> {
    if observed_name.trim().is_empty() {
        return Ok(());
    }
    let row: Option<(Uuid, Option<String>)> = sqlx::query_as(
        "SELECT c.entity_id, co.code
         FROM core.competition c
         LEFT JOIN core.country co ON co.id = c.country_id
         WHERE c.id = $1",
    )
    .bind(survivor_competition_id)
    .fetch_optional(&mut **tx)
    .await?;
    let Some((entity_id, country_code)) = row else {
        return Ok(());
    };
    let country = football_domain::identity::alias_country_code(country_code.as_deref());
    insert_entity_alias(tx, entity_id, observed_name, "reviewed", country.as_deref()).await
}

/// Egy `identity.alias` sor írása (S86); a meglévő sorokat nem írja felül.
async fn insert_entity_alias(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    entity_id: Uuid,
    alias: &str,
    status: &str,
    country_code: Option<&str>,
) -> Result<()> {
    sqlx::query(
        "INSERT INTO identity.alias
         (id, entity_id, alias, lang, country_code, status, method)
         VALUES ($1,$2,$3,'und',$4,$5,'import')
         ON CONFLICT DO NOTHING",
    )
    .bind(Uuid::now_v7())
    .bind(entity_id)
    .bind(alias)
    .bind(country_code)
    .bind(status)
    .execute(&mut **tx)
    .await?;
    Ok(())
}

/// A híd miatt létrehozott, 0 meccses verseny beolvasztása a túlélőbe (S86):
/// aliasok és source-refek átírása, majd season/competition/entity törlése.
async fn merge_created_competition_into(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    created_competition_id: Uuid,
    survivor_competition_id: Uuid,
) -> Result<()> {
    let created_entity_id: Uuid =
        sqlx::query_scalar("SELECT entity_id FROM core.competition WHERE id = $1")
            .bind(created_competition_id)
            .fetch_one(&mut **tx)
            .await?;
    let survivor_entity_id: Uuid =
        sqlx::query_scalar("SELECT entity_id FROM core.competition WHERE id = $1")
            .bind(survivor_competition_id)
            .fetch_one(&mut **tx)
            .await?;

    // Aliasok: a túlélőn már létező (duplikált) sorokat töröljük, a többit
    // átírjuk — a NULLS NOT DISTINCT unique kulcs miatt törlés nélkül
    // sérülne az UPDATE.
    sqlx::query(
        "DELETE FROM identity.alias a
         WHERE a.entity_id = $1
           AND EXISTS (
             SELECT 1 FROM identity.alias b
             WHERE b.entity_id = $2
               AND b.alias = a.alias
               AND b.lang = a.lang
               AND b.country_code IS NOT DISTINCT FROM a.country_code
               AND b.gender IS NOT DISTINCT FROM a.gender
               AND b.age_group IS NOT DISTINCT FROM a.age_group
               AND b.branch IS NOT DISTINCT FROM a.branch
           )",
    )
    .bind(created_entity_id)
    .bind(survivor_entity_id)
    .execute(&mut **tx)
    .await?;
    sqlx::query("UPDATE identity.alias SET entity_id = $2 WHERE entity_id = $1")
        .bind(created_entity_id)
        .bind(survivor_entity_id)
        .execute(&mut **tx)
        .await?;

    // Source-refek: ugyanaz a minta (a unique kulcs: source + kind + forrás-id).
    sqlx::query(
        "DELETE FROM identity.source_entity_ref r
         WHERE r.entity_id = $1
           AND EXISTS (
             SELECT 1 FROM identity.source_entity_ref x
             WHERE x.entity_id = $2
               AND x.source_id = r.source_id
               AND x.entity_kind = r.entity_kind
               AND x.source_entity_id = r.source_entity_id
           )",
    )
    .bind(created_entity_id)
    .bind(survivor_entity_id)
    .execute(&mut **tx)
    .await?;
    sqlx::query("UPDATE identity.source_entity_ref SET entity_id = $2 WHERE entity_id = $1")
        .bind(created_entity_id)
        .bind(survivor_entity_id)
        .execute(&mut **tx)
        .await?;

    sqlx::query("DELETE FROM core.season WHERE competition_id = $1")
        .bind(created_competition_id)
        .execute(&mut **tx)
        .await?;
    sqlx::query("DELETE FROM core.competition WHERE id = $1")
        .bind(created_competition_id)
        .execute(&mut **tx)
        .await?;
    sqlx::query("DELETE FROM core.entity WHERE id = $1")
        .bind(created_entity_id)
        .execute(&mut **tx)
        .await?;
    Ok(())
}

/// Önálló odds-blokk írása (S192: Tipplap markets job).
///
/// A teljes napi kanonikus út helyett egy már linkelt meccshez tartozó,
/// később érkezett odds-frissítést ír. Ugyanaz az upsert/cserélő logika,
/// csak a hívó nem a napi `verify_and_publish` — trust itt is provisional
/// marad, amíg a gate/odds-trust kiértékeli.
pub async fn write_market_odds(
    pool: &sqlx::PgPool,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: chrono::DateTime<Utc>,
    odds: &crate::normalized::NormalizedOdds,
) -> Result<()> {
    let mut tx = pool.begin().await?;
    write_odds(&mut tx, match_id, source_id, captured_at, odds, false).await?;
    tx.commit().await?;
    Ok(())
}

/// Odds-fejléc upsert + a forrás quote-blokkjának teljes cseréje
/// (a friss/új blokk mindig provisional — a gate utáni kiértékelés zárja).
async fn write_odds(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: chrono::DateTime<Utc>,
    odds: &crate::normalized::NormalizedOdds,
    swap_sides: bool,
) -> Result<()> {
    let market_count = odds
        .market_count
        .with_context(|| format!("hiányzó piacszám az odds mellé: {match_id}"))?;
    sqlx::query(
        "INSERT INTO fact.odds_snapshot (match_id, source_id, captured_at, market_count)
         VALUES ($1,$2,$3,$4)
         ON CONFLICT (match_id, source_id) DO UPDATE SET
           captured_at = EXCLUDED.captured_at,
           market_count = EXCLUDED.market_count,
           trust_state = 'provisional'",
    )
    .bind(match_id)
    .bind(source_id)
    .bind(captured_at)
    .bind(market_count)
    .execute(&mut **tx)
    .await?;
    sqlx::query("DELETE FROM fact.odds_quote WHERE match_id = $1 AND source_id = $2")
        .bind(match_id)
        .bind(source_id)
        .execute(&mut **tx)
        .await?;
    for quote in &odds.quotes {
        // Fordított oldalú forrás-sornál az 1X2 hazai/vendég kimenetele
        // oldalt cserél (a döntetlen marad).
        let outcome = if swap_sides && quote.market == "1x2" {
            match quote.outcome.as_str() {
                "home" => "away".to_string(),
                "away" => "home".to_string(),
                other => other.to_string(),
            }
        } else {
            quote.outcome.clone()
        };
        sqlx::query(
            "INSERT INTO fact.odds_quote
             (match_id, source_id, bookmaker, market, outcome, line, phase, price)
             VALUES ($1,$2,$3,$4,$5,$6,$7,$8)",
        )
        .bind(match_id)
        .bind(source_id)
        .bind(&quote.bookmaker)
        .bind(&quote.market)
        .bind(&outcome)
        .bind(quote.line)
        .bind(&quote.phase)
        .bind(quote.price)
        .execute(&mut **tx)
        .await?;
    }
    Ok(())
}

/// Meccs-események teljes cseréje per match+source (S82): a forrás
/// sorrendje adja az `incident_no`-t 1..n; a hiányzó oldal NULL, a
/// `score_after` csak akkor megy, ha mindkét érték jelen van.
///
/// A DELETE+INSERT a write_odds mintáját követi: az új payload a forrás
/// pillanatképe, a régi sorok nem maradhatnak meg mellette.
async fn write_incidents(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: chrono::DateTime<Utc>,
    incidents: &[crate::normalized::NormalizedIncident],
) -> Result<()> {
    sqlx::query("DELETE FROM fact.match_incidents WHERE match_id = $1 AND source_id = $2")
        .bind(match_id)
        .bind(source_id)
        .execute(&mut **tx)
        .await?;
    for (index, incident) in incidents.iter().enumerate() {
        let Ok(incident_no) = i32::try_from(index + 1) else {
            anyhow::bail!("túl sok esemény egy meccshez: {match_id}");
        };
        // Az ismeretlen oldal NULL (nem tippelünk); a DB CHECK csak a két
        // ismert értéket engedi, a NULL-t nem vizsgálja.
        let side = match incident.side.as_deref() {
            Some("home") => Some("home"),
            Some("away") => Some("away"),
            _ => None,
        };
        let (score_after_home, score_after_away) =
            match (incident.score_after_home, incident.score_after_away) {
                (Some(home), Some(away)) => (Some(home), Some(away)),
                _ => (None, None),
            };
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
        .bind(incident_no)
        .bind(side)
        .bind(&incident.incident_type)
        .bind(incident.minute)
        .bind(&incident.detail)
        .bind(&incident.player_name)
        .bind(&incident.related_player_name)
        .bind(&incident.player_source_id)
        .bind(&incident.related_player_source_id)
        .bind(score_after_home)
        .bind(score_after_away)
        .execute(&mut **tx)
        .await?;
    }
    Ok(())
}

/// Teljes csapat-statisztika (key/value) csere a forrás pillanatképével.
async fn write_team_stats(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: chrono::DateTime<Utc>,
    rows: &[crate::normalized::NormalizedTeamStat],
) -> Result<()> {
    sqlx::query("DELETE FROM fact.match_team_stats WHERE match_id = $1 AND source_id = $2")
        .bind(match_id)
        .bind(source_id)
        .execute(&mut **tx)
        .await?;
    for row in rows {
        let side = match row.side.as_str() {
            "home" => "home",
            "away" => "away",
            _ => continue,
        };
        if !row.value.is_finite() {
            continue;
        }
        sqlx::query(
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
        .bind(&row.stat_key)
        .bind(row.value)
        .execute(&mut **tx)
        .await?;
    }
    Ok(())
}

/// Meccs-statisztika upsert (per match+source; hiányzó érték NULL).
///
/// S82 óta a research forrás is ezt használja (a `day.source_code` alapján
/// feloldott `source_id`-vel), a football-data mellett.
async fn write_stats(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    source_id: Uuid,
    captured_at: chrono::DateTime<Utc>,
    stats: &crate::normalized::NormalizedStats,
) -> Result<()> {
    sqlx::query(
        "INSERT INTO fact.match_stats
         (match_id, source_id, captured_at, home_shots, away_shots,
          home_shots_on_target, away_shots_on_target, home_corners, away_corners,
          home_yellow, away_yellow, home_red, away_red, home_fouls, away_fouls,
          home_xg, away_xg)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17)
         ON CONFLICT (match_id, source_id) DO UPDATE SET
           captured_at = EXCLUDED.captured_at,
           home_shots = EXCLUDED.home_shots, away_shots = EXCLUDED.away_shots,
           home_shots_on_target = EXCLUDED.home_shots_on_target,
           away_shots_on_target = EXCLUDED.away_shots_on_target,
           home_corners = EXCLUDED.home_corners, away_corners = EXCLUDED.away_corners,
           home_yellow = EXCLUDED.home_yellow, away_yellow = EXCLUDED.away_yellow,
           home_red = EXCLUDED.home_red, away_red = EXCLUDED.away_red,
           home_fouls = EXCLUDED.home_fouls, away_fouls = EXCLUDED.away_fouls,
           home_xg = EXCLUDED.home_xg, away_xg = EXCLUDED.away_xg",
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
    .execute(&mut **tx)
    .await?;
    Ok(())
}

/// Meccs-környezet upsert (per match+source; S90).
///
/// A `captured_at` a forrás-observation `observed_at`-ja, nem a feldolgozás
/// ideje. A hiányzó adat NULL; a tartományon kívüli kapacitás/százalék NULL
/// (a DB CHECK-jét nem lehet kiváltani hibás forrás-adattal).
async fn write_environment(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    match_id: Uuid,
    source_id: Uuid,
    environment: &crate::normalized::NormalizedEnvironment,
) -> Result<()> {
    let venue_capacity = environment.venue_capacity.filter(|capacity| *capacity >= 0);
    let humidity_pct = environment
        .humidity_pct
        .filter(|pct| (0..=100).contains(pct));
    let cloud_cover_pct = environment
        .cloud_cover_pct
        .filter(|pct| (0..=100).contains(pct));
    sqlx::query(
        "INSERT INTO fact.match_environment
         (match_id, source_id, captured_at, venue_name, venue_city, venue_country,
          venue_capacity, venue_surface, venue_lat, venue_lon, temperature_c,
          weather_description, wind_speed, wind_direction, humidity_pct,
          precipitation, cloud_cover_pct, weather_observed_at)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18)
         ON CONFLICT (match_id, source_id) DO UPDATE SET
           captured_at = EXCLUDED.captured_at,
           venue_name = EXCLUDED.venue_name,
           venue_city = EXCLUDED.venue_city,
           venue_country = EXCLUDED.venue_country,
           venue_capacity = EXCLUDED.venue_capacity,
           venue_surface = EXCLUDED.venue_surface,
           venue_lat = EXCLUDED.venue_lat,
           venue_lon = EXCLUDED.venue_lon,
           temperature_c = EXCLUDED.temperature_c,
           weather_description = EXCLUDED.weather_description,
           wind_speed = EXCLUDED.wind_speed,
           wind_direction = EXCLUDED.wind_direction,
           humidity_pct = EXCLUDED.humidity_pct,
           precipitation = EXCLUDED.precipitation,
           cloud_cover_pct = EXCLUDED.cloud_cover_pct,
           weather_observed_at = EXCLUDED.weather_observed_at",
    )
    .bind(match_id)
    .bind(source_id)
    .bind(environment.observed_at)
    .bind(&environment.venue_name)
    .bind(&environment.venue_city)
    .bind(&environment.venue_country)
    .bind(venue_capacity)
    .bind(&environment.venue_surface)
    .bind(environment.venue_lat)
    .bind(environment.venue_lon)
    .bind(environment.temperature_c)
    .bind(&environment.weather_description)
    .bind(environment.wind_speed)
    .bind(&environment.wind_direction)
    .bind(humidity_pct)
    .bind(environment.precipitation)
    .bind(cloud_cover_pct)
    .bind(environment.weather_observed_at)
    .execute(&mut **tx)
    .await?;
    Ok(())
}

/// Játékvezető kapcsolása a fail-closed linkeren át; nem egzakt → NULL
/// (a linker review-sort nyit; a meccs nem blokkol emiatt).
///
/// A kontextus a meccs versenyének országa (`competition_id` a híd utáni
/// kanonikus verseny). Üres / INT / XX verseny-országnál szándékosan nincs
/// ország-szűrés: a semleges kód nem szűkíthetne egyetlen országra sem, ezért
/// a kontextus ilyenkor ország nélküli (lásd `alias_country_code`).
/// Egy forrás-jelölés a játékvezető linkeléshez (a paraméterszám miatt
/// csoportosítva; a hívási hely minden mezőt a kontextusból ad).
struct RefereeLink<'a> {
    source_id: Uuid,
    source_code: &'a str,
    match_id: Uuid,
    competition_id: Uuid,
    name: &'a str,
    /// A forrás által kimondott bíró-országa (nem a verseny országa).
    country_code: Option<&'a str>,
    captured_at: DateTime<Utc>,
}

async fn link_referee(
    pool: &PgPool,
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    link: RefereeLink<'_>,
) -> Result<()> {
    let RefereeLink {
        source_id,
        source_code,
        match_id,
        competition_id,
        name,
        country_code,
        captured_at,
    } = link;
    // Slug: ismétlődő elválasztók összevonva ("M. Oliver" → "m-oliver").
    let source_entity_id = name
        .to_ascii_lowercase()
        .chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '-' })
        .collect::<String>()
        .split('-')
        .filter(|part| !part.is_empty())
        .collect::<Vec<_>>()
        .join("-");
    // S102: a bíró SAJÁT országa a forrásból jön (core.entity.country_id-nál
    // is ez érvényesül). Ha a forrás nem ad bíró-országot, a versenyország
    // csak review-kontextusként szolgál — nem állítjuk bíróországnak.
    let competition_country: Option<String> = sqlx::query_scalar(
        "SELECT c.code
           FROM core.competition comp
           LEFT JOIN core.country c ON c.id = comp.country_id
          WHERE comp.id = $1",
    )
    .bind(competition_id)
    .fetch_optional(&mut **tx)
    .await?
    .flatten();
    let context_country = country_code
        .map(str::trim)
        .filter(|code| !code.is_empty())
        .map(str::to_string)
        .or(competition_country);
    let ctx = football_domain::identity::IdentityContext {
        // Üres / INT / XX → None (semleges kontextus, nincs ország-szűrés).
        country_code: football_domain::identity::alias_country_code(context_country.as_deref()),
        ..Default::default()
    };
    // S102 policy: a research bíró-neve megjelenítés-only (a forrás alakját a
    // `fact.match_official` tárolja), ezért nem nyitunk review-sort. Nincs
    // auto-create és nincs fuzzy merge sem: csak TELJES név egzakt egyezése
    // linkel, és csak akkor, ha a két ország (mindkét oldalon ismert) egyezik.
    // A döntés indoklása: docs/decisions/2026-11-23-referee-policy.md.
    let options = football_identity::linker::ResolveOptions {
        open_review: source_code != "research",
    };
    match football_identity::resolve_with_options(
        pool,
        source_id,
        source_code,
        "referee",
        &source_entity_id,
        name,
        &ctx,
        options,
    )
    .await
    {
        Ok(football_domain::identity::Resolution::Exact { entity_id, .. }) => {
            sqlx::query("UPDATE core.match SET referee_entity_id=$2, updated_at=now() WHERE id=$1")
                .bind(match_id)
                .bind(entity_id)
                .execute(&mut **tx)
                .await?;
        }
        Ok(_) => {
            tracing::warn!(referee = %name, "ismeretlen játékvezető: review-sor, referee NULL");
        }
        Err(err) => {
            anyhow::bail!("játékvezető-feloldás hiba (fail-closed): {err} — {name}");
        }
    }
    // S97: a forrás által kimondott nevet akkor is eltároljuk, ha az entitás-
    // link nem jött létre (nem egzakt névforma). Így a részletező meg tudja
    // jeleníteni a játékvezetőt forrás-megjelöléssel, identitás állítása nélkül.
    sqlx::query(
        "INSERT INTO fact.match_official (match_id, source_id, role, name, country_code, captured_at)
         VALUES ($1,$2,'referee',$3,$4,$5)
         ON CONFLICT (match_id, source_id, role) DO UPDATE SET
           name = EXCLUDED.name,
           country_code = EXCLUDED.country_code,
           captured_at = EXCLUDED.captured_at",
    )
    .bind(match_id)
    .bind(source_id)
    .bind(name)
    .bind(
        country_code
            .map(str::trim)
            .filter(|code| !code.is_empty()),
    )
    .bind(captured_at)
    .execute(&mut **tx)
    .await?;
    Ok(())
}

/// S90: a kanonikus meccsstátusz korrekciós szabályának döntése.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum StatusMerge<'a> {
    /// A kanonikus és az érkező státusz azonos: nincs írás.
    Unchanged,
    /// Az érkező státusz írható a kanonikus sorra.
    Write(&'a str),
    /// A kanonikus státusz védett: nem írjuk felül.
    Frozen,
}

/// S228: a S216 által leállított `date_only` placeholder sorok tartós
/// védelme. A `merge_status` sima szabálya változatlan marad: csak azokra a
/// sorokra jön extra fagyasztás, amelyeket a duplikátum-rendezés megjelölt.
fn merge_status_guarded<'a>(
    current: Option<&'a str>,
    incoming: &'a str,
    duplicate_placeholder: bool,
) -> StatusMerge<'a> {
    if duplicate_placeholder {
        StatusMerge::Frozen
    } else {
        merge_status(current, incoming)
    }
}

/// S90: a forrás státusza akkor írható a kanonikus sorra, ha a jelenlegi
/// állapot nem eredményt hordozó terminális. A védett irány nem „minden
/// terminális”, hanem a lejátszott, eredményes meccs (`finished`/`awarded`),
/// mert a forrás-utólagjavítások (pl. `canceled` → `postponed`) valós
/// adatminőségi javítások. Terminálisból nyitottra viszont sosem lépünk
/// vissza, és ugyanarra a státuszra sem írunk feleslegesen.
fn merge_status<'a>(current: Option<&'a str>, incoming: &'a str) -> StatusMerge<'a> {
    let Some(current) = current else {
        // Nincs még kanonikus sor: az ismert érkező státusz írható.
        return if is_known_status(incoming) {
            StatusMerge::Write(incoming)
        } else {
            StatusMerge::Frozen
        };
    };
    if !is_known_status(current) || !is_known_status(incoming) {
        // Fail-safe: ismeretlen bemenetre nem írunk, nem találgatunk.
        return StatusMerge::Frozen;
    }
    if current == incoming {
        return StatusMerge::Unchanged;
    }
    if is_result_bearing_terminal(current) {
        return StatusMerge::Frozen;
    }
    if is_open_status(current) {
        // Nyitott → nyitott/terminális: a forrás a frissebb.
        return StatusMerge::Write(incoming);
    }
    if is_terminal_status(incoming) {
        // Nem eredményt hordozó terminális → másik terminális: adatjavítás.
        return StatusMerge::Write(incoming);
    }
    // Terminális → nyitott: nincs visszalépés.
    StatusMerge::Frozen
}

/// Az eredményt hordozó, védett terminális állapotok.
fn is_result_bearing_terminal(status: &str) -> bool {
    matches!(status, "finished" | "awarded")
}

/// A státuszok a meccs életciklusában: nyitott (nem lezárt) állapotok.
fn is_open_status(status: &str) -> bool {
    matches!(status, "scheduled" | "confirmed" | "live" | "halftime")
}

/// Terminális (lezárt) állapotok; ezekből a szabály szerint nincs visszalépés.
fn is_terminal_status(status: &str) -> bool {
    matches!(
        status,
        "finished" | "postponed" | "canceled" | "abandoned" | "awarded"
    )
}

fn is_known_status(status: &str) -> bool {
    is_open_status(status) || is_terminal_status(status)
}

/// Azok a státuszok, amelyek mellett az eredmény konzisztens a kanonikus
/// sorral: nem keletkezik `scheduled`/`confirmed` + eredmény kombináció.
fn status_admits_result(status: &str) -> bool {
    matches!(
        status,
        "live" | "halftime" | "finished" | "awarded" | "abandoned"
    )
}

fn parse_status(value: &str) -> Result<MatchStatus> {
    match value {
        "scheduled" => Ok(MatchStatus::Scheduled),
        "confirmed" => Ok(MatchStatus::Confirmed),
        "live" => Ok(MatchStatus::Live),
        "halftime" => Ok(MatchStatus::Halftime),
        "finished" => Ok(MatchStatus::Finished),
        "postponed" => Ok(MatchStatus::Postponed),
        "canceled" => Ok(MatchStatus::Canceled),
        "abandoned" => Ok(MatchStatus::Abandoned),
        "awarded" => Ok(MatchStatus::Awarded),
        other => anyhow::bail!("ismeretlen meccsstátusz: {other}"),
    }
}

fn status_db(status: MatchStatus) -> &'static str {
    match status {
        MatchStatus::Scheduled => "scheduled",
        MatchStatus::Confirmed => "confirmed",
        MatchStatus::Live => "live",
        MatchStatus::Halftime => "halftime",
        MatchStatus::Finished => "finished",
        MatchStatus::Postponed => "postponed",
        MatchStatus::Canceled => "canceled",
        MatchStatus::Abandoned => "abandoned",
        MatchStatus::Awarded => "awarded",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stored_result_requires_both_full_time_sides() {
        let full = serde_json::json!({"home_ft": 2, "away_ft": 1, "home_ht": 1});
        let snap = stored_result_snapshot(&full).expect("teljes FT");
        assert_eq!(
            (snap.home_ft, snap.away_ft, snap.home_ht),
            (Some(2), Some(1), Some(1))
        );
        assert_eq!(snap.away_ht, None);
        assert!(stored_result_snapshot(&serde_json::json!({"home_ft": 2})).is_none());
        assert!(stored_result_snapshot(&serde_json::json!(null)).is_none());
    }

    #[test]
    fn team_name_markers_override_the_source_context() {
        let base = NormalizedTeam {
            id: None,
            source_entity_id: "src-1".into(),
            name: "Albania Women U19".into(),
            country_code: "AL".into(),
            gender: "male".into(),
            age_group: "senior".into(),
            branch: "senior".into(),
        };
        let fixed = team_with_name_markers(&base);
        assert_eq!(fixed.gender, "female");
        assert_eq!(fixed.branch, "women");
        // A névben nem jelölt csapat kontextusa változatlan marad.
        let plain = NormalizedTeam {
            name: "Albania".into(),
            ..base
        };
        let unchanged = team_with_name_markers(&plain);
        assert_eq!(unchanged.gender, "male");
        assert_eq!(unchanged.branch, "senior");
    }

    #[test]
    fn result_bearing_terminal_is_frozen() {
        // (a) Lejátszott meccset semmilyen forrás nem ír felül.
        assert_eq!(
            merge_status(Some("finished"), "postponed"),
            StatusMerge::Frozen
        );
        assert_eq!(
            merge_status(Some("finished"), "canceled"),
            StatusMerge::Frozen
        );
        assert_eq!(
            merge_status(Some("finished"), "scheduled"),
            StatusMerge::Frozen
        );
        assert_eq!(
            merge_status(Some("awarded"), "finished"),
            StatusMerge::Frozen
        );
    }

    #[test]
    fn non_result_terminal_corrections_are_allowed() {
        // (b) postponed → finished, (c) canceled → postponed, (d) canceled → finished.
        assert_eq!(
            merge_status(Some("postponed"), "finished"),
            StatusMerge::Write("finished")
        );
        assert_eq!(
            merge_status(Some("canceled"), "postponed"),
            StatusMerge::Write("postponed")
        );
        assert_eq!(
            merge_status(Some("canceled"), "finished"),
            StatusMerge::Write("finished")
        );
        assert_eq!(
            merge_status(Some("abandoned"), "finished"),
            StatusMerge::Write("finished")
        );
    }

    #[test]
    fn same_status_is_a_noop() {
        // (e) Ugyanaz a státusz: nincs státusz-írás; az eredmény ettől még
        // frissülhet (a hívó az eredményt külön kezeli).
        for status in [
            "scheduled",
            "confirmed",
            "live",
            "halftime",
            "finished",
            "postponed",
            "canceled",
            "abandoned",
            "awarded",
        ] {
            assert_eq!(
                merge_status(Some(status), status),
                StatusMerge::Unchanged,
                "{status}"
            );
        }
    }

    #[test]
    fn missing_current_status_is_written() {
        // (f) Nincs még kanonikus sor: bármelyik ismert státusz írható.
        assert_eq!(
            merge_status(None, "scheduled"),
            StatusMerge::Write("scheduled")
        );
        assert_eq!(
            merge_status(None, "finished"),
            StatusMerge::Write("finished")
        );
        assert_eq!(
            merge_status(None, "canceled"),
            StatusMerge::Write("canceled")
        );
    }

    #[test]
    fn open_statuses_can_progress() {
        // A forrás frissebb nyitott állapota felülírhatja a régit, különben
        // a live meccs örökre scheduled maradna.
        assert_eq!(
            merge_status(Some("scheduled"), "confirmed"),
            StatusMerge::Write("confirmed")
        );
        assert_eq!(
            merge_status(Some("scheduled"), "live"),
            StatusMerge::Write("live")
        );
        assert_eq!(
            merge_status(Some("live"), "halftime"),
            StatusMerge::Write("halftime")
        );
        assert_eq!(
            merge_status(Some("halftime"), "live"),
            StatusMerge::Write("live")
        );
    }

    #[test]
    fn terminal_does_not_reopen_to_open() {
        // A régi monotónia marad: terminálisból nyitottra nincs visszalépés.
        assert_eq!(
            merge_status(Some("canceled"), "scheduled"),
            StatusMerge::Frozen
        );
        assert_eq!(
            merge_status(Some("postponed"), "confirmed"),
            StatusMerge::Frozen
        );
        assert_eq!(
            merge_status(Some("abandoned"), "halftime"),
            StatusMerge::Frozen
        );
    }

    #[test]
    fn unknown_status_input_is_frozen() {
        assert_eq!(
            merge_status(Some("nincs-ilyen"), "finished"),
            StatusMerge::Frozen
        );
        assert_eq!(
            merge_status(Some("scheduled"), "nincs-ilyen"),
            StatusMerge::Frozen
        );
        assert_eq!(merge_status(None, "nincs-ilyen"), StatusMerge::Frozen);
    }

    #[test]
    fn result_is_only_consistent_with_played_statuses() {
        for status in ["live", "halftime", "finished", "awarded", "abandoned"] {
            assert!(status_admits_result(status), "{status}");
        }
        for status in [
            "scheduled",
            "confirmed",
            "postponed",
            "canceled",
            "nincs-ilyen",
        ] {
            assert!(!status_admits_result(status), "{status}");
        }
    }

    #[test]
    fn duplicate_placeholder_is_never_resurrected_by_source() {
        // S228: a védett sort sem a dokumentált S90 korrekció, sem egy
        // jövőbeli `scheduled` visszalépés nem állíthatja át.
        for incoming in ["postponed", "finished", "scheduled", "live"] {
            assert_eq!(
                merge_status_guarded(Some("canceled"), incoming, true),
                StatusMerge::Frozen,
                "incoming={incoming}"
            );
        }
        // Jelölés nélkül a sima forrásjavítás változatlanul működik.
        assert_eq!(
            merge_status_guarded(Some("canceled"), "postponed", false),
            StatusMerge::Write("postponed")
        );
        assert_eq!(
            merge_status_guarded(None, "scheduled", false),
            StatusMerge::Write("scheduled")
        );
    }

    #[test]
    fn espn_link_control_only_blocks_a_different_known_id() {
        // Nincs ESPN-ref a jelöltön: a bejövő rekord kiegészítheti (nem ütközés).
        assert!(!espn_id_conflicts(Some("401938871"), &[]));
        // Ugyanaz az ESPN-ID: nincs ütközés.
        assert!(!espn_id_conflicts(
            Some("401938871"),
            &["espn:401938871".to_string()]
        ));
        // Eltérő ismert ESPN-ID: nem olvasztható össze.
        assert!(espn_id_conflicts(
            Some("401938871"),
            &["espn:999999".to_string()]
        ));
        // Nincs bejövő ESPN-ID: a kontroll nem tüzel.
        assert!(!espn_id_conflicts(None, &["espn:999999".to_string()]));
    }

    #[test]
    fn team_context_country_prefers_the_domestic_league_country() {
        // Hazai liga: a liga országa nyer a téves név-találat ellenében.
        assert_eq!(
            team_context_country("MX", "ES", "Liga MX"),
            "MX",
            "mexikói ligában a spanyol Guadalajara nem írhatja felül"
        );
        // Ismeretlen/nemzetközi liga: marad a név-alapú következtetés.
        assert_eq!(team_context_country("", "ES", "International"), "ES");
        assert_eq!(team_context_country("XX", "ES", "World Cup"), "ES");
        // Nincs név-találat: a liga országa a helyes kontextus.
        assert_eq!(team_context_country("AU", "", "A-League"), "AU");
        // Határon átnyúló liga: a tagország név-találata érvényesül.
        assert_eq!(team_context_country("US", "CA", "MLS"), "CA");
        // Ugyanaz a kód: változatlan.
        assert_eq!(team_context_country("MX", "MX", "Liga MX"), "MX");
        // Határon átnyúló ligában sem nyerhet idegen, nem-tagország.
        assert_eq!(team_context_country("US", "ES", "MLS Next Pro"), "US");
    }

    #[test]
    fn known_status_set_matches_the_database_contract() {
        // A `status_db`/`parse_status` összes értéke ismert kell legyen,
        // különben a merge-szabály csendben eldobná a saját státuszunkat.
        for status in [
            "scheduled",
            "confirmed",
            "live",
            "halftime",
            "finished",
            "postponed",
            "canceled",
            "abandoned",
            "awarded",
        ] {
            assert!(is_known_status(status), "{status}");
            assert!(
                is_open_status(status) ^ is_terminal_status(status),
                "{status} pontosan egy kategóriába tartozik"
            );
        }
    }
}
