use chrono::{NaiveDate, TimeZone, Utc};
use football_storage::repositories::competition::{
    fetch_competition_detail, fetch_competition_players, fetch_competition_standings,
    fetch_competition_teams, fetch_competitions,
};
use football_storage::repositories::day::{DayFilter, fetch_day};
use football_storage::test_support::test_pool;
use sqlx::PgPool;
use uuid::Uuid;

struct Seed {
    competition_id: Uuid,
}

async fn seed(pool: &PgPool) -> Seed {
    let country_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Hungary')")
        .bind(country_id)
        .execute(pool)
        .await
        .unwrap();
    let competition_entity = Uuid::now_v7();
    let competition_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','NB I')",
    )
    .bind(competition_entity)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority)
         VALUES ($1,$2,$3,'NB I',1,8)",
    )
    .bind(competition_id)
    .bind(competition_entity)
    .bind(country_id)
    .execute(pool)
    .await
    .unwrap();
    let season_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'2026/27')")
        .bind(season_id)
        .bind(competition_id)
        .execute(pool)
        .await
        .unwrap();

    let mut team_ids = Vec::new();
    for (name, code) in [("Újpest", "ujpest"), ("Győr", "gyor"), ("Vasas", "vasas")] {
        let entity = Uuid::now_v7();
        sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
            .bind(entity)
            .bind(name)
            .execute(pool)
            .await
            .unwrap();
        sqlx::query(
            "INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch)
             VALUES ($1,$1,$2,$3,'male','senior','senior')",
        )
        .bind(entity)
        .bind(country_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
        let _ = code;
        team_ids.push(entity);
    }

    let seed_match = |home: Uuid,
                      away: Uuid,
                      kickoff: chrono::DateTime<Utc>,
                      state: &'static str,
                      score: Option<(i16, i16)>| {
        let pool = pool.clone();
        async move {
            let id = Uuid::now_v7();
            sqlx::query(
                "INSERT INTO core.match
                 (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                  kickoff_at, competition_timezone, status)
                 VALUES ($1,$2,$3,'1',$4,$5,$6,'Europe/Budapest','finished')",
            )
            .bind(id)
            .bind(competition_id)
            .bind(season_id)
            .bind(home)
            .bind(away)
            .bind(kickoff)
            .execute(&pool)
            .await
            .unwrap();
            sqlx::query(
                "INSERT INTO ops.publish_gate
                 (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
                 VALUES ($1,$2,$3,$4,'verification-1.1','[]',now())",
            )
            .bind(Uuid::now_v7())
            .bind(id)
            .bind((kickoff + chrono::Duration::hours(2)).date_naive())
            .bind(state)
            .execute(&pool)
            .await
            .unwrap();
            if let Some((h, a)) = score {
                sqlx::query(
                    "INSERT INTO core.match_result
                     (match_id, home_ft, away_ft, home_ht, away_ht)
                     VALUES ($1,$2,$3,0,0)",
                )
                .bind(id)
                .bind(h)
                .bind(a)
                .execute(&pool)
                .await
                .unwrap();
            }
            id
        }
    };

    // 2026-11-09: Újpest–Győr 2:1, Vasas–Újpest 1:1 (verified)
    seed_match(
        team_ids[0],
        team_ids[1],
        Utc.with_ymd_and_hms(2026, 11, 9, 16, 0, 0).unwrap(),
        "verified_publish",
        Some((2, 1)),
    )
    .await;
    seed_match(
        team_ids[2],
        team_ids[0],
        Utc.with_ymd_and_hms(2026, 11, 9, 18, 0, 0).unwrap(),
        "verified_publish",
        Some((1, 1)),
    )
    .await;
    // Provisional: a napi feed megjeleníti (S42).
    seed_match(
        team_ids[1],
        team_ids[2],
        Utc.with_ymd_and_hms(2026, 11, 9, 20, 0, 0).unwrap(),
        "provisional_publish",
        Some((0, 0)),
    )
    .await;

    Seed { competition_id }
}

#[tokio::test]
async fn competition_list_counts_gated_matches() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let date = NaiveDate::from_ymd_opt(2026, 11, 9).unwrap();
    let rows = fetch_competitions(&pool, date, "Europe/Budapest")
        .await
        .unwrap();
    assert_eq!(rows.len(), 1);
    assert_eq!(rows[0].competition_id, seed.competition_id);
    assert_eq!(rows[0].matches, 2, "csak a verified meccsek");
    assert_eq!(rows[0].finished, 2);
}

#[tokio::test]
async fn competition_detail_aggregates_and_teams() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let date = NaiveDate::from_ymd_opt(2026, 11, 9).unwrap();
    let detail = fetch_competition_detail(&pool, seed.competition_id, date, "Europe/Budapest", 7)
        .await
        .unwrap()
        .expect("verseny");
    assert_eq!(detail.matches, 2);
    assert_eq!(detail.goals, 5, "2:1 + 1:1");
    assert_eq!(detail.btts_matches, 2);
    assert_eq!(detail.home_wins, 1);
    assert_eq!(detail.draws, 1);
    assert_eq!(detail.away_wins, 0);
    assert_eq!(detail.season_label.as_deref(), Some("2026/27"));

    let teams = fetch_competition_teams(&pool, seed.competition_id, date, "Europe/Budapest", 7)
        .await
        .unwrap();
    assert_eq!(teams.len(), 3);
    let ujpest = teams.iter().find(|t| t.name == "Újpest").unwrap();
    assert_eq!(
        (ujpest.played, ujpest.wins, ujpest.draws, ujpest.losses),
        (2, 1, 1, 0)
    );
    assert_eq!((ujpest.goals_for, ujpest.goals_against), (3, 2));
    // Rendezés: legtöbb győzelem elöl (Újpest), majd gólkülönbség.
    assert_eq!(teams[0].name, "Újpest");
}

#[tokio::test]
async fn standings_are_computed_from_played_matches() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let rows = fetch_competition_standings(&pool, seed.competition_id)
        .await
        .unwrap();
    assert_eq!(rows.len(), 3);
    // Újpest 2 meccs: győzelem (2:1) + döntetlen (1:1) = 4 pont;
    // Vasas 2 döntetlen (1:1, 0:0) = 2 pont; Győr vereség + döntetlen = 1 pont.
    assert_eq!(rows[0].name, "Újpest");
    assert_eq!((rows[0].played, rows[0].wins, rows[0].draws), (2, 1, 1));
    assert_eq!((rows[0].goals_for, rows[0].goals_against), (3, 2));
    assert_eq!(rows[0].points, 4);
    assert_eq!(rows[0].position, 1);
    assert_eq!(rows[1].name, "Vasas");
    assert_eq!(rows[1].points, 2);
    assert_eq!(rows[2].name, "Győr");
    assert_eq!(rows[2].points, 1);
    assert_eq!(rows[2].goal_diff, -1);
}

/// A pontlevonás a nettó pontszámba számít és átrendezi a tabellát, de a
/// played/wins/draws/losses mezőket nem módosítja; több indok összeadódik.
#[tokio::test]
async fn standings_apply_point_deductions_and_reorder() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let season_id: Uuid =
        sqlx::query_scalar("SELECT id FROM core.season WHERE competition_id = $1 LIMIT 1")
            .bind(seed.competition_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    let ujpest_id: Uuid = sqlx::query_scalar("SELECT id FROM core.team WHERE name = 'Újpest'")
        .fetch_one(&pool)
        .await
        .unwrap();
    for (points, reason) in [(3, "első indok"), (1, "második indok")] {
        sqlx::query(
            "INSERT INTO core.point_deduction (id, season_id, team_id, points, reason, source_url)
             VALUES ($1,$2,$3,$4,$5,'https://example.test')",
        )
        .bind(Uuid::now_v7())
        .bind(season_id)
        .bind(ujpest_id)
        .bind(points)
        .bind(reason)
        .execute(&pool)
        .await
        .unwrap();
    }
    let rows = fetch_competition_standings(&pool, seed.competition_id)
        .await
        .unwrap();
    // Eredeti: Újpest 4, Vasas 2, Győr 1. Levonás után: Vasas 2, Győr 1, Újpest 0.
    assert_eq!(rows[0].name, "Vasas");
    assert_eq!(rows[0].points, 2);
    assert_eq!(rows[0].points_deduction, 0);
    assert_eq!(rows[1].name, "Győr");
    assert_eq!(rows[1].points, 1);
    let ujpest = rows.iter().find(|r| r.name == "Újpest").unwrap();
    assert_eq!(ujpest.points, 0);
    assert_eq!(ujpest.points_deduction, 4);
    assert_eq!((ujpest.played, ujpest.wins, ujpest.draws), (2, 1, 1));
    assert_eq!(ujpest.position, 3);
}

/// A forduló-címke nélküli lezárt szezonmeccsek is beleszámítanak a tabellába
/// (v1-importált soroknál előfordul, hogy a round_label hiányzik).
#[tokio::test]
async fn standings_include_finished_matches_without_round_label() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let team_ids: Vec<Uuid> = sqlx::query_scalar(
        "SELECT t.id FROM core.team t JOIN core.competition c ON c.country_id = t.country_id
          WHERE c.id = $1 ORDER BY t.name LIMIT 2",
    )
    .bind(seed.competition_id)
    .fetch_all(&pool)
    .await
    .unwrap();
    let season_id: Uuid =
        sqlx::query_scalar("SELECT id FROM core.season WHERE competition_id = $1 LIMIT 1")
            .bind(seed.competition_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    let match_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, round_label, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,NULL,$4,$5,$6,'Europe/Budapest','finished')",
    )
    .bind(match_id)
    .bind(seed.competition_id)
    .bind(season_id)
    .bind(team_ids[0])
    .bind(team_ids[1])
    .bind(Utc.with_ymd_and_hms(2026, 11, 10, 18, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.match_result (match_id, home_ft, away_ft, home_ht, away_ht)
         VALUES ($1, 3, 0, 1, 0)",
    )
    .bind(match_id)
    .execute(&pool)
    .await
    .unwrap();

    let rows = fetch_competition_standings(&pool, seed.competition_id)
        .await
        .unwrap();
    let total_played: i64 = rows.iter().map(|r| r.played).sum();
    // A seed 3 meccse (6 csapat-szereplés) + az új, címke nélküli meccs (2).
    assert_eq!(
        total_played, 8,
        "a címke nélküli lezárt meccs is beleszámít"
    );
}

/// A szezon sorsolásában szereplő, de még 0 lejátszott meccses csapat is
/// bekerül a tabellába (0 ponttal), és a leállított (canceled) meccs
/// eredménye akkor sem számít, ha van eredmény-sora.
#[tokio::test]
async fn standings_include_zero_played_teams_and_ignore_canceled_results() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let country_id: Uuid =
        sqlx::query_scalar("SELECT country_id FROM core.competition WHERE id=$1")
            .bind(seed.competition_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    let season_id: Uuid =
        sqlx::query_scalar("SELECT id FROM core.season WHERE competition_id=$1 LIMIT 1")
            .bind(seed.competition_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    let team_ids: Vec<Uuid> =
        sqlx::query_scalar("SELECT t.id FROM core.team t WHERE t.country_id=$1 ORDER BY t.name")
            .bind(country_id)
            .fetch_all(&pool)
            .await
            .unwrap();

    // Új csapat, amelynek csak jövőbeli (scheduled) meccse van.
    let new_team = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team','Kecskemét')",
    )
    .bind(new_team)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.team
         (id, entity_id, country_id, name, gender, age_group, branch)
         VALUES ($1,$1,$2,'Kecskemét','male','senior','senior')",
    )
    .bind(new_team)
    .bind(country_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, round_label, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,'2',$4,$5,$6,'Europe/Budapest','scheduled')",
    )
    .bind(Uuid::now_v7())
    .bind(seed.competition_id)
    .bind(season_id)
    .bind(new_team)
    .bind(team_ids[0])
    .bind(Utc.with_ymd_and_hms(2027, 2, 1, 16, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();

    // Leállított meccs eredménnyel: nem számít a tabellába.
    let canceled = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, round_label, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,'3',$4,$5,$6,'Europe/Budapest','canceled')",
    )
    .bind(canceled)
    .bind(seed.competition_id)
    .bind(season_id)
    .bind(team_ids[0])
    .bind(team_ids[1])
    .bind(Utc.with_ymd_and_hms(2026, 11, 20, 18, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,5,0)")
        .bind(canceled)
        .execute(&pool)
        .await
        .unwrap();

    let rows = fetch_competition_standings(&pool, seed.competition_id)
        .await
        .unwrap();
    assert_eq!(
        rows.len(),
        4,
        "a 0 lejátszott meccses csapat is a tabellában van"
    );
    let total_played: i64 = rows.iter().map(|r| r.played).sum();
    assert_eq!(total_played, 6, "a canceled meccs eredménye nem számít");
    assert_eq!(rows[3].name, "Kecskemét");
    assert_eq!((rows[3].played, rows[3].points), (0, 0));
}

/// Azonos pontszámnál a gólkülönbség dönt, nem a győzelmek száma.
#[tokio::test]
async fn standings_tiebreak_uses_goal_difference_not_wins() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let teams: Vec<(Uuid, String)> = sqlx::query_as(
        "SELECT t.id, t.name FROM core.team t
         JOIN core.competition c ON c.country_id = t.country_id
         WHERE c.id = $1",
    )
    .bind(seed.competition_id)
    .fetch_all(&pool)
    .await
    .unwrap();
    let season_id: Uuid =
        sqlx::query_scalar("SELECT id FROM core.season WHERE competition_id=$1 LIMIT 1")
            .bind(seed.competition_id)
            .fetch_one(&pool)
            .await
            .unwrap();
    let gyor = teams.iter().find(|(_, n)| n == "Győr").unwrap().0;
    let ujpest = teams.iter().find(|(_, n)| n == "Újpest").unwrap().0;
    let match_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, round_label, home_team_id, away_team_id,
          kickoff_at, competition_timezone, status)
         VALUES ($1,$2,$3,'4',$4,$5,$6,'Europe/Budapest','finished')",
    )
    .bind(match_id)
    .bind(seed.competition_id)
    .bind(season_id)
    .bind(gyor)
    .bind(ujpest)
    .bind(Utc.with_ymd_and_hms(2026, 11, 15, 16, 0, 0).unwrap())
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.match_result (match_id, home_ft, away_ft) VALUES ($1,5,0)")
        .bind(match_id)
        .execute(&pool)
        .await
        .unwrap();

    let rows = fetch_competition_standings(&pool, seed.competition_id)
        .await
        .unwrap();
    // Győr 4 pont (+4), Újpest 4 pont (-4), Vasas 2 pont.
    assert_eq!(rows[0].name, "Győr");
    assert_eq!(rows[0].points, 4);
    assert_eq!(rows[0].goal_diff, 4);
    assert_eq!(rows[1].name, "Újpest");
    assert_eq!(rows[1].points, 4);
    assert_eq!(rows[1].goal_diff, -4);
    assert_eq!(rows[2].name, "Vasas");
}

#[tokio::test]
async fn competition_players_query_is_valid() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let rows = fetch_competition_players(&pool, seed.competition_id, 20)
        .await
        .expect("player stats query must compile and map rows");
    assert!(rows.is_empty(), "teszt-adatban nincs játékosstatisztika");
}

#[tokio::test]
async fn day_filter_supports_competition_window() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    let date = NaiveDate::from_ymd_opt(2026, 11, 9).unwrap();
    let base = |window: i64| DayFilter {
        date,
        timezone: "Europe/Budapest".into(),
        include_all: false,
        competition_id: Some(seed.competition_id),
        window_days: window,
        team_id: None,
    };
    let day = fetch_day(&pool, &base(0)).await.unwrap();
    assert_eq!(day.len(), 3, "verified + provisional együtt jelenik meg");
    let windowed = fetch_day(&pool, &base(7)).await.unwrap();
    assert_eq!(windowed.len(), 3);
}

#[tokio::test]
async fn extra_time_only_result_counts_with_et_score() {
    let pool = test_pool().await;
    let seed = seed(&pool).await;
    // ET-only eredmény (mint a Soccerway hosszabbításos meccsei): a táblában
    // a jogerős ET állásnak kell számítania, nem veszhet el.
    let existing: Vec<(Uuid, String)> = sqlx::query_as(
        "SELECT t.id, t.name FROM core.team t JOIN core.competition c ON c.country_id=t.country_id
          WHERE c.id=$1 ORDER BY t.name LIMIT 2",
    )
    .bind(seed.competition_id)
    .fetch_all(&pool)
    .await
    .unwrap();
    let (home, away) = (existing[0].0, existing[1].0);
    let date = NaiveDate::from_ymd_opt(2026, 11, 10).unwrap();
    let before = fetch_competition_teams(&pool, seed.competition_id, date, "Europe/Budapest", 7)
        .await
        .unwrap()
        .into_iter()
        .find(|t| t.team_id == home)
        .unwrap();
    let kickoff = Utc.with_ymd_and_hms(2026, 11, 10, 18, 0, 0).unwrap();
    let id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.match
         (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at,
          competition_timezone, status)
         VALUES ($1,$2,(SELECT id FROM core.season WHERE competition_id=$2 LIMIT 1),
                 $3,$4,$5,'Europe/Budapest','finished')",
    )
    .bind(id)
    .bind(seed.competition_id)
    .bind(home)
    .bind(away)
    .bind(kickoff)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO core.match_result (match_id, home_ft, away_ft, home_et, away_et, validity)
         VALUES ($1,NULL,NULL,3,2,'valid')",
    )
    .bind(id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO ops.publish_gate
         (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
         VALUES ($1,$2,$3,'verified_publish','verification-1.1','[]',now())",
    )
    .bind(Uuid::now_v7())
    .bind(id)
    .bind((kickoff + chrono::Duration::hours(2)).date_naive())
    .execute(&pool)
    .await
    .unwrap();

    let teams = fetch_competition_teams(
        &pool,
        seed.competition_id,
        NaiveDate::from_ymd_opt(2026, 11, 10).unwrap(),
        "Europe/Budapest",
        7,
    )
    .await
    .unwrap();
    let h = teams.iter().find(|t| t.team_id == home).expect("hazai");
    assert_eq!(h.played, before.played + 1, "ET-meccs beleszámít");
    assert_eq!(h.goals_for, before.goals_for + 3);
    assert_eq!(h.goals_against, before.goals_against + 2);
    assert_eq!(h.wins, before.wins + 1);
}
