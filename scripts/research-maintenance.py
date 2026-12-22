#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Napi automatikus research karbantartás (a meglévő órás research-sync-ből hívva).

Két ingyenes, auditált hiánypótló lépést futtat:

1) Lejárt, scheduled, eredmény nélküli meccsek pótlása a LiveScore nyilvános napi
   feedjéből (`prod-cdn-mev-api.livescore.com`, nincs API-kulcs). Csak szigorú,
   egyértelmű csapatnév-egyezést és azonos hazai/vendég orientációt fogad el;
   az eredményt a daemon `PUT /v1/match/{id}/edit` végpontján keresztül írja
   (observation + provenance + audit + reverify). Ha egy meccshez 4 napon belül
   már van lezárt azonos páros, nem ír (duplikátumvédelem).

2) Primera Federación 2026/27 napi FlashScore szinkron: a két csoport
   eredményoldaláról pótolja az új lezárt eredményeket, majd az új meccsekhez
   a FlashScore statisztika aloldaláról xG-t és csapatstatisztikát importál a
   `scripts/import-flashscore-stats.py` scripttel. Alapból naponta egyszer fut
   (marker fájl); a lejárt eredmények LiveScore-os pótlása viszont óránként
   ellenőriz, és csak akkor hálózatozik, ha tényleg van stale meccs.

Használat:
  scripts/research-maintenance.py             # dry-run
  scripts/research-maintenance.py --apply     # ír + auditál
  scripts/research-maintenance.py --apply --force-primera --primera-full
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
OBSCURA = os.path.expanduser("~/Library/Application Support/FootballAppV2/agent/bin/obscura")
BUDAPEST = ZoneInfo("Europe/Budapest")
UA = {"User-Agent": "Mozilla/5.0 (football-app-v2 research maintenance)"}
LIVE_URL = "https://prod-cdn-mev-api.livescore.com/v1/api/app/date/soccer/{ymd}/0?countryCode=HU&locale=en"

PRIMERA_TEAM_MAP = {
    "UD Logrones": "UD Logroñés", "R. Union": "Real Unión", "Ponferradina": "Ponferradina",
    "Ath Bilbao B": "Athletic Club II", "Cacereno": "Cacereno", "CD Coria": "CD Coria",
    "Cultural Leonesa": "Cultural Leonesa", "Real Aviles": "Real Avilés",
    "UD Ourense": "UD Ourense", "Dep. Fabril": "RC Deportivo Fabril", "Lugo": "Lugo",
    "Barakaldo": "Barakaldo", "Racing Club Ferrol": "Racing de Ferrol", "Zamora": "Zamora",
    "Arenas Getxo": "Arenas Getxo", "Unionistas": "Unionistas de Salamanca",
    "AD Merida": "Mérida UD", "CD Extremadura": "CD Extremadura 1924",
    "Pontevedra": "Pontevedra", "Mirandes": "Mirandés", "Atl. Madrid B": "Atlético Madrileño",
    "Algeciras": "Algeciras", "UD Ibiza": "Ibiza", "Murcia": "Real Murcia",
    "Alcorcon": "Alcorcón", "Rayo Majadahonda": "Rayo Majadahonda", "Zaragoza": "Real Zaragoza",
    "Hercules": "Hercules", "Jaen": "Real Jaén", "Torremolinos": "Juventud Torremolinos CF",
    "Teruel": "CD Teruel", "FC Cartagena SAD": "FC Cartagena", "Antequera": "Antequera CF",
    "Aguilas FC": "CDA Aguilas FC", "Huesca": "Huesca", "Real Madrid B": "Real Madrid Castilla",
    "CE Europa": "Europa", "Gimnastic": "Gimnàstic Tarragona", "Villarreal B": "Villarreal B",
    "Sant Andreu": "Sant Andreu",
}


def load_env():
    if os.environ.get("DATABASE_URL"):
        return
    env_path = REPO / ".env"
    if not env_path.exists():
        return
    for raw in env_path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        if line.startswith("export "):
            line = line[7:].strip()
        k, v = line.split("=", 1)
        k = k.strip()
        v = v.strip().strip('"').strip("'")
        if k and k not in os.environ:
            os.environ[k] = v


def log(msg):
    ts = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    print(f"[research-maint {ts}] {msg}", flush=True)


def psql(sql, timeout=60):
    db = os.environ.get("DATABASE_URL")
    if not db:
        raise RuntimeError("DATABASE_URL hiányzik")
    res = subprocess.run([PSQL, db, "-X", "-q", "-tA", "-F", "\t", "-v", "ON_ERROR_STOP=1", "-c", sql],
                         capture_output=True, text=True, timeout=timeout)
    if res.returncode != 0:
        raise RuntimeError(f"psql hiba: {res.stderr.strip()[:400]}")
    return res.stdout


def fold(s):
    s = unicodedata.normalize("NFKD", s or "").encode("ascii", "ignore").decode().lower()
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


def api_ready():
    if not RUNTIME.exists():
        return None
    try:
        rt = json.loads(RUNTIME.read_text(encoding="utf-8"))
        port = rt["port"]
        req = urllib.request.Request(f"http://127.0.0.1:{port}/v1/health")
        urllib.request.urlopen(req, timeout=4).read()
        return port, rt.get("ops_token")
    except Exception:
        return None


def api_edit(match_id, payload):
    rt = api_ready()
    if not rt or not rt[1]:
        return False, "daemon/ops token nem elérhető"
    port, token = rt
    try:
        req = urllib.request.Request(
            f"http://127.0.0.1:{port}/v1/match/{match_id}/edit",
            data=json.dumps(payload).encode("utf-8"),
            headers={"Authorization": "Bearer " + token, "Content-Type": "application/json"},
            method="PUT",
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        return True, data
    except urllib.error.HTTPError as e:
        return False, f"HTTP {e.code}: {e.read().decode('utf-8', 'ignore')[:240]}"
    except Exception as e:
        return False, str(e)[:240]


# ---------------------------------------------------------------- LiveScore stale pass

def fetch_livescore_day(date_str):
    ymd = date_str.replace("-", "")
    url = LIVE_URL.format(ymd=ymd)
    try:
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=25) as r:
            raw = json.loads(r.read().decode("utf-8"))
    except Exception as e:
        log(f"LiveScore feed hiba {date_str}: {str(e)[:160]}")
        return []
    events = []
    for st in raw.get("Stages") or []:
        comp = st.get("CompN") or st.get("Snm") or ""
        cc = st.get("Ccd") or st.get("Cnm") or ""
        for ev in st.get("Events") or []:
            try:
                if int(ev.get("Esid") or 0) not in (6, 13):
                    continue
                hs, as_ = int(ev.get("Tr1")), int(ev.get("Tr2"))
            except (TypeError, ValueError):
                continue
            t1, t2 = (ev.get("T1") or [{}]), (ev.get("T2") or [{}])
            home = (t1[0].get("Nm") if t1 else None) or ""
            away = (t2[0].get("Nm") if t2 else None) or ""
            esd = str(ev.get("Esd") or "")
            if not home or not away or not re.match(r"^\d{14}$", esd):
                continue
            utc = datetime.datetime.strptime(esd, "%Y%m%d%H%M%S").replace(tzinfo=datetime.timezone.utc)
            events.append({
                "eid": str(ev.get("Eid")), "home": home, "away": away, "hs": hs, "as": as_,
                "utc": utc, "comp": comp, "cc": cc,
                "url": f"https://www.livescore.com/en/football/match/{ev.get('Eid')}/",
            })
    return events


def stale_results_pass(apply, report):
    rows = psql("""
        SELECT m.id, m.competition_id, m.season_id, m.home_team_id, m.away_team_id,
               c.name, COALESCE(co.code,''), he.canonical_name, ae.canonical_name,
               to_char(m.kickoff_at AT TIME ZONE 'UTC','YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')
        FROM core.match m
        JOIN core.competition c ON c.id = m.competition_id
        LEFT JOIN core.country co ON co.id = c.country_id
        JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
        JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
        WHERE m.status = 'scheduled' AND m.kickoff_at < now() - interval '3 hours'
          AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
          AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id AND h.reason = 'S317_unresolved_result')
        ORDER BY m.kickoff_at
    """).splitlines()
    stale = []
    for line in rows:
        if not line.strip():
            continue
        p = line.split("\t")
        if len(p) >= 10:
            stale.append({
                "id": p[0], "comp_id": p[1], "season_id": p[2], "home_id": p[3], "away_id": p[4],
                "comp": p[5], "cc": p[6], "home": p[7], "away": p[8],
                "kickoff": datetime.datetime.fromisoformat(p[9].replace("Z", "+00:00")),
            })
    report["stale_found"] = len(stale)
    if not stale:
        log("stale scheduled eredmény nincs — LiveScore lépés kihagyva")
        return 0
    log(f"stale scheduled találat: {len(stale)} — LiveScore napi feedek lekérése")
    today = datetime.datetime.now(datetime.timezone.utc).date()
    feed_dates = set()
    for s in stale:
        d = s["kickoff"].date()
        for delta in range(-7, 8):
            dd = d + datetime.timedelta(days=delta)
            if datetime.date(2026, 1, 1) <= dd <= today + datetime.timedelta(days=1):
                feed_dates.add(dd)
    events = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
        for evs in ex.map(fetch_livescore_day, sorted(x.isoformat() for x in feed_dates)):
            events.extend(evs)
    # dedupe event id
    uniq = {}
    for e in events:
        uniq[e["eid"]] = e
    events = list(uniq.values())
    log(f"LiveScore feedek: {len(feed_dates)} nap, {len(events)} lezárt esemény")
    filled = 0
    unresolved = []
    for s in stale:
        cands = []
        for ev in events:
            if abs((ev["utc"].date() - s["kickoff"].date()).days) > 10:
                continue
            sh, sa = sim(s["home"], ev["home"]), sim(s["away"], ev["away"])
            if sh >= 0.82 and sa >= 0.82:
                cands.append((sh + sa, sh, sa, ev))
        cands.sort(key=lambda x: x[0], reverse=True)
        if not cands:
            unresolved.append((s["id"], "nincs LiveScore találat"))
            continue
        top = cands[0]
        if len(cands) > 1 and top[0] - cands[1][0] < 0.08:
            unresolved.append((s["id"], "nem egyértelmű LiveScore találat"))
            continue
        ev = top[3]
        # duplicate guard: same competition/season/pair finished within +/-4 days
        dup_sql = f"""
            SELECT count(*) FROM core.match m JOIN core.match_result r ON r.match_id = m.id
            WHERE m.id <> '{s['id']}' AND m.competition_id = '{s['comp_id']}' AND m.season_id = '{s['season_id']}'
              AND LEAST(m.home_team_id, m.away_team_id) = LEAST('{s['home_id']}'::uuid, '{s['away_id']}'::uuid)
              AND GREATEST(m.home_team_id, m.away_team_id) = GREATEST('{s['home_id']}'::uuid, '{s['away_id']}'::uuid)
              AND m.status IN ('finished','awarded')
              AND abs(extract(epoch from (m.kickoff_at - '{ev['utc'].isoformat()}'::timestamptz))) <= 4*86400
        """
        try:
            if int(psql(dup_sql).strip() or "0") > 0:
                unresolved.append((s["id"], "duplikátumvédelem: 4 napon belül már lezárt azonos páros"))
                continue
        except Exception as e:
            unresolved.append((s["id"], f"duplikátumellenőrzés hiba: {str(e)[:80]}"))
            continue
        if not apply:
            log(f"dry-run: {s['comp']} {s['home']}-{s['away']} -> {ev['home']}-{ev['away']} {ev['hs']}-{ev['as']} ({ev['utc'].isoformat()})")
            filled += 1
            continue
        payload = {
            "kickoff_at": ev["utc"].strftime("%Y-%m-%dT%H:%M:%SZ"),
            "kickoff_precision": "exact", "status": "finished",
            "home_ft": ev["hs"], "away_ft": ev["as"],
            "note": f"Auto napi LiveScore eredménypótlás: {ev['home']}-{ev['away']} {ev['hs']}-{ev['as']} (LiveScore event {ev['eid']}, {ev['comp']}; {ev['url']})",
            "idempotency_key": f"daily-research-livescore:{s['id']}:{ev['eid']}",
        }
        ok, resp = api_edit(s["id"], payload)
        if ok:
            filled += 1
            log(f"pótolva {s['comp']} {s['home']}-{s['away']} {ev['hs']}-{ev['as']} ({resp.get('state')})")
        else:
            unresolved.append((s["id"], f"API hiba: {resp}"))
    report["stale_filled"] = filled
    report["stale_unresolved"] = [{"match_id": mid, "reason": why} for mid, why in unresolved]
    if unresolved:
        log(f"stale unresolved: {len(unresolved)} (részletek a jelentésben)")
    return 0


# ------------------------------------------------------- S317 hold (>48h, nincs eredmény)

def auto_hold_stale_pass(apply, report):
    """48 óránál régebbi, scheduled, eredmény nélküli sorok S317_unresolved_result
    editorial holdja (audit eventtel).

    MIÉRT: a konvenció (S317b) szerint az ilyen sor nem postponed és nem kap
    kitalált eredményt — hold + withheld gate jár rá, hogy a napi
    „lejárt, scheduled, eredmény nélkül" és az open_past mutató ne számolja
    örökre nyitottként. Eddig ez minden alkalommal kézi, auditált SQL volt
    (2026-12-19, 12-20, 12-22); ez a lépés automatizálja ugyanazt.

    FELTÉTEL: 48h-nál régebbi, status='scheduled', nincs match_result, még
    nincs S317 hold. A hold nem írja át a core.match sort.
    """
    rows = psql("""
        SELECT m.id,
               format('%s–%s (%s, %s): 48 óránál régebbi scheduled, nincs hitelesített eredmény (S317 auto hold).',
                      he.canonical_name, ae.canonical_name, c.name,
                      to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest','YYYY-MM-DD HH24:MI'))
        FROM core.match m
        JOIN core.competition c ON c.id = m.competition_id
        JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
        JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
        WHERE m.status = 'scheduled' AND m.kickoff_at < now() - interval '48 hours'
          AND m.kickoff_at >= now() - interval '30 days'
          AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
          AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id)
        ORDER BY m.kickoff_at
    """).splitlines()
    targets = [(l.split("\t")[0], l.split("\t", 1)[1].replace("'", "''")) for l in rows if l.count("\t") >= 1]
    report["auto_hold_candidates"] = len(targets)
    if not targets:
        return 0
    if not apply:
        log(f"auto-hold dry-run: {len(targets)} sor kapna S317 holdot")
        return 0
    values = ",".join(f"('{mid}'::uuid,'{note}')" for mid, note in targets)
    psql(f"""
        WITH t(match_id, note) AS (VALUES {values}),
        ins AS (
            INSERT INTO ops.editorial_hold (match_id, reason, note, created_at)
            SELECT match_id, 'S317_unresolved_result', note, now() FROM t
            ON CONFLICT (match_id) DO NOTHING
            RETURNING match_id
        )
        INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
        SELECT gen_random_uuid(), 'script', 'match_editorial_hold', 'match', i.match_id,
               jsonb_build_object('policy','auto-s317-hold','batch','auto-s317-hold',
                                  'reason','S317_unresolved_result',
                                  'source_note', (SELECT note FROM t WHERE t.match_id = i.match_id)),
               now()
          FROM ins i
    """)
    report["auto_hold_applied"] = len(targets)
    log(f"auto-hold: {len(targets)} sor S317 hold alá téve")
    return 0


# ---------------------------------------------------------------- Primera FlashScore pass

def fetch_obscura(url, out_path, wait=5, timeout=45, js=None):
    if not os.path.exists(OBSCURA):
        return False
    cmd = [OBSCURA, "--obey-robots", "fetch", "--dump", "html", "--wait", str(wait), "--timeout", str(timeout)]
    if js:
        cmd += ["-e", js]
    cmd += ["-o", str(out_path), url]
    try:
        subprocess.run(cmd, capture_output=True, text=True, timeout=timeout + 20)
        return os.path.exists(out_path) and os.path.getsize(out_path) > 100000
    except Exception as e:
        log(f"Obscura hiba {url}: {str(e)[:120]}")
        return False


def parse_primera_results(html_text):
    events = []
    parts = re.split(r'(?=<div id="g_)', html_text)
    for p in parts[1:]:
        if "event__match" not in p[:500]:
            continue
        hm = re.search(r'event__homeParticipant.*?class="[^"]*wcl-name[^"]*"[^>]*>([^<]*)</span>', p, re.S)
        am = re.search(r'event__awayParticipant.*?class="[^"]*wcl-name[^"]*"[^>]*>([^<]*)</span>', p, re.S)
        sh = re.search(r'event__score--home[^>]*>([^<]*)<', p)
        sa = re.search(r'event__score--away[^>]*>([^<]*)<', p)
        dm = re.search(r'event__stageTime[^>]*>(.*?)</span>\s*</span>', p, re.S)
        dtxt = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", dm.group(1))).strip() if dm else ""
        href = re.search(r'href="(https://www\.flashscore\.com/match/[^"]+)"', p)
        if not (hm and am and sh and sa and href):
            continue
        hs, as_ = sh.group(1).strip(), sa.group(1).strip()
        if not (hs.isdigit() and as_.isdigit()):
            continue
        fs_home, fs_away = hm.group(1).strip(), am.group(1).strip()
        home, away = PRIMERA_TEAM_MAP.get(fs_home), PRIMERA_TEAM_MAP.get(fs_away)
        if not home or not away:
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
        utc = local.astimezone(datetime.timezone.utc)
        stats_url = re.sub(r"/(\?mid=.*)$", r"/summary/stats/\1", href.group(1))
        events.append({
            "home": home, "away": away, "hs": int(hs), "as": int(as_),
            "utc": utc, "stats_url": stats_url, "fs_date": dtxt,
        })
    return events


def primera_pass(apply, report, force=False, full=False):
    today = datetime.datetime.now(BUDAPEST).date().isoformat()
    marker = LOG_DIR / f".research-maint-primera-{today}.done"
    report["primera"] = {"date": today, "skipped_marker": False, "actions": [], "warnings": [], "stats_manifest": 0, "stats_import_rc": None}
    if marker.exists() and not force:
        report["primera"]["skipped_marker"] = True
        log("Primera FlashScore szinkron ma már lefutott — kihagyva (marker)")
        return 0
    if not os.path.exists(OBSCURA):
        report["primera"]["warnings"].append("Obscura bináris nem található")
        log("Primera szinkron: Obscura nem található, kihagyva")
        return 0
    tmpdir = Path(tempfile.mkdtemp(prefix="research-maint-primera-"))
    try:
        wait = 35 if full else 5
        timeout = 70 if full else 45
        js = None
        if full:
            js = ("let n=0; let t=setInterval(()=>{let el=Array.from(document.querySelectorAll('*'))"
                  ".find(e=>e.children.length===0 && e.textContent.trim()==='Show more matches');"
                  "if(el){el.click(); window.scrollTo(0,document.body.scrollHeight);} if(++n>38) clearInterval(t)},800);")
        html_files = {}
        def fetch_group(g):
            fn = tmpdir / f"group-{g}.html"
            url = f"https://www.flashscore.com/football/spain/primera-rfef-group-{g}/results/"
            ok = fetch_obscura(url, fn, wait=wait, timeout=timeout, js=js)
            return g, fn if ok else None
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
            for g, fn in ex.map(fetch_group, [1, 2]):
                if fn:
                    html_files[g] = fn
                else:
                    report["primera"]["warnings"].append(f"group {g} eredményoldal letöltése sikertelen")
        events = []
        for g in [1, 2]:
            if g in html_files:
                events.extend(parse_primera_results(html_files[g].read_text(encoding="utf-8", errors="ignore")))
        uniq = {}
        for ev in events:
            uniq[(ev["home"], ev["away"], ev["utc"].date().isoformat())] = ev
        events = list(uniq.values())
        report["primera"]["events"] = len(events)
        log(f"Primera FlashScore eredményoldalak: {len(events)} lezárt esemény")
        db_rows = psql("""
            SELECT m.id, he.canonical_name, ae.canonical_name, m.status,
                   COALESCE(r.home_ft::text,''), COALESCE(r.away_ft::text,'')
            FROM core.match m
            JOIN core.competition c ON c.id = m.competition_id AND c.name = 'Primera Federación'
            JOIN core.country co ON co.id = c.country_id AND co.code = 'ES'
            JOIN core.season s ON s.id = m.season_id AND s.label = '2026/27'
            JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
            JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
            LEFT JOIN core.match_result r ON r.match_id = m.id
            WHERE m.status <> 'canceled'
        """).splitlines()
        by_pair = {}
        for line in db_rows:
            if not line.strip():
                continue
            p = line.split("\t")
            if len(p) >= 6:
                by_pair[(p[1], p[2])] = {"id": p[0], "status": p[3], "hs": p[4], "as": p[5]}
        for ev in events:
            row = by_pair.get((ev["home"], ev["away"]))
            if not row:
                report["primera"]["warnings"].append(f"nincs DB pár: {ev['home']} - {ev['away']}")
                continue
            if row["status"] == "finished" and row["hs"] != "":
                if (int(row["hs"]), int(row["as"])) != (ev["hs"], ev["as"]):
                    report["primera"]["warnings"].append(
                        f"eredmény eltérés (nem írjuk át): {ev['home']}-{ev['away']} DB {row['hs']}-{row['as']} vs FS {ev['hs']}-{ev['as']}")
                continue
            if row["status"] not in ("scheduled", "confirmed", "live", "halftime"):
                continue
            if not apply:
                report["primera"]["actions"].append({"match_id": row["id"], "action": "result_dryrun", "teams": f"{ev['home']}-{ev['away']}"})
                continue
            payload = {
                "kickoff_at": ev["utc"].strftime("%Y-%m-%dT%H:%M:%SZ"),
                "kickoff_precision": "exact", "status": "finished",
                "home_ft": ev["hs"], "away_ft": ev["as"],
                "note": f"Auto napi FlashScore Primera eredmény: {ev['home']}-{ev['away']} {ev['hs']}-{ev['as']} ({ev['fs_date']} helyi, Europe/Budapest)",
                "idempotency_key": f"daily-research-primera-result:{row['id']}:{ev['utc'].date().isoformat()}",
            }
            ok, resp = api_edit(row["id"], payload)
            if ok:
                report["primera"]["actions"].append({"match_id": row["id"], "action": "result_filled", "state": resp.get("state"), "teams": f"{ev['home']}-{ev['away']}"})
                log(f"Primera eredmény pótolva: {ev['home']}-{ev['away']} {ev['hs']}-{ev['as']}")
            else:
                report["primera"]["warnings"].append(f"API hiba {row['id']}: {resp}")

        # Missing stats/xG manifest for finished Primera matches
        missing_rows = psql("""
            SELECT m.id, he.canonical_name, ae.canonical_name
            FROM core.match m
            JOIN core.competition c ON c.id = m.competition_id AND c.name = 'Primera Federación'
            JOIN core.country co ON co.id = c.country_id AND co.code = 'ES'
            JOIN core.season s ON s.id = m.season_id AND s.label = '2026/27'
            JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
            JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
            WHERE m.status = 'finished'
              AND NOT EXISTS (
                SELECT 1 FROM fact.match_stats ms JOIN ops.source src ON src.id = ms.source_id
                WHERE ms.match_id = m.id AND src.code = 'flashscore' AND COALESCE(ms.home_xg, ms.away_xg) IS NOT NULL)
        """).splitlines()
        missing_by_pair = {}
        for line in missing_rows:
            p = line.split("\t")
            if len(p) >= 3:
                missing_by_pair[(p[1], p[2])] = p[0]
        manifest = []
        seen = set()
        for ev in events:
            mid = missing_by_pair.get((ev["home"], ev["away"]))
            if mid and mid not in seen:
                seen.add(mid)
                manifest.append({
                    "match_id": mid, "home": ev["home"], "away": ev["away"],
                    "kickoff_utc": ev["utc"].strftime("%Y-%m-%dT%H:%M:%SZ"),
                    "fs_score": [ev["hs"], ev["as"]], "fs_date": ev["fs_date"],
                    "stats_url": ev["stats_url"], "results_href": "",
                })
        report["primera"]["stats_missing_total"] = len(missing_rows)
        report["primera"]["stats_manifest"] = len(manifest)
        if manifest and apply:
            stats_dir = tmpdir / "stats"
            stats_dir.mkdir()
            def fetch_stats(item):
                fn = stats_dir / (item["match_id"] + ".html")
                ok = fetch_obscura(item["stats_url"], fn, wait=7, timeout=45)
                return item["match_id"], ok
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
                results = list(ex.map(fetch_stats, manifest))
            failed = [mid for mid, ok in results if not ok]
            if failed:
                report["primera"]["warnings"].append(f"stats HTML letöltés sikertelen: {len(failed)}")
            manifest_path = tmpdir / "manifest.json"
            manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
            imp = subprocess.run(
                [sys.executable, str(REPO / "scripts/import-flashscore-stats.py"),
                 "--manifest", str(manifest_path), "--html-dir", str(stats_dir), "--apply"],
                capture_output=True, text=True, timeout=180)
            report["primera"]["stats_import_rc"] = imp.returncode
            log("stats import: " + (imp.stdout.strip().splitlines()[-1] if imp.stdout.strip() else imp.stderr.strip()[:300]))
            if imp.returncode != 0:
                report["primera"]["warnings"].append(f"stats import hiba rc={imp.returncode}")
                return 1
            try:
                summary = json.loads(imp.stdout.strip().splitlines()[-1])
                if summary.get("imported", 0) < len(manifest):
                    report["primera"]["warnings"].append(f"stats részleges: {summary.get('imported')}/{len(manifest)}")
                    return 1
            except Exception:
                pass
        elif manifest and not apply:
            log(f"dry-run: {len(manifest)} Primera meccshez hiányzik FlashScore stats (nem letöltve)")
        if apply:
            LOG_DIR.mkdir(parents=True, exist_ok=True)
            marker.write_text(json.dumps({"date": today, "events": len(events), "stats_manifest": len(manifest)}, ensure_ascii=False) + "\n", encoding="utf-8")
        return 0
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--skip-stale", action="store_true")
    ap.add_argument("--skip-primera", action="store_true")
    ap.add_argument("--force-primera", action="store_true")
    ap.add_argument("--primera-full", action="store_true")
    ap.add_argument("--skip-leagues", action="store_true")
    ap.add_argument("--force-leagues", action="store_true")
    ap.add_argument("--leagues-full", action="store_true")
    args = ap.parse_args()
    load_env()
    LOG_DIR.mkdir(parents=True, exist_ok=True)
    report = {"run_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
              "mode": "apply" if args.apply else "dry-run"}
    rc = 0
    if not args.skip_stale:
        try:
            rc = stale_results_pass(args.apply, report) or rc
        except Exception as e:
            log(f"stale pass hiba: {e}")
            report["stale_error"] = str(e)[:400]
            rc = 1
        try:
            rc = auto_hold_stale_pass(args.apply, report) or rc
        except Exception as e:
            log(f"auto-hold pass hiba: {e}")
            report["auto_hold_error"] = str(e)[:400]
            rc = 1
    if not args.skip_primera:
        try:
            rc = primera_pass(args.apply, report, force=args.force_primera, full=args.primera_full) or rc
        except Exception as e:
            log(f"Primera pass hiba: {e}")
            report["primera_error"] = str(e)[:400]
            rc = 1
    if not args.skip_leagues:
        cmd = [sys.executable, str(REPO / "scripts/flashscore-leagues-sync.py")]
        if args.apply:
            cmd.append("--apply")
        if args.force_leagues:
            cmd.append("--force")
        if args.leagues_full:
            cmd.append("--full")
        try:
            res = subprocess.run(cmd, capture_output=True, text=True, timeout=1800)
            tail = res.stdout.strip().splitlines()[-1] if res.stdout.strip() else ""
            if tail:
                try:
                    d = json.loads(tail)
                    report["flashscore_leagues"] = {
                        "date": d.get("date"), "mode": d.get("mode"),
                        "skipped_marker": d.get("skipped_marker", False),
                        "stats_manifest": d.get("stats_manifest", 0),
                        "stats_import_rc": d.get("stats_import_rc"),
                        "warnings": len(d.get("warnings") or []),
                        "leagues": {k: {"events": v.get("events"), "mapped": v.get("mapped"),
                                        "actions": len(v.get("actions") or []),
                                        "warnings_total": v.get("warnings_total", 0)}
                                    for k, v in (d.get("leagues") or {}).items()},
                    }
                except Exception:
                    report["flashscore_leagues"] = {"stdout_tail": tail[:300]}
            if res.returncode != 0:
                report["flashscore_leagues_error"] = res.stderr.strip()[-300:]
                rc = 1
        except Exception as e:
            log(f"flashscore leagues pass hiba: {e}")
            report["flashscore_leagues_error"] = str(e)[:300]
            rc = 1
    path = LOG_DIR / "research-maintenance-last.json"
    try:
        path.write_text(json.dumps(report, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    except Exception:
        pass
    print(json.dumps(report, ensure_ascii=False))
    return rc


if __name__ == "__main__":
    sys.exit(main())
