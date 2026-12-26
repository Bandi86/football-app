pub mod ai;
pub mod asset;
pub mod asset_upload;
pub mod audit;
pub mod competition;
pub mod daily_report;
pub mod data_catalog;
pub mod day;
pub mod day_summary;
pub mod edit;
pub mod forebet_audit;
pub mod goal_windows;
pub mod health;
pub mod history;
pub mod issue_action;
pub mod issues;
pub mod kittibot;
pub mod manual;
pub mod market_validation;
pub mod match_analysis;
pub mod match_detail;
pub mod match_markets;
pub mod match_micro;
pub mod match_prediction;
pub mod model;
pub mod notes;
pub mod on_this_day;
pub mod ops;
pub mod ops_system;
pub mod player;
pub mod search;
pub mod signals;
pub mod summary;
pub mod team;
pub mod team_metrics;
pub mod trends;
pub mod verification;
pub mod weather;

/// A budapesti naptári „ma" (a nap-végponttal egyező naphatár).
pub(crate) fn today_budapest() -> chrono::NaiveDate {
    chrono::Utc::now()
        .with_timezone(&chrono_tz::Europe::Budapest)
        .date_naive()
}

/// A modell/kitti-bot lekérdezés belső hibáját naplózza, a kliensnek
/// általános magyar üzenetet ad (nem szivárogtat SQL/részletet).
pub(crate) fn model_internal(error: impl std::fmt::Display) -> crate::error::AppError {
    tracing::error!(error=%error, "modell/kitti-bot lekérdezés");
    crate::error::AppError::internal("A kért adat lekérdezése sikertelen.")
}
