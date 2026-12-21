//! `fact.match_insight` integrációs teszt: idempotens upsert, as-of, NULL-kezelés.

use football_storage::{
    repositories::{match_insight, match_link},
    test_support::test_pool,
};
use serde_json::json;
use uuid::Uuid;

async fn seed_team(pool: &sqlx::PgPool, country_id: Uuid, name: &str) -> Uuid {
    let entity_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'team',$2)")
        .bind(entity_id)
        .bind(name)
        .execute(pool)
        .await
        .unwrap();
    let team_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch) VALUES ($1,$2,$3,$4,'male','senior','senior')")
        .bind(team_id).bind(entity_id).bind(country_id).bind(name).execute(pool).await.unwrap();
    team_id
}

#[tokio::test]
async fn insight_upsert_is_idempotent_and_tracks_captured_at() {
    let pool = test_pool().await;
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'research','Research')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(&pool)
    .await
    .unwrap();

    let country_id: Uuid = sqlx::query_scalar(
        "INSERT INTO core.country (id, code, name) VALUES ($1,'HU','Magyarorszag')
         ON CONFLICT (code) DO NOTHING RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(&pool)
    .await
    .unwrap();
    let home = seed_team(&pool, country_id, "Home").await;
    let away = seed_team(&pool, country_id, "Away").await;
    let comp = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','Liga')",
    )
    .bind(comp)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority) VALUES ($1,$1,$2,'Liga',1,1)")
        .bind(comp).bind(country_id).execute(&pool).await.unwrap();
    let season = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season)
        .bind(comp)
        .execute(&pool)
        .await
        .unwrap();
    let match_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.match (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at, competition_timezone, status) VALUES ($1,$2,$3,$4,$5,now(),'UTC','finished')")
        .bind(match_id).bind(comp).bind(season).bind(home).bind(away).execute(&pool).await.unwrap();

    let first = json!({
        "captured_at": "2026-11-23T10:00:00Z",
        "preview_hu": {"generated": true, "verified": false},
        "prediction": {"model": "poisson_v1"}
    });
    match_insight::upsert(&pool, match_id, source_id, chrono::Utc::now(), &first)
        .await
        .unwrap();
    let second = json!({
        "captured_at": "2026-11-23T11:00:00Z",
        "preview_hu": {"generated": true, "verified": false, "title": "Friss"},
        "prediction": {"model": "poisson_v2"},
        "injuries": [{"player_id": 1, "name": "X"}],
        "match_report_hu": {"title": "Riport", "generated": true, "verified": false},
        "forebet": {
            "match_id": "9001",
            "captured_at": "2026-12-20T18:00:00Z",
            "markets": [{"market": "1x2", "pick": "1", "prob_split": [50, 30, 20]}]
        }
    });
    match_insight::upsert(&pool, match_id, source_id, chrono::Utc::now(), &second)
        .await
        .unwrap();

    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM fact.match_insight")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 1, "az upsert nem duplikál");
    let fetched = match_insight::fetch_json(&pool, match_id)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(fetched["prediction"]["model"], "poisson_v2");
    assert_eq!(fetched["preview_hu"]["title"], "Friss");
    assert!(fetched["standings"].is_null(), "a hiány NULL marad");
    assert_eq!(fetched["source"], "research");
    assert_eq!(fetched["match_report_hu"]["title"], "Riport");
    assert_eq!(fetched["forebet"]["match_id"], "9001");
    assert_eq!(fetched["forebet"]["markets"][0]["pick"], "1");

    let links = json!([
        {"kind": "source", "label": "Meccs forrása", "url": "https://www.fotmob.com/match/1"},
        {"kind": "reference", "label": "Hivatkozás", "url": "https://www.thefa.com"}
    ]);
    let now = chrono::Utc::now();
    assert_eq!(
        match_link::upsert(&pool, match_id, source_id, now, &links)
            .await
            .unwrap(),
        2
    );
    assert_eq!(
        match_link::upsert(&pool, match_id, source_id, now, &links)
            .await
            .unwrap(),
        2,
        "az azonos URL nem duplikálódik"
    );
    let stored = match_link::fetch(&pool, match_id).await.unwrap();
    assert_eq!(stored.len(), 2);
    assert_eq!(stored[0].kind, "reference");
    assert_eq!(stored[1].url, "https://www.fotmob.com/match/1");
}

#[tokio::test]
async fn match_link_stores_espn_summary_and_scoreboard() {
    let pool = test_pool().await;
    let country_id: Uuid = sqlx::query_scalar(
        "INSERT INTO core.country (id, code, name) VALUES ($1,'XX','Ismeretlen')
         ON CONFLICT (code) DO UPDATE SET name=EXCLUDED.name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(&pool)
    .await
    .unwrap();
    let home_id = seed_team(&pool, country_id, "ESPN Home").await;
    let away_id = seed_team(&pool, country_id, "ESPN Away").await;
    let comp_id = Uuid::now_v7();
    sqlx::query(
        "INSERT INTO core.entity (id, kind, canonical_name) VALUES ($1,'competition','ESPN Liga')",
    )
    .bind(comp_id)
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO core.competition (id, entity_id, country_id, name, tier, priority) VALUES ($1,$1,$2,'ESPN Liga',1,1)")
        .bind(comp_id)
        .bind(country_id)
        .execute(&pool)
        .await
        .unwrap();
    let season_id = Uuid::now_v7();
    sqlx::query("INSERT INTO core.season (id, competition_id, label) VALUES ($1,$2,'26/27')")
        .bind(season_id)
        .bind(comp_id)
        .execute(&pool)
        .await
        .unwrap();
    let match_id: Uuid = sqlx::query_scalar(
        "INSERT INTO core.match (id, competition_id, season_id, home_team_id, away_team_id, kickoff_at, competition_timezone, status)
         VALUES ($1, $2, $3, $4, $5, now(), 'UTC', 'scheduled')
         RETURNING id",
    )
    .bind(Uuid::now_v7())
    .bind(comp_id)
    .bind(season_id)
    .bind(home_id)
    .bind(away_id)
    .fetch_one(&pool)
    .await
    .unwrap();
    let source_id: Uuid = sqlx::query_scalar(
        "INSERT INTO ops.source (id, code, display_name) VALUES ($1,'espn','ESPN')
         ON CONFLICT (code) DO UPDATE SET display_name=EXCLUDED.display_name RETURNING id",
    )
    .bind(Uuid::now_v7())
    .fetch_one(&pool)
    .await
    .unwrap();
    let links = json!([
        {"kind": "scoreboard", "label": "ESPN scoreboard", "url": "https://site.api.espn.com/apis/site/v2/sports/soccer/all/scoreboard"},
        {"kind": "summary", "label": "ESPN summary", "url": "https://site.api.espn.com/apis/site/v2/sports/soccer/all/summary?event=401842620"}
    ]);
    let inserted = match_link::upsert(&pool, match_id, source_id, chrono::Utc::now(), &links)
        .await
        .unwrap();
    assert_eq!(
        inserted, 2,
        "az ESPN summary/scoreboard linkeket is tárolni kell"
    );
    let stored = match_link::fetch(&pool, match_id).await.unwrap();
    assert_eq!(stored.len(), 2);
    assert!(stored.iter().any(|r| r.kind == "summary"));
    assert!(stored.iter().any(|r| r.kind == "scoreboard"));
}
