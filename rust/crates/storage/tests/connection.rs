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
        tables, 75,
        "a 0001–0060 migráció után 75 tábla várható (66 korábban + 1 ops.integrity_cache az 0050-ből + 1 core.point_deduction az 0052-ből + 2 kitti_lab.run / kitti_lab.arm_result az 0055-ből + 3 kitti_lab.best_of_run / best_of_ticket / best_of_leg az 0058-ból + 1 ops.data_catalog_log az 0059-ből + 1 ops.forebet_alignment_log az 0060-ból)"
    );

    pool.close().await;
}
