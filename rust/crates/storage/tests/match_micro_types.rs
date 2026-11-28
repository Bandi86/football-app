//! S222: a `NUMERIC` mezők (rating/value/x/xG) `f64`-ként érkeznek a DTO-ba.
//! Régen a `::double precision` cast hiányzott, ezért a `/lineups`,
//! `/player-stats` és `/shots` végpont 500-at adott sqlx típus-eltérés miatt.

use football_storage::repositories::match_micro;
use football_storage::test_support::{seed_min_match, test_pool};
use uuid::Uuid;

#[tokio::test]
async fn numeric_columns_decode_as_f64() {
    let pool = test_pool().await;
    let (match_id, source_id) = seed_min_match(&pool).await;

    sqlx::query(
        "INSERT INTO fact.match_lineups
         (match_id, source_id, captured_at, side, source_player_id,
          player_entity_id, role, position, shirt_number, rating)
         VALUES ($1,$2,now(),'home','p-1',NULL,'starter','FW',9,7.2)",
    )
    .bind(match_id)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO fact.match_player_stats
         (match_id, source_id, captured_at, side, source_player_id,
          player_entity_id, stat_key, value)
         VALUES ($1,$2,now(),'home','p-1',NULL,'FotMob rating',6.8)",
    )
    .bind(match_id)
    .bind(source_id)
    .execute(&pool)
    .await
    .unwrap();

    let lineups = match_micro::fetch_lineups(&pool, match_id).await.unwrap();
    assert_eq!(lineups.len(), 1);
    assert_eq!(lineups[0].rating, Some(7.2));

    let stats = match_micro::fetch_player_stats(&pool, match_id)
        .await
        .unwrap();
    assert_eq!(stats.len(), 1);
    assert_eq!(stats[0].value, Some(6.8));

    // Az üres lövéstérkép is visszaad üres listát, nem hibát.
    let shots = match_micro::fetch_shots(&pool, match_id).await.unwrap();
    assert!(shots.is_empty());
    assert_ne!(Uuid::nil(), match_id);
}
