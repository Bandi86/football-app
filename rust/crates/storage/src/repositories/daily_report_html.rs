//! A napi részletes áttekintő HTML-megjelenítése és atomikus fájlírása.
//! A riport generált adat, a repóba nem kerül: a worker/CLI a felhasználói
//! alkalmazás-adatkönyvtárba írja.

use std::fs;
use std::path::Path;

use anyhow::{Context, Result};
use chrono::Datelike;

use crate::repositories::daily_report::{DailyReport, DailyReportBoard, DailyReportBoardRow};

fn escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}

fn fmt_pct(value: Option<f64>) -> String {
    value
        .map(|v| format!("{:.1}%", v))
        .unwrap_or_else(|| "–".to_string())
}

fn fmt_odds(value: Option<f64>) -> String {
    value
        .map(|v| format!("{:.2}", v))
        .unwrap_or_else(|| "–".to_string())
}

fn hungarian_date(date: chrono::NaiveDate) -> String {
    const MONTHS: [&str; 12] = [
        "január",
        "február",
        "március",
        "április",
        "május",
        "június",
        "július",
        "augusztus",
        "szeptember",
        "október",
        "november",
        "december",
    ];
    format!(
        "{}. {} {}.",
        date.day(),
        MONTHS.get((date.month0()) as usize).copied().unwrap_or(""),
        date.year()
    )
}

fn avg_class(value: Option<f64>) -> &'static str {
    match value {
        Some(v) if v >= 65.0 => "hi",
        Some(v) if v >= 50.0 => "mid",
        Some(_) => "low",
        None => "none",
    }
}

fn render_board(board: &DailyReportBoard) -> String {
    if board.rows.is_empty() {
        return String::new();
    }
    let mut html = format!(
        "<section class=\"board\" id=\"board-{}\"><h3>{}</h3>\
         <div class=\"meta\">Átlag % = (modell + Forebet) / 2 · sorrend: csökkenő Átlag % · \
         „–” = nincs adat · fair piac % koherens könyvárus-pillanatképből</div>\
         <table><thead><tr><th>#</th><th>Meccs</th><th>Idő</th><th>Verseny</th>\
         <th>Átlag %</th><th>Modell %</th><th>Forebet %</th><th>Fair piac %</th>\
         <th>Legjobb odds</th><th>Források</th></tr></thead><tbody>",
        escape(&board.key),
        escape(&board.title)
    );
    for row in &board.rows {
        html.push_str(&render_board_row(row));
    }
    html.push_str("</tbody></table></section>");
    html
}

fn render_board_row(row: &DailyReportBoardRow) -> String {
    let odds_note = match (&row.best_odds_source, row.best_odds_captured_at) {
        (Some(src), Some(at)) => format!("{} · {}", escape(src), at.format("%H:%M")),
        (Some(src), None) => escape(src),
        _ => "–".to_string(),
    };
    let fair_note = match (&row.fair_market_pct, &row.fair_snapshot_source) {
        (Some(_), Some(src)) => format!(
            "{} <small>({})</small>",
            fmt_pct(row.fair_market_pct),
            escape(src)
        ),
        _ => "–".to_string(),
    };
    format!(
        "<tr><td class=\"num\">{}</td>\
         <td class=\"match\"><strong>{} – {}</strong></td>\
         <td class=\"time\">{}</td><td class=\"comp\">{}</td>\
         <td><span class=\"pill {}\">{}</span></td>\
         <td class=\"num\">{}</td><td class=\"num\">{}</td>\
         <td class=\"num\">{}</td>\
         <td class=\"num\">{} <small>{}</small></td>\
         <td class=\"src\">{}</td></tr>",
        row.rank,
        escape(&row.home),
        escape(&row.away),
        escape(&row.kickoff_local),
        escape(&row.competition_name),
        avg_class(row.avg_pct),
        fmt_pct(row.avg_pct),
        fmt_pct(row.model_pct),
        fmt_pct(row.forebet_pct),
        fair_note,
        fmt_odds(row.best_odds),
        odds_note,
        escape(&row.sources.join(", "))
    )
}

/// Teljes, önálló CSS-sel ellátott HTML riport.
pub fn render_html(report: &DailyReport) -> String {
    let mut html = format!(
        "<!doctype html><html lang=\"hu\"><head><meta charset=\"utf-8\">\
         <meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">\
         <title>Napi áttekintő — {}</title><style>{}</style></head><body>",
        report.date, STYLES
    );
    html.push_str(&format!(
        "<header><div class=\"brand\">FOOTBALL APP · NAPI RÉSZLETES ÁTTEKINTŐ</div>\
         <h1>{}</h1>\
         <div class=\"chips\">\
           <span>Meccsek: <b>{}</b></span>\
           <span>Odds: <b>{}</b></span>\
           <span>Modell: <b>{}</b></span>\
           <span>Forebet: <b>{}</b></span>\
           <span>Modellverzió: <b>{}</b></span>\
           <span>Generálva: <b>{} UTC</b></span>\
         </div>\
         <nav><a href=\"#meccsek\">Napi meccslista</a> · \
         <a href=\"#fo\">Fő piacok</a> · <a href=\"#extra\">Extra piacok</a></nav></header>",
        hungarian_date(report.date),
        report.coverage.matches,
        report.coverage.with_odds,
        report.coverage.with_model,
        report.coverage.with_forebet,
        escape(report.model_version.as_deref().unwrap_or("nincs")),
        report.generated_at.format("%Y-%m-%d %H:%M:%S")
    ));

    // Napi meccslista
    html.push_str(
        "<main><section id=\"meccsek\"><h2>Napi meccslista</h2><table><thead><tr>\
        <th>#</th><th>Kezdés</th><th>Meccs</th><th>Verseny</th><th>Státusz</th>\
        <th>Odds</th><th>Modell</th><th>Forebet</th></tr></thead><tbody>",
    );
    for (i, m) in report.matches.iter().enumerate() {
        html.push_str(&format!(
            "<tr><td class=\"num\">{}</td><td class=\"time\">{}</td>\
             <td class=\"match\"><strong>{} – {}</strong></td>\
             <td class=\"comp\">{}</td><td>{}</td>\
             <td class=\"num\">{}</td><td class=\"num\">{}</td><td class=\"num\">{}</td></tr>",
            i + 1,
            escape(&m.kickoff_local),
            escape(&m.home),
            escape(&m.away),
            escape(&m.competition_name),
            escape(m.publish_state.as_deref().unwrap_or(&m.status)),
            m.odds_count,
            m.model_count,
            m.forebet_market_count
        ));
    }
    html.push_str("</tbody></table></section>");

    let main_boards: Vec<&DailyReportBoard> = report
        .boards
        .iter()
        .filter(|b| b.section == "main")
        .collect();
    let extra_boards: Vec<&DailyReportBoard> = report
        .boards
        .iter()
        .filter(|b| b.section == "extra")
        .collect();

    html.push_str("<section id=\"fo\"><h2>Fő piacok</h2>");
    for board in main_boards {
        html.push_str(&render_board(board));
    }
    html.push_str("</section>");

    html.push_str("<section id=\"extra\"><h2>Extra piacok</h2>");
    if extra_boards.is_empty() {
        html.push_str("<p class=\"empty\">Ezen a napon nincs rögzített extra piacadat.</p>");
    } else {
        for board in extra_boards {
            html.push_str(&render_board(board));
        }
    }
    html.push_str("</section></main>");

    html.push_str(
        "<footer>A riport a kanonikus adatbázisból as-of számol, Budapest nap szerint. \
         A valószínűségek (saját modell, Forebet, piaci de-vig) nem ellenőrzött előrejelzések, \
         nem fogadási tanácsok. A „Legjobb odds” a kimenetre elérhető legmagasabb ár \
         (forrással), a „Fair piac %” mindig egyetlen koherens könyvárus-pillanatképből \
         készül. Hiányzó adat: „–”.</footer></body></html>",
    );
    html
}

/// Atomikus fájlírás: ideiglenes fájl → rename, hogy a worker és a CLI ne
/// hagyjon félbeírt riportot.
pub fn write_report_html(path: &Path, report: &DailyReport) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)
            .with_context(|| format!("riport könyvtár létrehozása: {}", parent.display()))?;
    }
    let tmp = path.with_extension(format!("html.tmp-{}", std::process::id()));
    fs::write(&tmp, render_html(report))
        .with_context(|| format!("riport ideiglenes írása: {}", tmp.display()))?;
    fs::rename(&tmp, path).with_context(|| format!("riport átnevezése: {}", path.display()))?;
    Ok(())
}

const STYLES: &str = "
:root{color-scheme:dark}
*{box-sizing:border-box}
body{margin:0;background:#050507;color:#f5f5f7;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;font-size:13px}
header{padding:28px 36px 20px;border-bottom:1px solid #222228;background:linear-gradient(180deg,#0c1018,#050507)}
.brand{font-size:11px;letter-spacing:2.4px;color:#ffb020;font-weight:700}
h1{margin:8px 0 14px;font-size:30px;letter-spacing:-.5px}
h2{margin:30px 0 12px;font-size:19px;border-bottom:1px solid #222228;padding-bottom:8px}
h3{margin:22px 0 4px;font-size:15px;color:#ffb020}
.chips{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:14px}
.chips span{background:#121219;border:1px solid #26262e;padding:5px 10px;border-radius:8px;color:#9a9aa3}
.chips b{color:#f5f5f7}
nav a{color:#5e9eff;text-decoration:none;margin-right:6px}
main{padding:0 36px 40px}
.meta{color:#7d7d86;font-size:11px;margin-bottom:8px}
table{width:100%;border-collapse:collapse;margin-bottom:10px;background:#0c0c10;border-radius:10px;overflow:hidden}
th{text-align:left;font-size:10px;letter-spacing:1px;text-transform:uppercase;color:#8e8e93;padding:9px 10px;border-bottom:1px solid #26262e;background:#101016}
td{padding:7px 10px;border-bottom:1px solid #191920;vertical-align:top}
tr:last-child td{border-bottom:none}
tr:nth-child(even){background:#0f0f14}
.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.time{font-variant-numeric:tabular-nums;color:#c8c8ce;white-space:nowrap}
.match{min-width:210px}
.comp,.src{color:#8e8e93}
small{color:#6f6f78}
.pill{display:inline-block;min-width:58px;text-align:center;padding:3px 8px;border-radius:9px;font-weight:700;font-variant-numeric:tabular-nums}
.pill.hi{background:#1d4c34;color:#5ef2a0}
.pill.mid{background:#3d3214;color:#ffcf66}
.pill.low{background:#24242c;color:#c8c8ce}
.pill.none{background:#141418;color:#5d5d63}
.empty,.footer,.footer{color:#7d7d86}
footer{padding:20px 36px 30px;border-top:1px solid #222228;color:#7d7d86;font-size:11px;line-height:1.6}
";

#[cfg(test)]
mod tests {
    use super::*;
    use crate::repositories::daily_report::*;
    use chrono::{NaiveDate, TimeZone, Utc};
    use uuid::Uuid;

    fn sample() -> DailyReport {
        let date = NaiveDate::from_ymd_opt(2026, 12, 23).unwrap();
        let match_id = Uuid::from_u128(1);
        DailyReport {
            date,
            generated_at: Utc.with_ymd_and_hms(2026, 12, 23, 10, 0, 0).unwrap(),
            timezone: "Europe/Budapest".into(),
            model_version: Some("dixon-coles-eb-v2-temp-opp-rho".into()),
            coverage: DailyReportCoverage {
                matches: 1,
                with_odds: 1,
                with_model: 1,
                with_forebet: 1,
            },
            matches: vec![DailyReportMatch {
                id: match_id,
                kickoff_at: Utc::now(),
                kickoff_local: "18:00".into(),
                home: "A & B <C>".into(),
                away: "D".into(),
                competition_id: Uuid::nil(),
                competition_name: "NB I".into(),
                country_code: Some("HU".into()),
                status: "scheduled".into(),
                publish_state: Some("verified_publish".into()),
                odds_count: 3,
                model_count: 3,
                forebet_market_count: 3,
            }],
            boards: vec![
                DailyReportBoard {
                    section: "main".into(),
                    key: "1x2:home".into(),
                    market: "1x2".into(),
                    line: None,
                    outcome: "home".into(),
                    title: "1X2 · Hazai győzelem".into(),
                    rows: vec![DailyReportBoardRow {
                        rank: 1,
                        match_id,
                        kickoff_local: "18:00".into(),
                        home: "A & B <C>".into(),
                        away: "D".into(),
                        competition_name: "NB I".into(),
                        avg_pct: Some(72.5),
                        model_pct: Some(70.0),
                        forebet_pct: Some(75.0),
                        fair_market_pct: Some(65.0),
                        best_odds: Some(1.53),
                        best_odds_source: Some("tipplap".into()),
                        best_odds_captured_at: None,
                        fair_snapshot_source: Some("research".into()),
                        fair_snapshot_captured_at: None,
                        sources: vec!["model".into(), "forebet".into(), "odds".into()],
                    }],
                },
                DailyReportBoard {
                    section: "extra".into(),
                    key: "htft:x/2".into(),
                    market: "htft".into(),
                    line: None,
                    outcome: "x/2".into(),
                    title: "Forebet HT/FT · X/2".into(),
                    rows: vec![DailyReportBoardRow {
                        rank: 1,
                        match_id,
                        kickoff_local: "18:00".into(),
                        home: "A & B <C>".into(),
                        away: "D".into(),
                        competition_name: "NB I".into(),
                        avg_pct: Some(29.0),
                        model_pct: None,
                        forebet_pct: Some(29.0),
                        fair_market_pct: None,
                        best_odds: None,
                        best_odds_source: None,
                        best_odds_captured_at: None,
                        fair_snapshot_source: None,
                        fair_snapshot_captured_at: None,
                        sources: vec!["forebet".into()],
                    }],
                },
            ],
        }
    }

    #[test]
    fn html_escapes_team_names_and_shows_missing_dash() {
        let html = render_html(&sample());
        assert!(html.contains("A &amp; B &lt;C&gt;"));
        assert!(!html.contains("A & B <C>"));
        assert!(html.contains("23. december 2026."));
        assert!(html.contains("1X2 · Hazai győzelem"));
        assert!(html.contains("Forebet HT/FT · X/2"));
        assert!(html.contains("72.5%"));
        assert!(html.contains("–"), "a hiányzó adatot kötőjellel jelzi");
        assert!(html.contains("Napi meccslista"));
        assert!(!html.contains("%%"), "a százalékjel nem duplázódhat");
    }

    #[test]
    fn hangszerelt_datum_rendelkezik_honap_nevvel() {
        assert_eq!(
            hungarian_date(NaiveDate::from_ymd_opt(2026, 1, 5).unwrap()),
            "5. január 2026."
        );
    }
}
