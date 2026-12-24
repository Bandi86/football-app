use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Utc};
use sqlx::PgPool;
use uuid::Uuid;

use crate::math::{
    KELLY_FRACTION, MIN_STAKE, MatchResultView, RULE_VERSION, START_PORTFOLIO, config_for,
    effective_odds, select_slips, settlement_legs, slip_payout,
};
use crate::model::{
    BotDay, Candidate, LedgerRow, Lesson, PickLeg, PickSlip, SlipWithSettlement, ThemeStat,
};

#[derive(sqlx::FromRow)]
struct CandidateRow {
    match_id: Uuid,
    home: String,
    away: String,
    market: String,
    outcome: String,
    line: f64,
    odds: f64,
    probability: f64,
    fair_probability: Option<f64>,
    model_version: String,
    source_code: String,
    source_record_key: String,
    observed_at: DateTime<Utc>,
    odds_sources: i32,
}

fn source_url(source: &str, key: &str) -> String {
    let digits = key.trim_start_matches(|c: char| !c.is_ascii_digit());
    match source {
        "research" | "fotmob" if !digits.is_empty() => {
            format!("https://www.fotmob.com/match/{digits}")
        }
        "espn" if !digits.is_empty() => {
            format!("https://www.espn.com/soccer/match/_/gameId/{digits}")
        }
        "tipplap" => format!("https://www.tipplap.hu/meccsek/{key}"),
        "livescore" if !digits.is_empty() => {
            format!("https://www.livescore.com/en/football/match/{digits}")
        }
        _ => format!("source://{source}/{key}"),
    }
}

/// A nap kiválasztható lábai: modell-valószínűség (`analytics.prediction`) +
/// kiválasztáskori odds (`fact.odds_quote`) + forrás és megfigyelési idő
/// (`stage.observation` → `identity.source_entity_ref`).
pub async fn fetch_candidates(
    pool: &PgPool,
    date: NaiveDate,
    fresh_hours: i64,
    only_future: bool,
) -> Result<Vec<Candidate>> {
    // 2026-12-13: egy napon több modellverzió is élhet (régi v1 + új
    // temp-rho). A botnak CSAK a legfrissebb modellt szabad használnia,
    // különben két külön szelvényt ír ugyanarra a napra két külön modellből.
    // 2026-12-15: `fresh_hours` 87600 (replay) esetén a nap összes meccsét
    // látni kell, ezért a "már elkezdődött" szűrés a hívó döntése
    // (`only_future` paraméter). A napi `generate` only_future=true-val fut,
    // a replay false-szal (ott a múltbeli nap nyers jelöltjeit méri).
    // 2026-12-24: a dátum szerinti legfrissebb verzió a legutóbb megjelent
    // (`min(as_of)`), nem a legnagyobb `as_of`-ú sor: egy régi verzió későbbi
    // sorai nem nyomhatják el az új verziót.
    let latest_model: Option<String> = sqlx::query_scalar(
        "SELECT model_version FROM analytics.prediction
          WHERE as_of <= $1 AND quality='ok'
          GROUP BY model_version
          ORDER BY min(as_of) DESC, max(created_at) DESC, model_version DESC
          LIMIT 1",
    )
    .bind(date.and_hms_opt(23, 59, 59).map(|naive| naive.and_utc()))
    .fetch_optional(pool)
    .await?;
    let rows = sqlx::query_as::<_, CandidateRow>(
        r#"
        SELECT DISTINCT ON (m.id, p.market, p.outcome, p.line)
               m.id AS match_id, ht.name AS home, aw.name AS away,
               p.market, p.outcome, p.line::double precision AS line,
               q.price::double precision AS odds, p.probability,
               (SELECT (1.0 / q.price) / NULLIF(sum(1.0 / qq.price), 0)
                  FROM fact.odds_quote qq
                 WHERE qq.match_id = q.match_id AND qq.market = q.market
                   AND qq.line = q.line AND qq.source_id = q.source_id
                   AND qq.bookmaker = q.bookmaker AND qq.phase = q.phase
                HAVING count(DISTINCT qq.outcome) >=
                       CASE WHEN q.market = '1x2' THEN 3 ELSE 2 END
               )::double precision AS fair_probability,
               p.model_version, s.code AS source_code, o.source_record_key,
               o.observed_at,
               (SELECT count(DISTINCT q2.source_id) FROM fact.odds_quote q2
                  WHERE q2.match_id = m.id AND q2.market = p.market
                    AND q2.outcome = p.outcome AND q2.line = p.line
                    AND q2.price BETWEEN 1.30 AND 5.00)::int AS odds_sources
        FROM analytics.prediction p
        JOIN core.match m ON m.id = p.match_id
        JOIN core.team ht ON ht.id = m.home_team_id
        JOIN core.team aw ON aw.id = m.away_team_id
        JOIN fact.odds_quote q ON q.match_id = m.id AND q.market = p.market
             AND q.outcome = p.outcome AND q.line = p.line
        JOIN identity.source_entity_ref r ON r.entity_id = m.id AND r.entity_kind = 'match'
        JOIN stage.observation o ON o.source_record_key = r.source_entity_id
             AND o.entity_kind = 'match' AND o.aspect = 'match_odds'
        JOIN ops.source s ON s.id = o.source_id
        WHERE m.kickoff_at::date = $1
          AND p.quality = 'ok'
          AND p.as_of <= m.kickoff_at
          -- BTTS kizárva (Kitti 2026-11-30.2 B). 2026-12-21: a modell
          -- által számolt kísérleti piacok is bekerülnek a jelöltek közé, de
          -- a napi core szelvény csak 1x2/ou lehet (lásd math::is_core_market).
          AND p.market IN ('1x2', 'ou', 'dc', 'dnb', 'odd_even',
                           'home_clean_sheet', 'away_clean_sheet')
          AND q.price BETWEEN 1.30 AND 5.00
          AND (NOT $4 OR m.kickoff_at > now())
          AND o.observed_at > now() - ($2::integer * interval '1 hour')
          AND ($3::text IS NULL OR p.model_version = $3)
        -- Az E) kereszt-ellenőrzés NEM kemény kapu: a mért adatokban a legtöbb
        -- lábnak egyetlen source_id-ja van (11-30: 32/32 jelölt), ezért a
        -- >=2 forrás követelmény 0 szelvényt eredményezne. Az odds_sources
        -- mező lágy preferenciaként szerepel a rendezésben (lásd math.rs).
        ORDER BY m.id, p.market, p.outcome, p.line, p.as_of DESC, q.price DESC
        "#,
    )
    .bind(date)
    .bind(fresh_hours)
    .bind(latest_model)
    .bind(only_future)
    .fetch_all(pool)
    .await
    .with_context(|| "kittybot candidates")?;

    Ok(rows
        .into_iter()
        .map(|r| Candidate {
            match_id: r.match_id,
            home: r.home,
            away: r.away,
            market: r.market,
            outcome: r.outcome,
            line: r.line,
            odds: r.odds,
            probability: r.probability,
            fair_probability: r.fair_probability.unwrap_or(0.0),
            model_version: r.model_version,
            source_url: source_url(&r.source_code, &r.source_record_key),
            source_code: r.source_code,
            source_record_key: r.source_record_key,
            observed_at: r.observed_at,
            odds_sources: r.odds_sources,
        })
        .collect())
}

pub async fn portfolio_before(pool: &PgPool) -> Result<f64> {
    let value: Option<f64> = sqlx::query_scalar(
        "SELECT closing::double precision FROM kitti_bot.ledger ORDER BY date DESC LIMIT 1",
    )
    .fetch_optional(pool)
    .await?;
    Ok(value.unwrap_or(START_PORTFOLIO))
}

/// Utolsó 30 nap 1X2 mérés: (modell Brier, piac Brier) `analytics.measurement`.
/// Hiány → `(NaN, NaN)` → a kapu nem lép (nem kitalált).
pub async fn last_30d_1x2_brier(pool: &PgPool) -> Result<(f64, f64)> {
    let row: Option<(f64, f64)> = sqlx::query_as(
        r#"SELECT brier::double precision, brier_market::double precision
           FROM analytics.measurement
           WHERE market = '1x2'
             AND created_at >= now() - interval '30 days'
             AND brier IS NOT NULL AND brier_market IS NOT NULL
           ORDER BY created_at DESC LIMIT 1"#,
    )
    .fetch_optional(pool)
    .await?;
    Ok(row.unwrap_or((f64::NAN, f64::NAN)))
}

/// Brier-trend (5. tétel): a legutóbbi és az azt megelőző 1X2 mérés különbsége.
/// Pozitív = a modell Brier-e nőtt (romlott), negatív = javult. Piachoz képest
/// számolt trend: `(brier - brier_market)` most minusz az előző ilyen különbség.
/// Csak olvasó SQL; hiány → NaN, a döntési kapu nem változik.
pub async fn brier_trend_1x2(pool: &PgPool) -> Result<f64> {
    let rows: Vec<(f64, f64)> = sqlx::query_as(
        r#"SELECT brier::double precision, brier_market::double precision
           FROM analytics.measurement
           WHERE market = '1x2'
             AND brier IS NOT NULL AND brier_market IS NOT NULL
           ORDER BY created_at DESC LIMIT 2"#,
    )
    .fetch_all(pool)
    .await?;
    if rows.len() < 2 {
        return Ok(f64::NAN);
    }
    let gap_now = rows[0].0 - rows[0].1;
    let gap_prev = rows[1].0 - rows[1].1;
    Ok(gap_now - gap_prev)
}

/// Az utolsó lezárt nap nyeresége (negatív, ha veszteség).
pub async fn last_settled_profit(pool: &PgPool) -> Result<f64> {
    let value: Option<f64> = sqlx::query_scalar(
        r#"SELECT (payout::double precision - stake::double precision)
           FROM kitti_bot.pick_slip
           WHERE status='settled' AND settled_at IS NOT NULL
           ORDER BY settled_at DESC LIMIT 1"#,
    )
    .fetch_optional(pool)
    .await?;
    Ok(value.unwrap_or(0.0))
}

/// Kiválasztás és rögzítés. Idempotens: aznap újrafuttatva a régi sorok törlődnek.
pub async fn generate_day(
    pool: &PgPool,
    date: NaiveDate,
    fresh_hours: i64,
) -> Result<Vec<PickSlip>> {
    let portfolio = portfolio_before(pool).await?;
    let candidates = fetch_candidates(pool, date, fresh_hours, true).await?;
    let last_profit = last_settled_profit(pool).await?;
    let drawdown: f64 = sqlx::query_scalar(
        "SELECT drawdown::double precision FROM kitti_bot.ledger ORDER BY date DESC LIMIT 1",
    )
    .fetch_optional(pool)
    .await?
    .unwrap_or(0.0);
    let config = config_for(portfolio, last_profit, drawdown);
    // mérési biztonsági kapu (Kitti 2026-11-30.2): utolsó 30 nap 1X2,
    // modell Brier > piac Brier → max_slips=1 + Kelly fele; NEM teljes tiltás.
    let (model_brier, market_brier) = last_30d_1x2_brier(pool).await?;
    let brier_trend = brier_trend_1x2(pool).await?;
    let config = crate::math::apply_measurement_safety_gate(config, model_brier, market_brier);
    let (slips, selection) =
        crate::math::select_slips_detailed(&candidates, date, portfolio, config);
    let status = if slips.is_empty() { "no_bet" } else { "ready" };
    let brier_note = if model_brier.is_finite() && market_brier.is_finite() {
        let trend_note = if brier_trend.is_finite() {
            format!(" brier_gap_trend={:+.4}", brier_trend)
        } else {
            String::new()
        };
        format!(
            " model_brier={:.4} market_brier={:.4}{}",
            model_brier, market_brier, trend_note
        )
    } else {
        String::new()
    };
    let core_count = slips.iter().filter(|s| s.kind == "core").count();
    let experiment_count = slips.iter().filter(|s| s.kind == "experiment").count();
    let total_stake: f64 = slips.iter().map(|s| s.stake).sum();
    // 2026-12-21: a `no_bet` napnak is látható oka legyen — a kiesési okok
    // mért darabszámai a decision_notes-ban (a kliens ezt jeleníti meg).
    let best_edge_note = selection
        .best_edge
        .map(|e| format!(" best_edge={:.4}", e))
        .unwrap_or_default();
    let notes = format!(
        "candidates={} portfolio={:.2} last_profit={:.2} drawdown={:.3} stake_mult={:.2} max_slips={} exposure={:.2} experiment={} slips={} core={} exp={} staked={:.2} stake_pct={:.2} rule={}{} pool={} rej_edge={} rej_odds={} rej_market={} rej_non_core={} rej_special={} passed={} combos={}{}",
        candidates.len(),
        portfolio,
        last_profit,
        drawdown,
        config.stake_multiplier,
        config.max_slips,
        config.max_daily_exposure_pct,
        config.experiment,
        slips.len(),
        core_count,
        experiment_count,
        if total_stake.abs() < 0.005 {
            0.0
        } else {
            total_stake
        },
        if portfolio > 0.0 && total_stake.abs() >= 0.005 {
            total_stake / portfolio
        } else {
            0.0
        },
        RULE_VERSION,
        brier_note,
        selection.pool,
        selection.rejected_edge,
        selection.rejected_odds,
        selection.rejected_market,
        selection.rejected_non_core,
        selection.rejected_special,
        selection.eligible,
        selection.combos,
        best_edge_note
    );

    let mut tx = pool.begin().await?;
    sqlx::query(
        r#"INSERT INTO kitti_bot.pick_day (date, status, portfolio_before, notes)
           VALUES ($1, $2, $3, $4)
           ON CONFLICT (date) DO UPDATE SET status=EXCLUDED.status,
             generated_at=now(), portfolio_before=EXCLUDED.portfolio_before, notes=EXCLUDED.notes"#,
    )
    .bind(date)
    .bind(status)
    .bind(portfolio)
    .bind(&notes)
    .execute(&mut *tx)
    .await?;
    // Csak a saját, még nem teljesített sorait cseréljük — a settled múlt nem változik.
    sqlx::query("DELETE FROM kitti_bot.pick_slip WHERE day_date=$1 AND status='open'")
        .bind(date)
        .execute(&mut *tx)
        .await?;

    // 2026-12-21: a fogadás nélküli nap is döntés, ezért tanulság-sort kap.
    // A saját korábbi sorát cseréljük (idempotens újrafuttatás).
    sqlx::query("DELETE FROM kitti_bot.lesson WHERE date=$1 AND scope='döntés'")
        .bind(date)
        .execute(&mut *tx)
        .await?;
    let (finding, next_action) = if slips.is_empty() {
        let summary = format!(
            "no_bet: {} jelölt, 0 szelvény — edge alatt {}, odds-sávon kívül {}, nem core piac {}, tiltott piac {} (átment {}, pool {}, kombináció {})",
            selection.candidates,
            selection.rejected_edge,
            selection.rejected_odds,
            selection.rejected_non_core,
            selection.rejected_market,
            selection.eligible,
            selection.pool,
            selection.combos
        );
        // A kiesés oka akkor is pontos, ha van átmenő láb: ha nincs
        // kombináció, a szűk keresztmetszet a kombinált sáv, nem az edge.
        let (finding, next_action) = if selection.eligible > 0 && selection.combos == 0 {
            (
                format!(
                    "{summary} — a legjobb edge {:.1}%",
                    selection.best_edge.unwrap_or(0.0) * 100.0
                ),
                format!(
                    "{} láb átment az edge/odds kapun, de nem lett belőlük érvényes kombináció (kombinált odds 3.00–5.00, legalább 2 láb). A kombinált sáv felülvizsgálata indokolt — a küszöb csökkentése nem.",
                    selection.eligible
                ),
            )
        } else {
            (
                format!(
                    "{summary} — a legjobb edge {:.1}%",
                    selection.best_edge.unwrap_or(0.0) * 100.0
                ),
                "A jelöltek edge-e a fair piac alatt van: ez helyes no_bet, nem hiba. A modell javítása (új bemenet) a következő lépés, nem a küszöb csökkentése.".to_string(),
            )
        };
        (finding, next_action)
    } else {
        (
            format!(
                "fogadás: {} szelvény, {} láb, tét {:.2} — {} jelöltből, {} kombinációból",
                slips.len(),
                slips.iter().map(|s| s.legs.len()).sum::<usize>(),
                total_stake,
                selection.candidates,
                selection.combos
            ),
            format!(
                "A döntés a {} szabállyal született; a kiesési okok: edge {} db, odds {} db. Az elszámolás után a piaconkénti találati arány külön tanulság-sorba kerül.",
                RULE_VERSION, selection.rejected_edge, selection.rejected_odds
            ),
        )
    };
    sqlx::query(
        r#"INSERT INTO kitti_bot.lesson (id, date, scope, finding, evidence_url, next_action)
           VALUES ($1,$2,'döntés',$3,$4,$5)"#,
    )
    .bind(Uuid::new_v4())
    .bind(date)
    .bind(&finding)
    .bind(format!("/v1/kittibot/day/{date}"))
    .bind(&next_action)
    .execute(&mut *tx)
    .await?;

    for slip in &slips {
        let slip_id = Uuid::new_v4();
        sqlx::query(
            r#"INSERT INTO kitti_bot.pick_slip
               (id, day_date, combined_odds, combined_probability, kelly_raw,
                kelly_fraction, stake, rule_version, status, kind, experiment_reason, theme)
               VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'open',$9,$10,$11)"#,
        )
        .bind(slip_id)
        .bind(date)
        .bind(slip.combined_odds)
        .bind(slip.combined_probability)
        .bind(slip.kelly_raw)
        .bind(slip.kelly_fraction)
        .bind(slip.stake)
        .bind(&slip.rule_version)
        .bind(&slip.kind)
        .bind(&slip.experiment_reason)
        .bind(&slip.theme)
        .execute(&mut *tx)
        .await?;
        for leg in &slip.legs {
            insert_leg(&mut tx, slip_id, leg).await?;
        }
    }
    tx.commit().await?;
    Ok(slips)
}

async fn insert_leg(
    tx: &mut sqlx::Transaction<'_, sqlx::Postgres>,
    slip_id: Uuid,
    leg: &PickLeg,
) -> Result<()> {
    sqlx::query(
        r#"INSERT INTO kitti_bot.pick_leg
           (id, slip_id, match_id, home, away, market, outcome, line, odds,
            model_probability, edge, source_url, observed_at, reason)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)"#,
    )
    .bind(Uuid::new_v4())
    .bind(slip_id)
    .bind(leg.match_id)
    .bind(&leg.home)
    .bind(&leg.away)
    .bind(&leg.market)
    .bind(&leg.outcome)
    .bind(leg.line)
    .bind(leg.odds)
    .bind(leg.model_probability)
    .bind(leg.edge)
    .bind(&leg.source_url)
    .bind(leg.observed_at)
    .bind(&leg.reason)
    .execute(&mut **tx)
    .await?;
    Ok(())
}

#[derive(sqlx::FromRow)]
struct OpenLegRow {
    slip_id: Uuid,
    leg_id: Uuid,
    match_id: Uuid,
    home: String,
    away: String,
    market: String,
    outcome: String,
    line: f64,
    odds: f64,
    model_probability: f64,
    edge: f64,
    source_url: String,
    observed_at: DateTime<Utc>,
    reason: String,
    combined_odds: f64,
    combined_probability: f64,
    kelly_raw: f64,
    kelly_fraction: f64,
    stake: f64,
    rule_version: String,
    home_ft: Option<i16>,
    away_ft: Option<i16>,
    home_et: Option<i16>,
    away_et: Option<i16>,
    status: String,
    kind: String,
    experiment_reason: String,
    theme: String,
}

/// Lezárás: minden láb eredménye a `core.match_result`-ből; egy hibás láb → 0.
pub async fn settle_day(pool: &PgPool, date: NaiveDate) -> Result<usize> {
    let rows = sqlx::query_as::<_, OpenLegRow>(
        r#"SELECT s.id AS slip_id, l.id AS leg_id, l.match_id, l.home, l.away,
                  l.market, l.outcome, l.line, l.odds, l.model_probability,
                  l.edge, l.source_url, l.observed_at, l.reason,
                  s.combined_odds, s.combined_probability, s.kelly_raw,
                  s.kelly_fraction, s.stake::double precision, s.rule_version,
                  s.kind, s.experiment_reason, s.theme,
                  r.home_ft, r.away_ft, r.home_et, r.away_et, m.status
           FROM kitti_bot.pick_slip s
           JOIN kitti_bot.pick_leg l ON l.slip_id = s.id
           JOIN core.match m ON m.id = l.match_id
           LEFT JOIN core.match_result r ON r.match_id = l.match_id
           WHERE s.day_date = $1 AND s.status = 'open'
           ORDER BY s.id, l.id"#,
    )
    .bind(date)
    .fetch_all(pool)
    .await?;
    // Nincs újonnan lezárható szelvény. Egy korábban részlegesen zárt nap
    // ledgerét ekkor is újra kell könyvelni (2026-12-01: 3 zárt szelvény,
    // de a ledger csak 1 tétet tartalmazott). Ez az út NEM ír pick_slip-et
    // és NEM töröl lesson-t — csak a ledger összegét korrigálja.
    if rows.is_empty() {
        let (n, stake, payout): (i64, f64, f64) = sqlx::query_as(
            r#"SELECT count(*)::bigint,
                      COALESCE(sum(stake),0)::double precision,
                      COALESCE(sum(payout),0)::double precision
               FROM kitti_bot.pick_slip
               WHERE day_date=$1 AND status='settled'"#,
        )
        .bind(date)
        .fetch_one(pool)
        .await?;
        if n == 0 {
            return Ok(0);
        }
        let day_status: Option<String> =
            sqlx::query_scalar("SELECT status FROM kitti_bot.pick_day WHERE date=$1")
                .bind(date)
                .fetch_optional(pool)
                .await?;
        if day_status.as_deref() != Some("settled") {
            return Ok(0);
        }
        let opening: f64 = sqlx::query_scalar(
            r#"SELECT COALESCE(
                 (SELECT closing FROM kitti_bot.ledger WHERE date < $1 ORDER BY date DESC LIMIT 1),
                 (SELECT portfolio_before FROM kitti_bot.pick_day WHERE date=$1), 5000)::double precision"#,
        )
        .bind(date)
        .fetch_one(pool)
        .await?;
        let closing = opening - stake + payout;
        let peak: f64 = sqlx::query_scalar(
            "SELECT COALESCE(max(closing),0)::double precision FROM kitti_bot.ledger",
        )
        .fetch_one(pool)
        .await?;
        let peak = peak.max(opening);
        let drawdown = ((peak - closing) / peak).max(0.0);
        let rule: String = sqlx::query_scalar(
            "SELECT rule_version FROM kitti_bot.pick_slip WHERE day_date=$1 AND status='settled' ORDER BY settled_at DESC LIMIT 1",
        )
        .bind(date)
        .fetch_one(pool)
        .await?;
        sqlx::query(
            r#"INSERT INTO kitti_bot.ledger
               (id,date,opening,stake_total,payout_total,closing,drawdown,rule_version)
               VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
               ON CONFLICT (date) DO UPDATE SET opening=EXCLUDED.opening,
                 stake_total=EXCLUDED.stake_total, payout_total=EXCLUDED.payout_total,
                 closing=EXCLUDED.closing, drawdown=EXCLUDED.drawdown"#,
        )
        .bind(Uuid::new_v4())
        .bind(date)
        .bind(opening)
        .bind(stake)
        .bind(payout)
        .bind(closing)
        .bind(drawdown)
        .bind(rule)
        .execute(pool)
        .await?;
        return Ok(0);
    }

    let mut by_slip: std::collections::BTreeMap<Uuid, Vec<&OpenLegRow>> =
        std::collections::BTreeMap::new();
    for row in &rows {
        by_slip.entry(row.slip_id).or_default().push(row);
    }
    let opening = portfolio_before(pool).await?;
    let mut stake_total = 0.0;
    let mut payout_total = 0.0;
    let mut settled_count = 0usize;

    // Részleges lezárás (2026-12-01): egy nap több szelvénye külön időpontban
    // zárulhat. A ledgernek a NAP ÖSSZES zárt szelvényét kell könyvelnie, nem
    // csak azokat, amik ezen a futáson lettek lezárva — különben a később
    // zárt láb tétje eltűnik a napi P/L-ből (4. tétel, mérés 2026-12-03).
    let (prev_stake, prev_payout): (f64, f64) = sqlx::query_as(
        r#"SELECT COALESCE(sum(stake),0)::double precision,
                  COALESCE(sum(payout),0)::double precision
           FROM kitti_bot.pick_slip
           WHERE day_date=$1 AND status='settled'
             AND NOT (id = ANY($2))"#,
    )
    .bind(date)
    .bind(by_slip.keys().copied().collect::<Vec<_>>())
    .fetch_one(pool)
    .await?;
    stake_total += prev_stake;
    payout_total += prev_payout;

    let mut tx = pool.begin().await?;
    for (slip_id, legs) in by_slip {
        // Nincs még végeredmény és nem törölt meccs: maradjon nyitott.
        // A törölt/elhalasztott meccs void láb, 1.00 odds — nem vesztes.
        if legs.iter().any(|r| {
            (r.home_ft.is_none() || r.away_ft.is_none())
                && !matches!(r.status.as_str(), "canceled" | "postponed" | "abandoned")
        }) {
            continue;
        }
        settled_count += 1;
        let mut slip = PickSlip {
            date,
            legs: Vec::new(),
            combined_odds: legs[0].combined_odds,
            combined_probability: legs[0].combined_probability,
            kelly_raw: legs[0].kelly_raw,
            kelly_fraction: legs[0].kelly_fraction,
            stake: legs[0].stake,
            rule_version: legs[0].rule_version.clone(),
            kind: legs[0].kind.clone(),
            experiment_reason: legs[0].experiment_reason.clone(),
            theme: legs[0].theme.clone(),
        };
        let results: Vec<MatchResultView> = legs
            .iter()
            .map(|r| MatchResultView {
                home_ft: r.home_ft,
                away_ft: r.away_ft,
                home_et: r.home_et,
                away_et: r.away_et,
                status: match r.status.as_str() {
                    "canceled" => Some("canceled"),
                    "postponed" => Some("postponed"),
                    "abandoned" => Some("abandoned"),
                    _ => None,
                },
            })
            .collect();
        for row in &legs {
            slip.legs.push(PickLeg {
                match_id: row.match_id,
                home: row.home.clone(),
                away: row.away.clone(),
                market: row.market.clone(),
                outcome: row.outcome.clone(),
                line: row.line,
                odds: row.odds,
                model_probability: row.model_probability,
                edge: row.edge,
                source_url: row.source_url.clone(),
                observed_at: row.observed_at,
                reason: row.reason.clone(),
            });
        }
        let settled = settlement_legs(&slip, &results);
        let effective = effective_odds(&slip, &settled);
        let payout = slip_payout(&slip, &settled);
        stake_total += slip.stake;
        payout_total += payout;
        for (row, s) in legs.iter().zip(settled.iter()) {
            sqlx::query(
                r#"INSERT INTO kitti_bot.settlement_leg (leg_id, correct, result_kind, explanation)
                   VALUES ($1,$2,$3,$4) ON CONFLICT (leg_id) DO UPDATE SET
                     correct=EXCLUDED.correct, result_kind=EXCLUDED.result_kind,
                     explanation=EXCLUDED.explanation, settled_at=now()"#,
            )
            .bind(row.leg_id)
            .bind(s.correct)
            .bind(&s.result_kind)
            .bind(&s.explanation)
            .execute(&mut *tx)
            .await?;
        }
        sqlx::query(
            r#"UPDATE kitti_bot.pick_slip SET status='settled', payout=$2,
                   effective_odds=$3, settled_at=now()
               WHERE id=$1"#,
        )
        .bind(slip_id)
        .bind(payout)
        .bind(effective)
        .execute(&mut *tx)
        .await?;
    }

    // A ledger könyvelése akkor is megy, ha ezen a futáson nem zártunk új
    // szelvényt (2026-12-01: a később zárt láb miatt a ledger 324.97-tel
    // könyvelt 974.91 helyett). Csak a ténylegesen zárt napot írjuk felül.
    if settled_count == 0 && stake_total + payout_total == 0.0 {
        tx.commit().await?;
        return Ok(0);
    }

    sqlx::query("UPDATE kitti_bot.pick_day SET status='settled' WHERE date=$1")
        .bind(date)
        .execute(&mut *tx)
        .await?;
    let closing = opening - stake_total + payout_total;
    let peak: Option<f64> =
        sqlx::query_scalar("SELECT max(closing)::double precision FROM kitti_bot.ledger")
            .fetch_one(&mut *tx)
            .await?;
    let peak = peak.unwrap_or(opening).max(opening);
    let drawdown = ((peak - closing) / peak).max(0.0);
    sqlx::query(
        r#"INSERT INTO kitti_bot.ledger
           (id, date, opening, stake_total, payout_total, closing, drawdown, rule_version)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
           ON CONFLICT (date) DO UPDATE SET opening=EXCLUDED.opening,
             stake_total=EXCLUDED.stake_total, payout_total=EXCLUDED.payout_total,
             closing=EXCLUDED.closing, drawdown=EXCLUDED.drawdown"#,
    )
    .bind(Uuid::new_v4())
    .bind(date)
    .bind(opening)
    .bind(stake_total)
    .bind(payout_total)
    .bind(closing)
    .bind(drawdown)
    .bind(RULE_VERSION)
    .execute(&mut *tx)
    .await?;
    // 2026-12-21: a tanulság a láb-szintű szöveg helyett piaconkénti
    // ÖSSZESÍTÉS a lezárt lábakból (30 nap): darabszám, találati arány,
    // átlag edge és átlag odds. A döntés-sort (scope='döntés') nem töröljük.
    if settled_count > 0 {
        sqlx::query("DELETE FROM kitti_bot.lesson WHERE date=$1 AND scope <> 'döntés'")
            .bind(date)
            .execute(&mut *tx)
            .await?;
        let market_rows: Vec<(String, i64, i64, f64, f64)> = sqlx::query_as(
            r#"SELECT l.market,
                      count(*)::bigint AS n,
                      count(*) FILTER (WHERE s.correct)::bigint AS hit,
                      COALESCE(avg(l.edge),0)::double precision AS avg_edge,
                      COALESCE(avg(l.odds),0)::double precision AS avg_odds
                 FROM kitti_bot.settlement_leg s
                 JOIN kitti_bot.pick_leg l ON l.id = s.leg_id
                 JOIN kitti_bot.pick_slip p ON p.id = l.slip_id
                WHERE s.result_kind = 'graded'
                  AND p.day_date BETWEEN $1 - 29 AND $1
                GROUP BY l.market
                ORDER BY count(*) DESC"#,
        )
        .bind(date)
        .fetch_all(&mut *tx)
        .await?;
        for (market, n, hit, avg_edge, avg_odds) in market_rows {
            if n == 0 {
                continue;
            }
            let hit_rate = hit as f64 / n as f64;
            // A fedezeti pont a befogadott átlag-oddsból: 1/odds.
            let break_even = if avg_odds > 1.0 { 1.0 / avg_odds } else { 0.0 };
            let finding = format!(
                "{}: {} láb, {} talált ({:.0}%), átlag edge {:.1}%, átlag odds {:.2} — 30 napos összesítés",
                market,
                n,
                hit,
                hit_rate * 100.0,
                avg_edge * 100.0,
                avg_odds
            );
            let next_action = if break_even > 0.0 && hit_rate < break_even {
                format!(
                    "{}: a találati arány a fedezeti pont ({:.0}%) alatt van — ezen a piacon ne nyiss core lábat, amíg a modell mérése nem javul; a kísérleti láb maradhat fél Kelly-vel.",
                    market,
                    break_even * 100.0
                )
            } else {
                format!(
                    "{}: a találati arány a fedezeti pont felett van ({:.0}%); tartsd a szabályt, de figyeld a mintát ({} láb).",
                    market,
                    break_even * 100.0,
                    n
                )
            };
            sqlx::query(
                r#"INSERT INTO kitti_bot.lesson (id, date, scope, finding, evidence_url, next_action)
                   VALUES ($1,$2,$3,$4,$5,$6)"#,
            )
            .bind(Uuid::new_v4())
            .bind(date)
            .bind(&market)
            .bind(&finding)
            .bind(format!("/v1/kittibot/day/{date}"))
            .bind(&next_action)
            .execute(&mut *tx)
            .await?;
        }
    }
    tx.commit().await?;
    Ok(settled_count)
}

#[derive(sqlx::FromRow)]
struct DayRow {
    status: String,
    portfolio_before: f64,
    notes: String,
}
#[derive(sqlx::FromRow)]
struct LedgerDbRow {
    date: NaiveDate,
    opening: f64,
    stake_total: f64,
    payout_total: f64,
    closing: f64,
    drawdown: f64,
}
#[derive(sqlx::FromRow)]
struct LessonDbRow {
    date: NaiveDate,
    scope: String,
    finding: String,
    evidence_url: String,
    next_action: String,
}
#[derive(sqlx::FromRow)]
struct SlipDbRow {
    id: Uuid,
    combined_odds: f64,
    combined_probability: f64,
    kelly_raw: f64,
    kelly_fraction: f64,
    stake: f64,
    rule_version: String,
    kind: String,
    experiment_reason: String,
    theme: String,
    status: String,
    payout: Option<f64>,
    effective_odds: Option<f64>,
    settled_at: Option<DateTime<Utc>>,
}
#[derive(sqlx::FromRow)]
struct LegDbRow {
    match_id: Uuid,
    home: String,
    away: String,
    market: String,
    outcome: String,
    line: f64,
    odds: f64,
    model_probability: f64,
    edge: f64,
    source_url: String,
    observed_at: DateTime<Utc>,
    reason: String,
    correct: Option<bool>,
    result_kind: Option<String>,
    explanation: Option<String>,
}

pub async fn fetch_day(pool: &PgPool, date: NaiveDate) -> Result<Option<BotDay>> {
    let day: Option<DayRow> = sqlx::query_as::<_, DayRow>(
        "SELECT status, portfolio_before::double precision, notes FROM kitti_bot.pick_day WHERE date=$1",
    )
    .bind(date)
    .fetch_optional(pool)
    .await?;
    let Some(day) = day else { return Ok(None) };
    let slip_rows = sqlx::query_as::<_, SlipDbRow>(
        "SELECT id, combined_odds, combined_probability, kelly_raw, kelly_fraction,
                stake::double precision AS stake,
                rule_version, kind, experiment_reason, theme, status, payout::double precision,
                effective_odds, settled_at
         FROM kitti_bot.pick_slip WHERE day_date=$1 ORDER BY id",
    )
    .bind(date)
    .fetch_all(pool)
    .await?;
    let mut slips = Vec::new();
    for s in slip_rows {
        let legs = sqlx::query_as::<_, LegDbRow>(
            r#"SELECT l.match_id, l.home, l.away, l.market, l.outcome, l.line, l.odds,
                      l.model_probability, l.edge, l.source_url, l.observed_at, l.reason,
                      t.correct, t.result_kind, t.explanation
               FROM kitti_bot.pick_leg l
               LEFT JOIN kitti_bot.settlement_leg t ON t.leg_id = l.id
               WHERE l.slip_id=$1 ORDER BY l.id"#,
        )
        .bind(s.id)
        .fetch_all(pool)
        .await?;
        let pick_legs: Vec<PickLeg> = legs
            .iter()
            .map(|l| PickLeg {
                match_id: l.match_id,
                home: l.home.clone(),
                away: l.away.clone(),
                market: l.market.clone(),
                outcome: l.outcome.clone(),
                line: l.line,
                odds: l.odds,
                model_probability: l.model_probability,
                edge: l.edge,
                source_url: l.source_url.clone(),
                observed_at: l.observed_at,
                reason: l.reason.clone(),
            })
            .collect();
        let settled_legs: Vec<crate::model::SettlementLeg> = legs
            .iter()
            .filter_map(|l| {
                Some(crate::model::SettlementLeg {
                    match_id: l.match_id,
                    market: l.market.clone(),
                    outcome: l.outcome.clone(),
                    correct: l.correct?,
                    result_kind: l.result_kind.clone().unwrap_or_else(|| "graded".into()),
                    explanation: l.explanation.clone().unwrap_or_default(),
                })
            })
            .collect();
        slips.push(SlipWithSettlement {
            slip_id: s.id,
            slip: PickSlip {
                date,
                legs: pick_legs,
                combined_odds: s.combined_odds,
                combined_probability: s.combined_probability,
                kelly_raw: s.kelly_raw,
                kelly_fraction: s.kelly_fraction,
                stake: s.stake,
                rule_version: s.rule_version,
                kind: s.kind,
                experiment_reason: s.experiment_reason,
                theme: s.theme,
            },
            status: s.status,
            payout: s.payout.unwrap_or(0.0),
            effective_odds: s.effective_odds,
            settled_at: s.settled_at,
            legs: settled_legs,
        });
    }
    let ledger: Vec<LedgerRow> = sqlx::query_as::<_, LedgerDbRow>(
        "SELECT date, opening::double precision, stake_total::double precision,
                payout_total::double precision, closing::double precision, drawdown::double precision
         FROM kitti_bot.ledger ORDER BY date DESC LIMIT 30",
    )
    .fetch_all(pool)
    .await?
    .into_iter()
    .map(|r| LedgerRow {
        date: r.date,
        opening: r.opening,
        stake_total: r.stake_total,
        payout_total: r.payout_total,
        closing: r.closing,
        drawdown: r.drawdown,
    })
    .collect();
    let lessons = sqlx::query_as::<_, LessonDbRow>(
        "SELECT date, scope, finding, evidence_url, next_action FROM kitti_bot.lesson
         WHERE date=$1 ORDER BY id",
    )
    .bind(date)
    .fetch_all(pool)
    .await?
    .into_iter()
    .map(|r| Lesson {
        date: r.date,
        scope: r.scope,
        finding: r.finding,
        evidence_url: r.evidence_url,
        next_action: r.next_action,
    })
    .collect();
    let day_profit: f64 = slips
        .iter()
        .filter(|s| s.status == "settled")
        .map(|s| s.payout - s.slip.stake)
        .sum();
    let portfolio = ledger
        .first()
        .map(|r| r.closing)
        .unwrap_or(day.portfolio_before);
    let drawdown = ledger.first().map(|r| r.drawdown).unwrap_or(0.0);
    let rule_version = slips
        .first()
        .map(|s| s.slip.rule_version.clone())
        .unwrap_or_else(|| crate::math::RULE_VERSION.to_string());
    Ok(Some(BotDay {
        date,
        status: day.status,
        decision_notes: day.notes,
        portfolio,
        day_profit,
        drawdown,
        rule_version,
        slips,
        ledger,
        lessons,
    }))
}

/// Szabály-replay: a múlt napi döntéseket a JELENLEGI szabállyal újraszámolja,
/// és összehasonlítja a rögzített szelvényekkel. Csak olvasó SQL.
pub async fn replay(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
) -> Result<Vec<crate::model::ReplayRow>> {
    use crate::math::{settlement_legs, slip_payout};
    let mut out = Vec::new();
    let mut day = from;
    while day <= to {
        let candidates = fetch_candidates(pool, day, 87600, false).await?;
        let portfolio: f64 = sqlx::query_scalar(
            "SELECT portfolio_before::double precision FROM kitti_bot.pick_day WHERE date=$1",
        )
        .bind(day)
        .fetch_optional(pool)
        .await?
        .unwrap_or(START_PORTFOLIO);
        // 2026-12-15: a replay korábban `config_for(portfolio, 0, 0)`-t hívott,
        // ezért a mért drawdown- és előző-napi-profit alapú csökkentés sosem
        // lépett be, és a szabály-összehasonlítás a könnyebb ágat mérte.
        // A ledgerből olvassuk a valós előző napi záró egyenleget és a
        // húzódást (csak olvasó SQL), az elején START-hoz viszonyítva.
        let prev_closing: Option<f64> = sqlx::query_scalar(
            "SELECT closing::double precision FROM kitti_bot.ledger
              WHERE date < $1 ORDER BY date DESC LIMIT 1",
        )
        .bind(day)
        .fetch_optional(pool)
        .await?;
        let last_profit = prev_closing.map(|c| c - portfolio).unwrap_or(0.0);
        let drawdown: f64 = sqlx::query_scalar(
            "SELECT COALESCE(drawdown, 0)::double precision FROM kitti_bot.ledger
              WHERE date < $1 ORDER BY date DESC LIMIT 1",
        )
        .bind(day)
        .fetch_optional(pool)
        .await?
        .unwrap_or(0.0);
        let slips = select_slips(
            &candidates,
            day,
            portfolio,
            config_for(portfolio, last_profit, drawdown),
        );

        let stored: Vec<(f64, Option<f64>)> = sqlx::query_as(
            "SELECT stake::double precision, payout::double precision FROM kitti_bot.pick_slip WHERE day_date=$1",
        )
        .bind(day)
        .fetch_all(pool)
        .await?;
        let stored_payout: f64 = stored.iter().map(|(_, p)| p.unwrap_or(0.0)).sum();

        let mut replay_payout = 0.0;
        for slip in &slips {
            let mut results = Vec::new();
            for leg in &slip.legs {
                let row: (Option<i16>, Option<i16>, Option<i16>, Option<i16>, String) =
                    sqlx::query_as(
                        "SELECT r.home_ft, r.away_ft, r.home_et, r.away_et, m.status
                         FROM core.match m LEFT JOIN core.match_result r ON r.match_id=m.id
                         WHERE m.id=$1",
                    )
                    .bind(leg.match_id)
                    .fetch_one(pool)
                    .await?;
                results.push(MatchResultView {
                    home_ft: row.0,
                    away_ft: row.1,
                    home_et: row.2,
                    away_et: row.3,
                    status: match row.4.as_str() {
                        "canceled" => Some("canceled"),
                        "postponed" => Some("postponed"),
                        "abandoned" => Some("abandoned"),
                        _ => None,
                    },
                });
            }
            let settled = settlement_legs(slip, &results);
            replay_payout += slip_payout(slip, &settled);
        }
        let note = format!(
            "portfolio={:.2} stored={} replay={} stored_odds={:?} replay_odds={:?}",
            portfolio,
            stored.len(),
            slips.len(),
            stored.iter().map(|(s, _)| *s).collect::<Vec<_>>(),
            slips.iter().map(|s| s.combined_odds).collect::<Vec<_>>()
        );
        out.push(crate::model::ReplayRow {
            date: day,
            stored_slips: stored.len(),
            replay_slips: slips.len(),
            stored_payout,
            replay_payout,
            note,
        });
        day += chrono::Duration::days(1);
    }
    Ok(out)
}

/// Téma-szintű eredmények egy dátomtartományban (a hosszú távú tanuláshoz).
#[derive(sqlx::FromRow)]
struct ThemeStatRow {
    theme: String,
    slips: i64,
    open_slips: i64,
    wins: i64,
    staked: f64,
    payout: f64,
}

pub async fn fetch_stats(pool: &PgPool, from: NaiveDate, to: NaiveDate) -> Result<Vec<ThemeStat>> {
    let rows = sqlx::query_as::<_, ThemeStatRow>(
        r#"SELECT theme,
                  count(*) FILTER (WHERE status='settled')::bigint AS slips,
                  count(*) FILTER (WHERE status='open')::bigint AS open_slips,
                  count(*) FILTER (WHERE status='settled' AND payout > stake)::bigint AS wins,
                  coalesce(sum(stake::double precision) FILTER (WHERE status='settled'),0)::double precision AS staked,
                  coalesce(sum(payout::double precision) FILTER (WHERE status='settled'),0)::double precision AS payout
           FROM kitti_bot.pick_slip
           WHERE day_date BETWEEN $1 AND $2
           GROUP BY theme ORDER BY theme"#,
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await?;
    Ok(rows
        .into_iter()
        .map(|r| ThemeStat {
            theme: r.theme,
            slips: r.slips,
            open_slips: r.open_slips,
            wins: r.wins,
            staked: r.staked,
            payout: r.payout,
            profit: r.payout - r.staked,
        })
        .collect())
}

/// Két téma együttes előfordulási napjai (Venn-widgethez).
#[derive(sqlx::FromRow)]
struct ThemeOverlapRow {
    first: String,
    second: String,
    days: i64,
}

pub async fn fetch_theme_overlap(
    pool: &PgPool,
    from: NaiveDate,
    to: NaiveDate,
) -> Result<Vec<crate::model::ThemeOverlap>> {
    let rows = sqlx::query_as::<_, ThemeOverlapRow>(
        r#"WITH day_themes AS (
                SELECT day_date, array_agg(DISTINCT theme) AS themes
                FROM kitti_bot.pick_slip
                WHERE day_date BETWEEN $1 AND $2
                GROUP BY day_date
            )
            SELECT a AS first, b AS second, count(*)::bigint AS days
            FROM day_themes, unnest(themes) a, unnest(themes) b
            WHERE a < b
            GROUP BY a, b ORDER BY days DESC, a, b"#,
    )
    .bind(from)
    .bind(to)
    .fetch_all(pool)
    .await?;
    Ok(rows
        .into_iter()
        .map(|r| crate::model::ThemeOverlap {
            first: r.first,
            second: r.second,
            days: r.days,
        })
        .collect())
}

/// A beállítások a kliens felé: a scope rögzített alapértékei.
pub fn rules() -> serde_json::Value {
    serde_json::json!({
        "rule_version": RULE_VERSION,
        "min_stake": MIN_STAKE,
        "max_stake_pct": crate::math::MAX_STAKE_PCT,
        "kelly_fraction": KELLY_FRACTION,
        "min_combined_odds": crate::math::MIN_COMBINED_ODDS,
        "max_combined_odds": crate::math::MAX_COMBINED_ODDS,
        "start_portfolio": START_PORTFOLIO,
    })
}
