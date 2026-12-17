//! U4: a rendszer-egészség aggregátum üres adatbázisban is értelmes:
//! a darabszámok nullák, az ismeretlen időpontok null-ok, a listák üresek.

use football_storage::repositories::ops_system::{GateDistribution, snapshot};
use football_storage::test_support::test_pool;

#[tokio::test]
async fn empty_snapshot_has_zero_counts_and_unknown_times() {
    let pool = test_pool().await;
    let snapshot = snapshot(&pool).await.unwrap();

    assert!(snapshot.database_size_bytes > 0);
    assert_eq!(snapshot.matches, 0);
    assert_eq!(snapshot.teams, 0);
    assert_eq!(snapshot.issues, 0);
    assert_eq!(snapshot.audit_events, 0);
    assert_eq!(snapshot.pending_jobs, 0);
    assert_eq!(snapshot.leased_jobs, 0);
    assert_eq!(snapshot.failed_jobs, 0);
    assert_eq!(snapshot.publish_gates, GateDistribution::default());
    assert!(snapshot.withheld_reasons.is_empty());
    assert_eq!(snapshot.withheld_without_blocker, 0);
    assert!(
        snapshot.next_run_at.is_none(),
        "nincs függő job: az időpont ismeretlen, nem nulla"
    );
    assert!(snapshot.next_runs.is_empty());
}
