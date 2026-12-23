//! Napi részletes áttekintő ütemezett generálása a worker ciklusban.
//!
//! Budapesten 08:00, 12:00 és 16:00 után, ha az aznapi HTML-fájl még nem
//! készült el a legutóbbi ütemezett órában. A hiba nem állítja meg a tick-et.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use chrono::{DateTime, NaiveDate, Timelike, Utc};
use chrono_tz::Europe::Budapest;
use football_storage::repositories::daily_report::fetch_daily_report;
use football_storage::repositories::daily_report_html::write_report_html;
use sqlx::PgPool;

/// A napközbeni frissítések helyi órái (Budapest).
pub const RUN_HOURS: [u32; 3] = [8, 12, 16];

/// A generált riport könyvtára: környezeti felülírás, vagy a felhasználói
/// alkalmazás-adatkönyvtár (a repóba nem kerül generált adat).
pub fn report_dir() -> Option<PathBuf> {
    if let Ok(dir) = env::var("FOOTBALL_DAILY_REPORT_DIR")
        && !dir.trim().is_empty()
    {
        return Some(PathBuf::from(dir));
    }
    let home = env::var_os("HOME")?;
    Some(PathBuf::from(home).join("Library/Application Support/FootballAppV2/reports"))
}

pub fn report_path(dir: &Path, date: NaiveDate) -> PathBuf {
    dir.join(format!("{date}.html"))
}

/// A legkésőbbi, már elérhető ütemezett óra; `None`, ha még 08:00 előtt vagyunk.
pub fn target_hour(local_hour: u32) -> Option<u32> {
    RUN_HOURS.iter().copied().rev().find(|h| local_hour >= *h)
}

/// Csak akkor kell újragenerálni, ha a fájl nem létezik, vagy nem aznapi és
/// régebbi a legutóbbi ütemezett óránál.
pub fn needs_regeneration(path: &Path, date: NaiveDate, local_hour: u32) -> bool {
    let Some(target) = target_hour(local_hour) else {
        return false;
    };
    let Ok(meta) = fs::metadata(path) else {
        return true;
    };
    let Ok(modified) = meta.modified() else {
        return true;
    };
    let modified: DateTime<Utc> = modified.into();
    let local = modified.with_timezone(&Budapest);
    if local.date_naive() != date {
        return true;
    }
    local.hour() < target
}

/// Worker-ciklusból hívott generálás; visszaadja a frissen írt fájl útvonalát,
/// ha történt generálás.
pub async fn maybe_run(pool: &PgPool, now: DateTime<Utc>) -> Result<Option<PathBuf>> {
    let local = now.with_timezone(&Budapest);
    let date = local.date_naive();
    let Some(target) = target_hour(local.hour()) else {
        return Ok(None);
    };
    let Some(dir) = report_dir() else {
        return Ok(None);
    };
    let path = report_path(&dir, date);
    if !needs_regeneration(&path, date, local.hour()) {
        return Ok(None);
    }
    let report = fetch_daily_report(pool, date)
        .await
        .context("napi áttekintő építése")?;
    write_report_html(&path, &report)
        .with_context(|| format!("napi áttekintő írása: {}", path.display()))?;
    tracing::info!(
        %date,
        path = %path.display(),
        hour = target,
        matches = report.coverage.matches,
        boards = report.boards.len(),
        "napi részletes áttekintő kész"
    );
    Ok(Some(path))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn target_hours_follow_schedule() {
        assert_eq!(target_hour(7), None);
        assert_eq!(target_hour(8), Some(8));
        assert_eq!(target_hour(11), Some(8));
        assert_eq!(target_hour(12), Some(12));
        assert_eq!(target_hour(15), Some(12));
        assert_eq!(target_hour(16), Some(16));
        assert_eq!(target_hour(23), Some(16));
    }

    #[test]
    fn regeneration_is_skipped_before_first_hour() {
        let path = std::env::temp_dir().join("football-daily-report-never-exists.html");
        assert!(!needs_regeneration(
            &path,
            NaiveDate::from_ymd_opt(2026, 12, 23).unwrap(),
            7
        ));
        assert!(needs_regeneration(
            &path,
            NaiveDate::from_ymd_opt(2026, 12, 23).unwrap(),
            8
        ));
    }

    #[test]
    fn report_path_uses_iso_date() {
        let dir = Path::new("/tmp/reports");
        assert_eq!(
            report_path(dir, NaiveDate::from_ymd_opt(2026, 12, 23).unwrap()),
            PathBuf::from("/tmp/reports/2026-12-23.html")
        );
    }
}
