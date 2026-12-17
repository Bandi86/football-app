#!/usr/bin/env python3
"""FlashScore renderelt meccs-stat oldalak importja (xG + csapatstatisztika).

Bemenet:
  --manifest JSON: [{match_id, home, away, kickoff_utc, fs_score, fs_date,
                     stats_url, results_href}, ...]
  --html-dir DIR: a manifest match_id-ja szerint mentett HTML fájlok
                 (<match_id>.html).

Alapból dry-run; --apply nélkül nem ír adatbázist. Az import forrása a
`flashscore` ops.source sor; minden meccshez fact.match_stats sor és
fact.match_team_stats (home/away, period=all) sorok kerülnek. Az audit
tábla: ops.audit_20261217_flashscore_primera_stats.
"""
import argparse
import json
import math
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

PSQL = "/opt/homebrew/bin/psql" if os.path.exists("/opt/homebrew/bin/psql") else "psql"
SOURCE_CODE = "flashscore"
SOURCE_NAME = "FlashScore (renderelt oldal)"
AUDIT_TABLE = "ops.audit_20261217_flashscore_primera_stats"

LABEL_MAP = {
    "Expected goals (xG)": "expected_goals",
    "Expected goals on target (xGOT)": "expected_goals_on_target",
    "Ball possession": "BallPossesion",
    "Total shots": "total_shots",
    "Shots on target": "ShotsOnTarget",
    "Shots off target": "ShotsOffTarget",
    "Blocked shots": "blocked_shots",
    "Shots inside the box": "shots_inside_box",
    "Shots outside the box": "shots_outside_box",
    "Hit the woodwork": "shots_woodwork",
    "Corner kicks": "corners",
    "Free kicks": "free_kicks",
    "Offsides": "Offsides",
    "Long passes": "long_balls",
    "Accurate long passes": "accurate_long_balls",
    "Passes in final third": "passes_final_third",
    "Accurate passes in final third": "accurate_passes_final_third",
    "Crosses": "total_crosses",
    "Accurate crosses": "accurate_crosses",
    "Expected assists (xA)": "expected_assists",
    "Key passes": "key_passes",
    "Throw-ins": "throw_ins",
    "Duels won": "duel_won",
    "Tackles": "tackles",
    "Tackles won": "tackles_won",
    "Interceptions": "interceptions",
    "Clearances": "clearances",
    "Big chances": "Big chances",
    "Big chances scored": "big_chances_scored",
    "Big chances missed": "big_chances_missed",
    "Touches in opposition box": "touches_opp_box",
    "Errors leading to shot": "errors_leading_to_shot",
    "Errors leading to goal": "errors_leading_to_goal",
    "xGOT faced": "xgot_faced",
    "Goals conceded": "goals_conceded",
    "Goals prevented": "goals_prevented",
    "Goal kicks": "goal_kicks",
    "Headed goals": "headed_goals",
    "Fouls": "fouls",
    "Yellow cards": "yellow_cards",
    "Red cards": "red_cards",
}


def parse_number(raw: str):
    raw = raw.strip().replace(",", ".")
    if not raw or raw in ("-", "—"):
        return None
    pct = raw.endswith("%")
    if pct:
        raw = raw[:-1]
    try:
        value = float(raw)
    except ValueError:
        return None
    if not math.isfinite(value):
        return None
    return value


def parse_flashscore_stats(html_text: str):
    """Visszaad: {(label): (home, away)} a wcl-statistics blokkokból."""
    out = {}
    blocks = re.findall(r'<div class="wcl-statistics_[^"]*".*?</div></div></div>', html_text, re.S)
    for block in blocks:
        label_m = re.search(r'wcl-label_sO4bA.*?<span[^>]*>([^<]+)</span>', block, re.S)
        if not label_m:
            continue
        label = label_m.group(1).strip()
        vals = re.findall(r'wcl-value_[^>]*>([^<]*)</div>', block)
        if len(vals) < 2:
            # Néha csak az egyik oldal értéke van jelen; a hiányzó oldalt None-ként kezeljük.
            vals = vals + [""] * (2 - len(vals))
        home = parse_number(vals[0])
        away = parse_number(vals[1])
        if home is None and away is None:
            continue
        if label not in out:
            out[label] = (home, away)
    return out


def stat_key(label: str) -> str:
    if label in LABEL_MAP:
        return LABEL_MAP[label]
    key = re.sub(r"[^a-z0-9]+", "_", label.lower()).strip("_")
    return key or "stat"


def build_rows(stats, match_id):
    team_rows = []
    canonical = {}
    for label, (home, away) in stats.items():
        key = stat_key(label)
        canonical[key] = (home, away)
        if home is not None:
            team_rows.append((match_id, "home", "all", key, home))
        if away is not None:
            team_rows.append((match_id, "away", "all", key, away))

    def get_pair(*keys):
        for k in keys:
            if k in canonical:
                return canonical[k]
        return (None, None)

    xg = get_pair("expected_goals")
    shots = get_pair("total_shots")
    sot = get_pair("ShotsOnTarget")
    corners = get_pair("corners")
    fouls = get_pair("fouls")
    yellow = get_pair("yellow_cards")
    red = get_pair("red_cards")

    def as_int(v):
        return None if v is None else int(round(v))

    match_row = {
        "match_id": match_id,
        "home_shots": as_int(shots[0]),
        "away_shots": as_int(shots[1]),
        "home_shots_on_target": as_int(sot[0]),
        "away_shots_on_target": as_int(sot[1]),
        "home_corners": as_int(corners[0]),
        "away_corners": as_int(corners[1]),
        "home_yellow": as_int(yellow[0]),
        "away_yellow": as_int(yellow[1]),
        "home_red": as_int(red[0]),
        "away_red": as_int(red[1]),
        "home_fouls": as_int(fouls[0]),
        "away_fouls": as_int(fouls[1]),
        "home_xg": xg[0],
        "away_xg": xg[1],
    }
    return match_row, team_rows


def sql_num(v):
    if v is None:
        return "NULL"
    if isinstance(v, int):
        return str(v)
    return repr(float(v))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--html-dir", required=True)
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()

    manifest = json.load(open(args.manifest, encoding="utf-8"))
    match_rows = []
    team_rows = []
    imported = []
    skipped = []

    for item in manifest:
        mid = item["match_id"]
        fn = os.path.join(args.html_dir, mid + ".html")
        if not os.path.exists(fn) or os.path.getsize(fn) < 100_000:
            skipped.append((mid, "missing_or_small_file"))
            continue
        html_text = open(fn, encoding="utf-8", errors="ignore").read()
        if "The requested page can't be displayed" in html_text or "<title>" not in html_text:
            skipped.append((mid, "error_page"))
            continue
        stats = parse_flashscore_stats(html_text)
        if not stats:
            skipped.append((mid, "no_stats"))
            continue
        match_row, rows = build_rows(stats, mid)
        if match_row["home_xg"] is None and match_row["away_xg"] is None:
            skipped.append((mid, "no_xg"))
            continue
        match_rows.append(match_row)
        team_rows.extend(rows)
        imported.append((mid, item.get("stats_url"), len(rows), match_row["home_xg"], match_row["away_xg"]))

    print(json.dumps({
        "manifest": len(manifest),
        "imported": len(imported),
        "skipped": len(skipped),
        "team_stat_rows": len(team_rows),
        "skipped_sample": skipped[:20],
    }, ensure_ascii=False))

    if not args.apply:
        return 0
    if not imported:
        print("Nincs importálható meccs.", file=sys.stderr)
        return 1

    db = os.environ.get("DATABASE_URL")
    if not db:
        print("DATABASE_URL hiányzik", file=sys.stderr)
        return 1

    now = datetime.now(timezone.utc).isoformat()
    sql_parts = ["BEGIN;"]
    sql_parts.append(
        "INSERT INTO ops.source (id, code, display_name, identity_mode) "
        "VALUES (gen_random_uuid(), 'flashscore', 'FlashScore (renderelt oldal)', 'fail_closed') "
        "ON CONFLICT (code) DO NOTHING;"
    )
    sql_parts.append(f"""
CREATE TABLE IF NOT EXISTS {AUDIT_TABLE} (
  match_id uuid PRIMARY KEY,
  source_code text NOT NULL DEFAULT 'flashscore',
  stats_url text,
  team_stat_rows integer NOT NULL DEFAULT 0,
  home_xg numeric,
  away_xg numeric,
  imported_at timestamptz NOT NULL DEFAULT now()
);""")

    # match_stats upsert
    vals = []
    for r in match_rows:
        vals.append("(" + ",".join([
            "'" + r["match_id"] + "'::uuid",
            sql_num(r["home_shots"]),
            sql_num(r["away_shots"]),
            sql_num(r["home_shots_on_target"]),
            sql_num(r["away_shots_on_target"]),
            sql_num(r["home_corners"]),
            sql_num(r["away_corners"]),
            sql_num(r["home_yellow"]),
            sql_num(r["away_yellow"]),
            sql_num(r["home_red"]),
            sql_num(r["away_red"]),
            sql_num(r["home_fouls"]),
            sql_num(r["away_fouls"]),
            sql_num(r["home_xg"]),
            sql_num(r["away_xg"]),
        ]) + ")")
    sql_parts.append(f"""
INSERT INTO fact.match_stats
 (match_id, source_id, captured_at, home_shots, away_shots,
  home_shots_on_target, away_shots_on_target, home_corners, away_corners,
  home_yellow, away_yellow, home_red, away_red, home_fouls, away_fouls,
  home_xg, away_xg)
SELECT v.match_id::uuid, (SELECT id FROM ops.source WHERE code = '{SOURCE_CODE}'), '{now}'::timestamptz,
       v.home_shots::integer, v.away_shots::integer,
       v.home_shots_on_target::integer, v.away_shots_on_target::integer,
       v.home_corners::integer, v.away_corners::integer,
       v.home_yellow::integer, v.away_yellow::integer,
       v.home_red::integer, v.away_red::integer,
       v.home_fouls::integer, v.away_fouls::integer,
       v.home_xg::numeric, v.away_xg::numeric
FROM (VALUES {",".join(vals)}) AS v(match_id, home_shots, away_shots, home_shots_on_target,
    away_shots_on_target, home_corners, away_corners, home_yellow, away_yellow,
    home_red, away_red, home_fouls, away_fouls, home_xg, away_xg)
ON CONFLICT (match_id, source_id) DO UPDATE SET
  captured_at = EXCLUDED.captured_at,
  home_shots = EXCLUDED.home_shots, away_shots = EXCLUDED.away_shots,
  home_shots_on_target = EXCLUDED.home_shots_on_target, away_shots_on_target = EXCLUDED.away_shots_on_target,
  home_corners = EXCLUDED.home_corners, away_corners = EXCLUDED.away_corners,
  home_yellow = EXCLUDED.home_yellow, away_yellow = EXCLUDED.away_yellow,
  home_red = EXCLUDED.home_red, away_red = EXCLUDED.away_red,
  home_fouls = EXCLUDED.home_fouls, away_fouls = EXCLUDED.away_fouls,
  home_xg = EXCLUDED.home_xg, away_xg = EXCLUDED.away_xg;
""")

    # team_stats upsert in batches to keep statements manageable
    chunk = 4000
    for i in range(0, len(team_rows), chunk):
        part = team_rows[i:i + chunk]
        tv = ",".join(
            "('" + mid + "'::uuid,'" + side + "','" + period + "','" + key + "'," + sql_num(val) + ")"
            for mid, side, period, key, val in part
        )
        sql_parts.append(f"""
INSERT INTO fact.match_team_stats
 (match_id, source_id, captured_at, side, period, stat_key, value)
SELECT v.match_id::uuid, (SELECT id FROM ops.source WHERE code = '{SOURCE_CODE}'), '{now}'::timestamptz,
       v.side::text, v.period::text, v.stat_key::text, v.value::numeric
FROM (VALUES {tv}) AS v(match_id, side, period, stat_key, value)
ON CONFLICT (match_id, source_id, side, period, stat_key) DO UPDATE SET
  captured_at = EXCLUDED.captured_at, value = EXCLUDED.value;
""")

    if imported:
        audit_vals = ",".join(
            "('" + mid + "','" + (url or "").replace("'", "''") + "'," + str(rows) + "," +
            sql_num(hx) + "," + sql_num(ax) + ")"
            for mid, url, rows, hx, ax in imported
        )
        sql_parts.append(f"""
INSERT INTO {AUDIT_TABLE} (match_id, stats_url, team_stat_rows, home_xg, away_xg)
VALUES {audit_vals}
ON CONFLICT (match_id) DO UPDATE SET
  stats_url = EXCLUDED.stats_url,
  team_stat_rows = EXCLUDED.team_stat_rows,
  home_xg = EXCLUDED.home_xg,
  away_xg = EXCLUDED.away_xg,
  imported_at = EXCLUDED.imported_at;""")
        sql_parts.append(f"""
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
VALUES (gen_random_uuid(), 'cli', 'flashscore_stats_import', 'system', '00000000-0000-0000-0000-000000000000',
 jsonb_build_object('policy','flashscore-primera-stats-20261217','source','FlashScore rendered match stats pages',
   'matches_imported',{len(imported)},'match_stats_rows',{len(match_rows)},'team_stats_rows',{len(team_rows)}));""")
    sql_parts.append("COMMIT;")

    with tempfile.NamedTemporaryFile("w", suffix=".sql", delete=False) as tmp:
        tmp.write("\n".join(sql_parts))
        sql_path = tmp.name
    try:
        res = subprocess.run([PSQL, db, "-v", "ON_ERROR_STOP=1", "-f", sql_path], text=True, capture_output=True)
        if res.returncode != 0:
            print(res.stdout[-3000:], file=sys.stderr)
            print(res.stderr[-3000:], file=sys.stderr)
            return res.returncode
        print(res.stdout[-1500:])
    finally:
        os.unlink(sql_path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
