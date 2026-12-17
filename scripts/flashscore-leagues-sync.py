#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Több jelentős liga napi FlashScore eredmény + xG/csapatstatisztika szinkron.

A scripts/flashscore-leagues.json konfigurációban felsorolt ligákhoz a
FlashScore renderelt eredményoldaláról beolvassa a legutóbbi lezárt
eredményeket, pótolja a DB scheduled sorait API-edittel, majd a még
FlashScore xG/statisztika nélküli lezárt meccsekhez letölti a
/summary/stats/?mid=... oldalt és a scripts/import-flashscore-stats.py-val
importálja. Naponta egyszer fut markerrel; --force és --full opciók kézi
backfillhez valók.
"""

import argparse
import concurrent.futures
import datetime
import difflib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unicodedata
import urllib.error
import urllib.request
from pathlib import Path
from zoneinfo import ZoneInfo

REPO = Path(__file__).resolve().parent.parent
PSQL = "/opt/homebrew/bin/psql" if os.path.exists("/opt/homebrew/bin/psql") else "psql"
LOG_DIR = Path.home() / "Library/Logs/FootballAppV2"
RUNTIME = Path.home() / "Library/Application Support/FootballAppV2/runtime.json"
OBSCURA = os.path.expanduser(
    "~/Library/Application Support/FootballAppV2/agent/bin/obscura"
)
BUDAPEST = ZoneInfo("Europe/Budapest")


def load_env():
    if os.environ.get("DATABASE_URL"):
        return
    p = REPO / ".env"
    if not p.exists():
        return
    for raw in p.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        if line.startswith("export "):
            line = line[7:].strip()
        k, v = line.split("=", 1)
        os.environ.setdefault(k.strip(), v.strip().strip('"').strip("'"))


def log(msg):
    print(
        f"[flashscore-leagues {datetime.datetime.now().strftime('%H:%M:%S')}] {msg}",
        flush=True,
    )


def psql(sql, timeout=60):
    db = os.environ.get("DATABASE_URL")
    if not db:
        raise RuntimeError("DATABASE_URL hiányzik")
    res = subprocess.run(
        [PSQL, db, "-X", "-q", "-tA", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-c", sql],
        capture_output=True,
        text=True,
        timeout=timeout,
    )
    if res.returncode != 0:
        raise RuntimeError(res.stderr.strip()[:400])
    return res.stdout


def fold(s):
    s = (
        unicodedata.normalize("NFKD", s or "")
        .encode("ascii", "ignore")
        .decode()
        .lower()
    )
    return " ".join(re.sub(r"[^a-z0-9]+", " ", s).split())


def sim(a, b):
    fa, fb = fold(a), fold(b)
    if not fa or not fb:
        return 0.0
    if fa == fb:
        return 1.0
    if fa in fb or fb in fa:
        return 0.92
    return difflib.SequenceMatcher(None, fa, fb).ratio()


def api_edit(match_id, payload):
    if not RUNTIME.exists():
        return False, "runtime.json hiányzik"
    try:
        rt = json.loads(RUNTIME.read_text(encoding="utf-8"))
        port, token = rt["port"], rt.get("ops_token")
        urllib.request.urlopen(
            urllib.request.Request(f"http://127.0.0.1:{port}/v1/health"), timeout=4
        ).read()
        req = urllib.request.Request(
            f"http://127.0.0.1:{port}/v1/match/{match_id}/edit",
            data=json.dumps(payload).encode("utf-8"),
            headers={
                "Authorization": "Bearer " + token,
                "Content-Type": "application/json",
            },
            method="PUT",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            return True, json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        return False, f"HTTP {e.code}: {e.read().decode('utf-8', 'ignore')[:220]}"
    except Exception as e:
        return False, str(e)[:220]


def fetch_obscura(url, out_path, wait=5, timeout=45, js=None):
    if not os.path.exists(OBSCURA):
        return False
    cmd = [
        OBSCURA,
        "--obey-robots",
        "fetch",
        "--dump",
        "html",
        "--wait",
        str(wait),
        "--timeout",
        str(timeout),
    ]
    if js:
        cmd += ["-e", js]
    cmd += ["-o", str(out_path), url]
    try:
        subprocess.run(cmd, capture_output=True, text=True, timeout=timeout + 20)
        return os.path.exists(out_path) and os.path.getsize(out_path) > 100000
    except Exception as e:
        log(f"Obscura hiba {url}: {str(e)[:120]}")
        return False


def parse_results(html_text):
    events = []
    for p in re.split(r'(?=<div id="g_)', html_text)[1:]:
        if "event__match" not in p[:500]:
            continue
        hm = re.search(
            r'event__homeParticipant.*?class="[^"]*wcl-name[^"]*"[^>]*>([^<]*)</span>',
            p,
            re.S,
        )
        am = re.search(
            r'event__awayParticipant.*?class="[^"]*wcl-name[^"]*"[^>]*>([^<]*)</span>',
            p,
            re.S,
        )
        sh = re.search(r"event__score--home[^>]*>([^<]*)<", p)
        sa = re.search(r"event__score--away[^>]*>([^<]*)<", p)
        dm = re.search(r"event__stageTime[^>]*>(.*?)</span>\s*</span>", p, re.S)
        dtxt = (
            re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", dm.group(1))).strip()
            if dm
            else ""
        )
        href = re.search(r'href="(https://www\.flashscore\.com/match/[^"]+)"', p)
        if not (hm and am and sh and sa and href):
            continue
        hs, as_ = sh.group(1).strip(), sa.group(1).strip()
        if not (hs.isdigit() and as_.isdigit()):
            continue
        m = re.search(r"(\d{1,2})\.(\d{1,2})\.\s*(\d{1,2}):(\d{2})", dtxt)
        if not m:
            continue
        day, mon, hh, mm = map(int, m.groups())
        year = 2026 if mon >= 7 else 2027
        try:
            local = datetime.datetime(year, mon, day, hh, mm, tzinfo=BUDAPEST)
        except ValueError:
            continue
        events.append(
            {
                "fs_home": hm.group(1).strip(),
                "fs_away": am.group(1).strip(),
                "hs": int(hs),
                "as": int(as_),
                "utc": local.astimezone(datetime.timezone.utc),
                "fs_date": dtxt,
                "stats_url": re.sub(
                    r"/(\?mid=.*)$", r"/summary/stats/\1", href.group(1)
                ),
            }
        )
    return events


def resolve_name(fs_name, db_names, aliases):
    if fs_name in aliases:
        target = aliases[fs_name]
        if target in db_names:
            return {target}
        return {target}
    exact = {d for d in db_names if fold(d) == fold(fs_name)}
    if exact:
        return exact
    cands = sorted(((sim(fs_name, d), d) for d in db_names), reverse=True)
    if (
        cands
        and cands[0][0] >= 0.90
        and (len(cands) == 1 or cands[0][0] - cands[1][0] >= 0.05)
    ):
        return {cands[0][1]}
    return set()


def load_db_rows(comp, cc):
    out = psql(f"""
        SELECT m.id, he.canonical_name, ae.canonical_name, m.status,
               COALESCE(r.home_ft::text,''), COALESCE(r.away_ft::text,'')
        FROM core.match m
        JOIN core.competition c ON c.id = m.competition_id AND c.name = '{comp}'
        JOIN core.country co ON co.id = c.country_id AND co.code = '{cc}'
        JOIN core.season s ON s.id = m.season_id AND s.label = '2026/27'
        JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
        JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
        LEFT JOIN core.match_result r ON r.match_id = m.id
        WHERE m.status <> 'canceled'
    """).splitlines()
    rows = []
    for line in out:
        p = line.split("\t")
        if len(p) >= 6:
            rows.append(
                {
                    "id": p[0],
                    "home": p[1],
                    "away": p[2],
                    "status": p[3],
                    "hs": p[4],
                    "as": p[5],
                }
            )
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--full", action="store_true")
    ap.add_argument("--config", default=str(REPO / "scripts/flashscore-leagues.json"))
    ap.add_argument("--only", default="")
    ap.add_argument(
        "--since",
        default="",
        help="csak ettől az UTC naptól (YYYY-MM-DD) importál stats/xG manifestet",
    )
    args = ap.parse_args()
    since_date = datetime.date.fromisoformat(args.since) if args.since else None
    load_env()
    today = datetime.datetime.now(BUDAPEST).date().isoformat()
    marker = LOG_DIR / f".research-maint-flashscore-leagues-{today}.done"
    if marker.exists() and not args.force:
        print(
            json.dumps(
                {
                    "date": today,
                    "mode": "apply" if args.apply else "dry-run",
                    "skipped_marker": True,
                },
                ensure_ascii=False,
            )
        )
        return 0
    cfg = json.loads(Path(args.config).read_text(encoding="utf-8"))
    leagues = cfg["leagues"]
    if args.only:
        wanted = {x.strip() for x in args.only.split(",")}
        leagues = [l for l in leagues if l["key"] in wanted]
    tmpdir = Path(tempfile.mkdtemp(prefix="flashscore-leagues-"))
    report = {
        "date": today,
        "mode": "apply" if args.apply else "dry-run",
        "full": args.full,
        "leagues": {},
        "stats_manifest": 0,
        "stats_import_rc": None,
        "warnings": [],
    }
    blocking = []
    try:
        wait = 35 if args.full else 5
        timeout = 70 if args.full else 45
        js = None
        if args.full:
            js = (
                "let n=0; let t=setInterval(()=>{let el=Array.from(document.querySelectorAll('*'))"
                ".find(e=>e.children.length===0 && e.textContent.trim()==='Show more matches');"
                "if(el){el.click(); window.scrollTo(0,document.body.scrollHeight);} if(++n>38) clearInterval(t)},800);"
            )
        jobs = []
        for l in leagues:
            fn = tmpdir / (l["key"] + ".html")
            jobs.append((l, fn, l["results_url"], wait, timeout, js))
        page_ok = {}

        def fetch_one(job):
            l, fn, url, w, t, code = job
            ok = fetch_obscura(url, fn, wait=w, timeout=t, js=code)
            return l["key"], ok

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            for key, ok in ex.map(fetch_one, jobs):
                page_ok[key] = ok
        per_league = {}
        manifest_by_pair = {}
        for l in leagues:
            key = l["key"]
            html_fn = tmpdir / (key + ".html")
            if not page_ok.get(key):
                report["leagues"][key] = {"error": "eredményoldal letöltés sikertelen"}
                continue
            events = parse_results(html_fn.read_text(encoding="utf-8", errors="ignore"))
            rows = load_db_rows(l["db_competition"], l["country_code"])
            db_names = {r["home"] for r in rows} | {r["away"] for r in rows}
            aliases = l.get("aliases") or {}
            name_cache = {}

            def cands(n):
                if n not in name_cache:
                    name_cache[n] = resolve_name(n, db_names, aliases)
                return name_cache[n]

            stats_missing_pairs = set()
            missing_rows = psql(f"""
                SELECT m.id, he.canonical_name, ae.canonical_name
                FROM core.match m
                JOIN core.competition c ON c.id = m.competition_id AND c.name = '{l["db_competition"]}'
                JOIN core.country co ON co.id = c.country_id AND co.code = '{l["country_code"]}'
                JOIN core.season s ON s.id = m.season_id AND s.label = '2026/27'
                JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
                JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
                WHERE m.status = 'finished'
                  AND NOT EXISTS (
                    SELECT 1 FROM fact.match_stats ms JOIN ops.source src ON src.id = ms.source_id
                    WHERE ms.match_id = m.id AND src.code = 'flashscore' AND COALESCE(ms.home_xg, ms.away_xg) IS NOT NULL)
            """).splitlines()
            for line in missing_rows:
                p = line.split("\t")
                if len(p) >= 3:
                    stats_missing_pairs.add((p[1], p[2]))
            actions = []
            warnings = []
            mapped_events = 0
            for ev in events:
                hc, ac = cands(ev["fs_home"]), cands(ev["fs_away"])
                if not hc or not ac:
                    warnings.append(f"nincs névmap: {ev['fs_home']} / {ev['fs_away']}")
                    continue
                matches = [r for r in rows if r["home"] in hc and r["away"] in ac]
                if len(matches) != 1:
                    warnings.append(
                        f"nem egyértelmű DB pár ({len(matches)}): {ev['fs_home']}-{ev['fs_away']}"
                    )
                    continue
                mapped_events += 1
                row = matches[0]
                if row["status"] == "finished" and row["hs"] != "":
                    if (int(row["hs"]), int(row["as"])) != (ev["hs"], ev["as"]):
                        warnings.append(
                            f"eredmény eltérés: {ev['fs_home']}-{ev['fs_away']} DB {row['hs']}-{row['as']} FS {ev['hs']}-{ev['as']}"
                        )
                    elif (row["home"], row["away"]) in stats_missing_pairs and (
                        since_date is None or ev["utc"].date() >= since_date
                    ):
                        manifest_by_pair[
                            (
                                l["db_competition"],
                                l["country_code"],
                                row["home"],
                                row["away"],
                            )
                        ] = {
                            "match_id": row["id"],
                            "home": row["home"],
                            "away": row["away"],
                            "kickoff_utc": ev["utc"].strftime("%Y-%m-%dT%H:%M:%SZ"),
                            "fs_score": [ev["hs"], ev["as"]],
                            "fs_date": ev["fs_date"],
                            "stats_url": ev["stats_url"],
                            "results_href": "",
                        }
                    continue
                if row["status"] not in ("scheduled", "confirmed", "live", "halftime"):
                    continue
                if not args.apply:
                    actions.append(
                        {
                            "match_id": row["id"],
                            "action": "result_dryrun",
                            "teams": f"{ev['fs_home']}-{ev['fs_away']}",
                        }
                    )
                    continue
                payload = {
                    "kickoff_at": ev["utc"].strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "kickoff_precision": "exact",
                    "status": "finished",
                    "home_ft": ev["hs"],
                    "away_ft": ev["as"],
                    "note": f"Auto napi FlashScore {l['db_competition']}: {ev['fs_home']}-{ev['fs_away']} {ev['hs']}-{ev['as']} ({ev['fs_date']} helyi, Europe/Budapest)",
                    "idempotency_key": f"daily-research-{key}:{row['id']}:{ev['utc'].date().isoformat()}",
                }
                ok, resp = api_edit(row["id"], payload)
                if ok:
                    row["status"], row["hs"], row["as"] = (
                        "finished",
                        str(ev["hs"]),
                        str(ev["as"]),
                    )
                    actions.append(
                        {
                            "match_id": row["id"],
                            "action": "result_filled",
                            "state": resp.get("state"),
                            "teams": f"{ev['fs_home']}-{ev['fs_away']}",
                        }
                    )
                    log(
                        f"{key}: eredmény pótolva {ev['fs_home']}-{ev['fs_away']} {ev['hs']}-{ev['as']}"
                    )
                    if (row["home"], row["away"]) in stats_missing_pairs and (
                        since_date is None or ev["utc"].date() >= since_date
                    ):
                        manifest_by_pair[
                            (
                                l["db_competition"],
                                l["country_code"],
                                row["home"],
                                row["away"],
                            )
                        ] = {
                            "match_id": row["id"],
                            "home": row["home"],
                            "away": row["away"],
                            "kickoff_utc": ev["utc"].strftime("%Y-%m-%dT%H:%M:%SZ"),
                            "fs_score": [ev["hs"], ev["as"]],
                            "fs_date": ev["fs_date"],
                            "stats_url": ev["stats_url"],
                            "results_href": "",
                        }
                else:
                    warnings.append(f"API hiba {row['id']}: {resp}")
            per_league[key] = {
                "events": len(events),
                "mapped": mapped_events,
                "missing_stats_total": len(missing_rows),
                "actions": actions,
                "warnings": warnings[:25],
                "warnings_total": len(warnings),
            }
            report["leagues"][key] = per_league[key]
            if warnings:
                for w in warnings[:5]:
                    report["warnings"].append(f"{key}: {w}")
        manifest = list(manifest_by_pair.values())
        report["stats_manifest"] = len(manifest)
        for r in per_league.values():
            report["warnings"].extend([])
        if manifest and args.apply:
            stats_dir = tmpdir / "stats"
            stats_dir.mkdir()

            def fetch_stats(item):
                fn = stats_dir / (item["match_id"] + ".html")
                return item["match_id"], fetch_obscura(
                    item["stats_url"], fn, wait=5, timeout=45
                )

            with concurrent.futures.ThreadPoolExecutor(max_workers=5) as ex:
                fetched = list(ex.map(fetch_stats, manifest))
            failed = [mid for mid, ok in fetched if not ok]
            if failed:
                report["warnings"].append(
                    f"stats HTML letöltés sikertelen: {len(failed)}"
                )
                blocking.append("stats_html")
            mpath = tmpdir / "manifest.json"
            mpath.write_text(
                json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8"
            )
            imp = subprocess.run(
                [
                    sys.executable,
                    str(REPO / "scripts/import-flashscore-stats.py"),
                    "--manifest",
                    str(mpath),
                    "--html-dir",
                    str(stats_dir),
                    "--apply",
                ],
                capture_output=True,
                text=True,
                timeout=900,
            )
            report["stats_import_rc"] = imp.returncode
            tail = (
                imp.stdout.strip().splitlines()[-1]
                if imp.stdout.strip()
                else imp.stderr.strip()[:300]
            )
            log("stats import: " + tail)
            if imp.returncode == 0:
                try:
                    s = json.loads(tail)
                    if s.get("imported", 0) < len(manifest):
                        report["warnings"].append(
                            f"stats részleges: {s.get('imported')}/{len(manifest)}"
                        )
                        report["stats_import_rc"] = 1
                        blocking.append("stats_partial")
                except Exception:
                    pass
        if args.apply and report["stats_import_rc"] in (None, 0) and not blocking:
            LOG_DIR.mkdir(parents=True, exist_ok=True)
            marker.write_text(
                json.dumps(
                    {"date": today, "stats_manifest": len(manifest)}, ensure_ascii=False
                )
                + "\n",
                encoding="utf-8",
            )
        out = LOG_DIR / "flashscore-leagues-last.json"
        try:
            out.write_text(
                json.dumps(report, ensure_ascii=False, indent=1) + "\n",
                encoding="utf-8",
            )
        except Exception:
            pass
        print(json.dumps(report, ensure_ascii=False))
        ok = (not args.apply) or (
            report["stats_import_rc"] in (None, 0) and not blocking
        )
        return 0 if ok else 1
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
