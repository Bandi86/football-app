//! Duplikátum-kezelő és egyesítő CLI-parancsok (`footballctl dedupe ...`).
//!
//! A `main.rs` match-ágaiból kiemelt, viselkedésében változatlan modul
//! (2026-12-16, rendezési/refaktor kör).

use anyhow::Result;
use sqlx::PgPool;

use crate::DedupeAction;

pub async fn run(pool: &PgPool, action: DedupeAction) -> Result<()> {
    match action {
        DedupeAction::Matches {
            date,
            to,
            apply,
            deny,
        } => {
            let deny_list: Vec<String> = deny
                .as_deref()
                .map(|d| d.split('|').map(|x| x.trim().to_string()).collect())
                .unwrap_or_default();
            let groups = match to {
                Some(end) => {
                    football_storage::repositories::dedupe::duplicate_groups_between(
                        &pool, date, end,
                    )
                    .await?
                }
                None => {
                    football_storage::repositories::dedupe::duplicate_groups(&pool, date)
                        .await?
                }
            };
            if groups.is_empty() {
                println!("nincs duplikált meccs ezen a napon: {date}");
            } else {
                let mut merges = 0usize;
                let mut skipped = 0usize;
                for group in &groups {
                    // Túlélő: nem deny-olt név; ha mindkettő/egyik sem,
                    // a legkorábbi sor.
                    let survivor = group
                        .matches
                        .iter()
                        .filter(|m| !deny_list.iter().any(|d| d == &m.competition_name))
                        .min_by_key(|m| m.created_at)
                        .or_else(|| group.matches.iter().min_by_key(|m| m.created_at))
                        .expect("csoport nem üres");
                    println!(
                        "csoport {} — túlélő: {} [{}]",
                        group.key, survivor.match_id, survivor.competition_name
                    );
                    for m in group
                        .matches
                        .iter()
                        .filter(|m| m.match_id != survivor.match_id)
                    {
                        println!(
                            "  áldozat: {} [{}] (prov={}, result={}, odds={}, gate={:?})",
                            m.match_id,
                            m.competition_name,
                            m.provenance_count,
                            m.has_result,
                            m.has_odds,
                            m.gate_state
                        );
                        if apply {
                            // Egy hibás/kockázatos pár ne állítsa meg a
                            // teljes napi takarítást: kihagyjuk, jelezzük.
                            let outcome: Result<()> = async {
                                let same =
                                    football_storage::repositories::dedupe::is_same_match(
                                        &pool,
                                        survivor.match_id,
                                        m.match_id,
                                    )
                                    .await?;
                                anyhow::ensure!(
                                    same,
                                    "a pár nem ugyanaz a meccs: {} / {}",
                                    survivor.match_id,
                                    m.match_id
                                );
                                football_storage::repositories::dedupe::merge_duplicate(
                                    &pool,
                                    survivor.match_id,
                                    m.match_id,
                                    "S16 dedupe (duplikált kanonikus meccs)",
                                )
                                .await?;
                                Ok(())
                            }
                            .await;
                            match outcome {
                                Ok(()) => merges += 1,
                                Err(err) => {
                                    skipped += 1;
                                    println!("  kihagyva: {err:#}");
                                }
                            }
                        }
                    }
                }
                println!(
                    "duplikált csoportok: {}, merge-ek: {}, kihagyva: {}{}",
                    groups.len(),
                    merges,
                    skipped,
                    if apply {
                        ""
                    } else {
                        " (dry-run — --apply a végrehajtáshoz)"
                    }
                );
            }
        }
        DedupeAction::Aliases {
            from,
            to,
            apply,
            min_similarity,
        } => {
            let groups =
                football_storage::repositories::dedupe::find_cross_source_alias_duplicates(
                    &pool,
                    from,
                    to,
                    min_similarity,
                )
                .await?;
            if groups.is_empty() {
                println!(
                    "nincs cross-source névváltozat-duplikátum a {from}..{to} tartományban"
                );
                println!(
                    "csoportok: 0, csapat-merge-ek: 0, fixture-merge-ek: 0, fixture-twin merge-ek: 0, kihagyva: 0{}",
                    if apply {
                        ""
                    } else {
                        " (dry-run — --apply a végrehajtáshoz)"
                    }
                );
            } else {
                let mut team_merges = 0usize;
                let mut fixture_merges = 0usize;
                let mut fixture_twin_merges = 0usize;
                let mut skipped = 0usize;
                for group in &groups {
                    println!(
                        "csoport — {} ({} {}) | eltérő oldal: {}, hasonlóság {:.3}, bizonyíték: {}",
                        group.competition_name,
                        group.kickoff_at.date_naive(),
                        group.kickoff_at.time(),
                        group.side.as_str(),
                        group.similarity,
                        group.evidence.as_str()
                    );
                    println!(
                        "  túlélő: {} [{} - {}]",
                        group.survivor.match_id,
                        group.survivor.home_name,
                        group.survivor.away_name
                    );
                    println!(
                        "  áldozat: {} [{} - {}]",
                        group.duplicate.match_id,
                        group.duplicate.home_name,
                        group.duplicate.away_name
                    );
                    println!(
                        "  csapat-névváltozat: {} / {}",
                        group.survivor_team_name(),
                        group.duplicate_team_name()
                    );
                    println!("  bizonyíték: {}", group.evidence_text());
                    if !group.evidence.merges_team_entity() {
                        println!(
                            "  csapat-entitás NEM merge-elve (twin: csak a fixture olvad össze)"
                        );
                    }
                    if apply {
                        let outcome =
                            football_storage::repositories::dedupe::apply_cross_source_alias_group(
                                &pool, group,
                            )
                            .await;
                        match outcome {
                            Ok(report) => {
                                if group.evidence.merges_team_entity() {
                                    fixture_merges += 1;
                                    if report.merged_entity_id.is_some() {
                                        team_merges += 1;
                                    }
                                } else {
                                    fixture_twin_merges += 1;
                                }
                                println!(
                                    "  merge kész: audit={} | csapat-merge={:?}",
                                    report.match_audit_id, report.merged_entity_id
                                );
                            }
                            Err(err) => {
                                skipped += 1;
                                println!("  kihagyva: {err:#}");
                            }
                        }
                    } else if group.evidence.merges_team_entity() {
                        // Dry-run: a tervezett merge-ek osztály szerint.
                        fixture_merges += 1;
                        team_merges += 1;
                    } else {
                        fixture_twin_merges += 1;
                    }
                }
                println!(
                    "csoportok: {}, csapat-merge-ek: {}, fixture-merge-ek: {}, fixture-twin merge-ek: {}, kihagyva: {}{}",
                    groups.len(),
                    team_merges,
                    fixture_merges,
                    fixture_twin_merges,
                    skipped,
                    if apply {
                        ""
                    } else {
                        " (dry-run — --apply a végrehajtáshoz)"
                    }
                );
            }
        }
        DedupeAction::SameDay { date, to } => {
            let end = to.unwrap_or(date);
            let groups =
                football_storage::repositories::dedupe::same_day_pair_groups(&pool, date, end)
                    .await?;
            if groups.is_empty() {
                println!(
                    "nincs verseny-független azonos-napos csapatpár-jelölt: {date} – {end}"
                );
            } else {
                use football_storage::repositories::dedupe::PairConfidence;
                let mut strong = 0usize;
                let mut weak = 0usize;
                for group in &groups {
                    match group.confidence {
                        PairConfidence::Strong => strong += 1,
                        PairConfidence::Weak => weak += 1,
                    }
                    println!(
                        "csoport same-day|{}|{}|{}",
                        match group.confidence {
                            PairConfidence::Strong => "erős",
                            PairConfidence::Weak => "gyenge",
                        },
                        group.day,
                        group.key
                    );
                    for m in &group.matches {
                        println!(
                            "  sor: {} [{}] {} {}–{} (prov={}, result={})",
                            m.match_id,
                            m.competition_name,
                            m.kickoff_at,
                            m.home_name,
                            m.away_name,
                            m.provenance_count,
                            m.has_result
                        );
                    }
                }
                println!(
                    "jelölt-csoportok: {} (erős {}, gyenge {}), merge: 0 — csak jelzés, nincs --apply",
                    groups.len(),
                    strong,
                    weak
                );
            }
        }
        DedupeAction::Pair {
            survivor,
            duplicate,
            note,
        } => {
            let audit = football_storage::repositories::dedupe::merge_duplicate(
                &pool, survivor, duplicate, &note,
            )
            .await?;
            println!("merge kész: {audit} | túlélő {survivor} | áldozat {duplicate}");
        }
        DedupeAction::Variants {
            date,
            to,
            apply,
            allow_loose,
            cross_competition,
        } => {
            // A forrás- és a megjelenítési nap eltérhet (a meccsek a helyi
            // időzóna szerint csoportosulnak, a lekérdezés UTC-napra bont),
            // ezért ±1 napos ablakban keresünk; a párosítás saját 12 órás
            // kickoff-korlátja továbbra is kizárja a következő napi meccseket.
            // Tartomány-módban (`--to`) a teljes intervallumot vizsgáljuk.
            let end_date = to;
            let (from, to) = match to {
                Some(end) => (date, end),
                None => (
                    date.pred_opt().unwrap_or(date),
                    date.succ_opt().unwrap_or(date),
                ),
            };
            let groups =
                football_storage::repositories::dedupe::variant_duplicate_groups_between(
                    &pool,
                    from,
                    to,
                    cross_competition,
                )
                .await?;
            if groups.is_empty() {
                match (date, end_date) {
                    (start, Some(end)) => {
                        println!("nincs név-variáns duplikátum a tartományban: {start} – {end}")
                    }
                    (start, None) => {
                        println!("nincs név-variáns duplikátum ezen a napon: {start}")
                    }
                }
            } else {
                let mut merges = 0usize;
                let mut skipped = 0usize;
                for group in &groups {
                    // Túlélő: amelyiknél van eredmény, majd több
                    // provenance, végül a legkorábbi sor (determinisztikus).
                    // Cross-competition módban a verseny-ország/gát is
                    // számít: a verifikáltabb, jobb (kisebb) prioritású
                    // verseny-entitás marad.
                    let survivor = if cross_competition {
                        group
                            .matches
                            .iter()
                            .max_by_key(|m| {
                                (
                                    m.has_result,
                                    // A pontos kezdésű sor a jobb túlélő: a
                                    // `date_only` placeholder idejű sor csak
                                    // végső esetben maradjon meg.
                                    m.kickoff_precision != "date_only",
                                    m.has_odds,
                                    m.provenance_count,
                                    m.gate_state.as_deref() == Some("verified_publish"),
                                    std::cmp::Reverse(m.competition_priority),
                                    std::cmp::Reverse(m.created_at),
                                )
                            })
                            .expect("csoport nem üres")
                    } else {
                        group
                            .matches
                            .iter()
                            .max_by_key(|m| {
                                (
                                    m.has_result,
                                    m.kickoff_precision != "date_only",
                                    m.has_odds,
                                    m.provenance_count,
                                    std::cmp::Reverse(m.created_at),
                                )
                            })
                            .expect("csoport nem üres")
                    };
                    println!(
                        "csoport {} — túlélő: {} [{} {} - {}]",
                        group.key,
                        survivor.match_id,
                        survivor.competition_name,
                        survivor.home_name,
                        survivor.away_name
                    );
                    for m in group
                        .matches
                        .iter()
                        .filter(|m| m.match_id != survivor.match_id)
                    {
                        println!(
                            "  áldozat: {} [{} {} - {}] (prov={}, result={}, odds={})",
                            m.match_id,
                            m.competition_name,
                            m.home_name,
                            m.away_name,
                            m.provenance_count,
                            m.has_result,
                            m.has_odds
                        );
                        if apply {
                            let outcome: Result<()> = async {
                                let same = if allow_loose {
                                    football_storage::repositories::dedupe::is_variant_same_match(
                                        &pool,
                                        survivor.match_id,
                                        m.match_id,
                                        cross_competition,
                                    )
                                    .await?
                                } else {
                                    football_storage::repositories::dedupe::is_strict_variant_same_match(
                                        &pool,
                                        survivor.match_id,
                                        m.match_id,
                                        cross_competition,
                                    )
                                    .await?
                                };
                                anyhow::ensure!(
                                    same,
                                    "nem név-variáns pár (azonos nap, egyező vagy 2 órával eltérő kickoff és korosztály-jelölés nélküli név kell; cross-competition módban azonos normalizált verseny-ország és csapat-kontextus is; lazább kézi döntéshez: --allow-loose): {} / {}",
                                    survivor.match_id,
                                    m.match_id
                                );
                                let note = if allow_loose {
                                    "S37c dedupe (név-variáns duplikátum, kézi döntés)"
                                } else {
                                    "S37c dedupe (név-variáns duplikátum)"
                                };
                                football_storage::repositories::dedupe::merge_duplicate(
                                    &pool,
                                    survivor.match_id,
                                    m.match_id,
                                    note,
                                )
                                .await?;
                                Ok(())
                            }
                            .await;
                            match outcome {
                                Ok(()) => merges += 1,
                                Err(err) => {
                                    skipped += 1;
                                    println!("  kihagyva: {err:#}");
                                }
                            }
                        }
                    }
                }
                println!(
                    "névvariáns-csoportok: {}, merge-ek: {}, kihagyva: {}{}",
                    groups.len(),
                    merges,
                    skipped,
                    if apply {
                        ""
                    } else {
                        " (dry-run — --apply a végrehajtáshoz)"
                    }
                );
            }
        }
        DedupeAction::Fixtures {
            from,
            to,
            competition,
            apply,
            limit,
            review_note,
        } => {
            let groups = football_storage::repositories::dedupe::duplicate_fixture_groups(
                &pool,
                from,
                to,
                competition.as_deref(),
            )
            .await?;
            let mut merges = 0usize;
            let mut safe = 0usize;
            let mut risky = 0usize;
            'groups: for group in &groups {
                // Túlélő: footballdata-provenance előbb, tie-break a
                // legkorábbi created_at (S26 spec 3. pont).
                let survivor = group
                    .matches
                    .iter()
                    .min_by_key(|m| {
                        (
                            !m.source_codes.split(',').any(|c| c == "footballdata"),
                            m.created_at,
                        )
                    })
                    .expect("csoport nem üres");
                for m in group
                    .matches
                    .iter()
                    .filter(|m| m.match_id != survivor.match_id)
                {
                    let mirrored = m.home_team_id == survivor.away_team_id
                        && m.away_team_id == survivor.home_team_id;
                    let results_ok = !m.has_result
                        || !survivor.has_result
                        || (m.home_ft == survivor.home_ft && m.away_ft == survivor.away_ft);
                    if mirrored || (!results_ok && review_note.is_none()) {
                        risky += 1;
                        println!(
                            "KOCKÁZAT [{}] {} — {} vs {} | {}: kickoff {} / {} | eredmény {:?}-{:?} / {:?}-{:?} | forrás {} / {} | ok: {}",
                            group.key,
                            m.competition_name,
                            m.home_name,
                            m.away_name,
                            m.kickoff_at.date_naive(),
                            survivor.kickoff_at,
                            m.kickoff_at,
                            survivor.home_ft,
                            survivor.away_ft,
                            m.home_ft,
                            m.away_ft,
                            survivor.source_codes,
                            m.source_codes,
                            if mirrored {
                                "tükrözött orientáció"
                            } else {
                                "eltérő eredmény"
                            }
                        );
                        continue;
                    }
                    safe += 1;
                    if apply
                        && let Some(lim) = limit
                        && merges >= lim
                    {
                        println!("merge-limit elérve: {lim}");
                        break 'groups;
                    }
                    if apply {
                        let outcome: Result<()> = async {
                            let same = if review_note.is_some() {
                                football_storage::repositories::dedupe::same_fixture_identity(
                                    &pool,
                                    survivor.match_id,
                                    m.match_id,
                                )
                                .await?
                            } else {
                                let same_fixture =
                                    football_storage::repositories::dedupe::is_same_fixture(
                                        &pool,
                                        survivor.match_id,
                                        m.match_id,
                                    )
                                    .await?;
                                if same_fixture {
                                    true
                                } else {
                                    // S97b: eltérő szezon, de PONTOSAN azonos
                                    // kickoff-pillanat és csapatpár — forrás-
                                    // feloldási hiba, nem valódi külön meccs.
                                    football_storage::repositories::dedupe::is_same_instant_fixture(
                                        &pool,
                                        survivor.match_id,
                                        m.match_id,
                                    )
                                    .await?
                                }
                            };
                            anyhow::ensure!(
                                same,
                                "a pár nem ugyanaz a fixture: {} / {}",
                                survivor.match_id,
                                m.match_id
                            );
                            let note = match review_note.as_ref() {
                                Some(review) => format!(
                                    "S26 felülvizsgált fixture-rekonciliáció: {} | kickoff {} → {} | eltérő eredmény a forrásokban: {:?}-{:?} vs {:?}-{:?} | a túlélő eredményét külső forrás igazolta",
                                    review,
                                    m.kickoff_at,
                                    survivor.kickoff_at,
                                    survivor.home_ft,
                                    survivor.away_ft,
                                    m.home_ft,
                                    m.away_ft
                                ),
                                None => format!(
                                    "S26 fixture-rekonciliáció: kickoff {} → {} (forrás-prioritás), eredmény egyezik",
                                    m.kickoff_at, survivor.kickoff_at
                                ),
                            };
                            football_storage::repositories::dedupe::merge_duplicate(
                                &pool,
                                survivor.match_id,
                                m.match_id,
                                &note,
                            )
                            .await?;
                            Ok(())
                        }
                        .await;
                        match outcome {
                            Ok(()) => merges += 1,
                            Err(err) => {
                                risky += 1;
                                println!("  kihagyva: {err:#}");
                            }
                        }
                    }
                }
            }
            // Dátumon átnyúló párok (kickoff <24h, de más UTC-nap) — a
            // nap-kulcsú csoportosítás ezeket nem látja; külön lista.
            // S319b: auto-merge csak bizonyított azonosságnál fut (azonos
            // verseny + csapatpár + orientáció, 24 órán belüli kickoff,
            // nem ellentmondó eredmény). A tükrözött párt és az eltérő
            // eredményt kézi döntésre hagyjuk.
            let straddling = football_storage::repositories::dedupe::straddling_fixture_pairs(
                &pool, from, to,
            )
            .await?;
            for pair in &straddling {
                risky += 1;
                println!(
                    "KOCKÁZAT [dátumon átnyúló] {}: {} vs {} | {} {} / {} {}{}",
                    pair.competition_name,
                    pair.home_name,
                    pair.away_name,
                    pair.earlier.kickoff_at,
                    pair.earlier.kickoff_precision,
                    pair.later.kickoff_at,
                    pair.later.kickoff_precision,
                    if pair.mirrored { " | tükrözött" } else { "" }
                );
                if !apply {
                    continue;
                }
                // Túlélő: eredmény, pontos kickoff, több provenance, korábbi
                // sor. A `date_only` placeholder idejű sor csak végső esetben
                // marad meg.
                let rank = |s: &football_storage::repositories::dedupe::StraddlingSide| {
                    (
                        s.has_result(),
                        s.kickoff_precision != "date_only",
                        s.provenance_count,
                        std::cmp::Reverse(s.created_at),
                    )
                };
                let (survivor, victim) = if rank(&pair.earlier) >= rank(&pair.later) {
                    (&pair.earlier, &pair.later)
                } else {
                    (&pair.later, &pair.earlier)
                };
                let same = if review_note.is_some() {
                    football_storage::repositories::dedupe::same_fixture_identity_any_day(
                        &pool,
                        survivor.match_id,
                        victim.match_id,
                    )
                    .await?
                } else {
                    !pair.mirrored
                        && football_storage::repositories::dedupe::same_fixture_any_day(
                            &pool,
                            survivor.match_id,
                            victim.match_id,
                        )
                        .await?
                };
                if !same {
                    println!(
                        "  kihagyva: nem bizonyított ugyanaz a fixture ({} / {})",
                        pair.earlier.match_id, pair.later.match_id
                    );
                    continue;
                }
                let note = match review_note.as_ref() {
                    Some(review) => format!(
                        "S26 felülvizsgált dátumon-átnyúló fixture: {review} | {} → {}",
                        victim.kickoff_at, survivor.kickoff_at
                    ),
                    None => format!(
                        "S319b dátumon-átnyúló fixture (azonos verseny/csapatpár, <24h, egyező eredmény): {} → {}",
                        victim.kickoff_at, survivor.kickoff_at
                    ),
                };
                let merged = football_storage::repositories::dedupe::merge_duplicate(
                    &pool,
                    survivor.match_id,
                    victim.match_id,
                    &note,
                )
                .await;
                match merged {
                    Ok(_) => {
                        merges += 1;
                        risky -= 1;
                    }
                    Err(err) => println!("  kihagyva: {err:#}"),
                }
            }
            println!(
                "fixture-csoportok: {}, biztonságos pár: {}, kockázatos: {}, merge-ek: {}{}",
                groups.len(),
                safe,
                risky,
                merges,
                if apply {
                    ""
                } else {
                    " (dry-run — --apply a végrehajtáshoz)"
                }
            );
        }
    }
    Ok(())
}
