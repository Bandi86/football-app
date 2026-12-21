use football_storage::{connect, ping, user_table_count};

#[tokio::test]
async fn migrated_test_database_is_reachable() {
    let database_url =
        std::env::var("TEST_DATABASE_URL").expect("TEST_DATABASE_URL kötelező a teszthez");
    let pool = connect(&database_url)
        .await
        .expect("a tesztadatbázis kapcsolat létrehozható");

    ping(&pool).await.expect("az adatbázis válaszol");

    let tables = user_table_count(&pool)
        .await
        .expect("a táblaszám lekérdezhető");
    assert_eq!(
        tables, 68,
        "a 0001–0052 migráció után 68 tábla várható (66 korábban + 1 ops.integrity_cache az 0050-ből + 1 core.point_deduction az 0052-ből)"
    );

    pool.close().await;
}
