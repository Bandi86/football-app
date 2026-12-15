#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Post-import livescore result validator (read-only, 2026-12-14).

Compares v2 `core.match_result` against a FRESH LiveScore day feed (the same
prod-cdn-mev-api endpoint the mcp__livescore tool reads). Never writes the DB:
it emits a JSON report of confirmed score conflicts so a human/agent can apply
an audited correction through PUT /v1/match/{id}/manual-result.

Why fresh: the stored FootballResearch snapshot for 2026-12-12/13 was stale for
several matches (Hyères 2-0 vs live 0-0, Granada 3-1 vs live 0-0, AmaZulu 0-2
vs live 1-0). A validator fed from stale snapshots produces false positives.

Usage:
  set -a && . .env && set +a
  python3 scripts/livescore-result-validator.py --from 2026-12-13 --to 2026-12-13 \
      --out docs/livescore-result-validation-2026-12-13.json [--apply-notes]

Exit: 0 = no conflicts; 2 = conflicts found (report written); 1 = fetch/db error.
"""
import argparse, datetime, difflib, json, os, re, subprocess, sys, unicodedata, urllib.request
from pathlib import Path

LIVE_URL = "https://prod-cdn-mev-api.livescore.com/v1/api/app/date/soccer/{ymd}/0?countryCode=HU&locale=en"
UA = {"User-Agent": "Mozilla/5.0 (football-app-v2 validator)"}
RESULT_STATUS = {6, 13}


def norm(s):
    s = unicodedata.normalize("NFKD", str(s or "")).lower()
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r'[^a-z0-9]+', ' ', s).strip()


def key(s):
    return norm(s).replace(' ', '')


def sim(a, b):
    ka, kb = key(a), key(b)
    if not ka or not kb:
        return 0
    if ka == kb:
        return 1.0
    if ka in kb or kb in ka:
        return 0.94
    return difflib.SequenceMatcher(None, ka, kb).ratio()


def women(s):
    return bool(re.search(r'\b(women|womens|noi|damen|femminile)\b|\(w\)|w\s*$', str(s or ''), re.I))


def youth(s):
    return bool(re.search(r'\b(u\d+|under\s*\d+|youth|primavera|juvenil)\b|\(u\d+\)', str(s or ''), re.I))


def fetch_day(date):
    ymd = date.replace('-', '')
    req = urllib.request.Request(LIVE_URL.format(ymd=ymd), headers=UA)
    with urllib.request.urlopen(req, timeout=30) as r:
        raw = json.loads(r.read().decode())
    out = []
    for st in raw.get('Stages') or []:
        comp = f"{st.get('CompN') or st.get('Snm') or ''} | {st.get('Cnm') or ''}"
        for e in st.get('Events') or []:
            try:
                esid = int(e.get('Esid') or 0)
            except (TypeError, ValueError):
                esid = 0
            if esid not in RESULT_STATUS:
                continue
            t1 = (e.get('T1') or [{}])[0]
            t2 = (e.get('T2') or [{}])[0]
            h, a = t1.get('Nm'), t2.get('Nm')
            try:
                hs, as_ = int(e.get('Tr1')), int(e.get('Tr2'))
            except (TypeError, ValueError):
                continue
            esd = str(e.get('Esd') or '')
            if not re.match(r'^\d{14}$', esd):
                continue
            utc = datetime.datetime.strptime(esd, '%Y%m%d%H%M%S').replace(tzinfo=datetime.timezone.utc)
            out.append(dict(eid=str(e.get('Eid')), comp=comp, home=h, away=a, hs=hs, as_=as_,
                            utc=utc, women=women(f"{h} {a} {comp}"), youth=youth(f"{h} {a} {comp}"),
                            url=f"https://www.livescore.com/en/football/match/{e.get('Eid')}/"))
    return out


def load_v2(database_url, date_from, date_to):
    sql = """SELECT m.id, th.name, ta.name, (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date,
                    r.home_ft, r.away_ft, th.branch, ta.branch
             FROM core.match m
             JOIN core.team th ON th.id=m.home_team_id
             JOIN core.team ta ON ta.id=m.away_team_id
             JOIN core.match_result r ON r.match_id=m.id
             WHERE m.status IN ('finished','awarded')
               AND (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date BETWEEN $1 AND $2
               AND r.home_ft IS NOT NULL AND r.away_ft IS NOT NULL"""
    # Dátumok ISO-formátumúak (fent ellenőrizve), így biztonságos az inline SQL.
    sql = sql.replace('$1', f"'{date_from}'").replace('$2', f"'{date_to}'")
    raw = subprocess.check_output(['psql', database_url, '-X', '-A', '-t', '-F', '|', '-c', sql])
    rows = []
    for line in raw.decode().splitlines():
        p = line.split('|')
        if len(p) < 8:
            continue
        rows.append(dict(id=p[0], home=p[1], away=p[2], date=p[3], hs=int(p[4]), as_=int(p[5]),
                         hb=p[6], ab=p[7]))
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--from', dest='date_from', required=True)
    ap.add_argument('--to', dest='date_to', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--min-sim', type=float, default=0.75,
                    help='minimum team-pair similarity; 0.75 is conservative')
    args = ap.parse_args()
    datetime.date.fromisoformat(args.date_from)
    datetime.date.fromisoformat(args.date_to)
    db = os.environ.get('DATABASE_URL')
    if not db:
        print('DATABASE_URL hiányzik', file=sys.stderr)
        return 1
    try:
        v2 = load_v2(db, args.date_from, args.date_to)
        live = []
        d = datetime.date.fromisoformat(args.date_from)
        end = datetime.date.fromisoformat(args.date_to)
        while d <= end:
            live += fetch_day(d.isoformat())
            d += datetime.timedelta(days=1)
    except Exception as e:
        print(f'fetch/DB hiba: {e}', file=sys.stderr)
        return 1

    conflicts, matched, ambiguous = [], 0, 0
    for m in v2:
        cands = []
        m_women = women(m['home'] + ' ' + m['away'])
        m_youth = youth(m['home'] + ' ' + m['away']) or m['hb'] == 'youth' or m['ab'] == 'youth'
        for f in live:
            if f['utc'].date().isoformat() != m['date']:
                continue
            if m_women != f['women'] or m_youth != f['youth']:
                continue
            d1 = min(sim(m['home'], f['home']), sim(m['away'], f['away']))
            d2 = min(sim(m['home'], f['away']), sim(m['away'], f['home']))
            s = max(d1, d2)
            if s >= args.min_sim and abs(d1 - d2) > 0.001:
                cands.append((s, f, d2 > d1))
        if not cands:
            continue
        cands.sort(key=lambda x: -x[0])
        s, f, rev = cands[0]
        if len(cands) > 1 and cands[1][0] >= args.min_sim:
            ambiguous += 1
        matched += 1
        eh, ea = (f['as_'], f['hs']) if rev else (f['hs'], f['as_'])
        if (m['hs'], m['as_']) != (eh, ea):
            conflicts.append(dict(match_id=m['id'], teams=f"{m['home']} - {m['away']}", date=m['date'],
                                  v2=f"{m['hs']}-{m['as_']}", livescore=f"{eh}-{ea}",
                                  livescore_id=f['eid'], competition=f['comp'], similarity=round(s, 2),
                                  url=f['url'], status='CONFLICT — audited manual correction needed'))
    report = dict(object='livescore_result_validation', generated_at=datetime.datetime.now(datetime.timezone.utc).isoformat(),
                  from_date=args.date_from, to_date=args.date_to, v2_finished=len(v2),
                  livescore_finished=len(live), matched=matched, ambiguous_best=ambiguous,
                  conflicts=conflicts,
                  caveat='A nyers prod-cdn feed egyes meccseknél elavult/eltérő eredményt ad (mérve 2026-12-07/09/12/13: Hyères, Granada, AmaZulu, Chanmari). Ezek a CONFLICT találatok JELZÉSEK, nem bizonyítékok: mindet ellenőrizd az mcp__livescore__get_match / get_day_fixtures authority forrásával. Csak megerősített eltérésnél szabad auditált manual-result javítást alkalmazni. A 2026-12-14-i ellenőrzésben a 7 jelzésből 5 hibás eredmény igazolódott (lásd docs/decisions/2026-12-14-v2-eredmeny-adatminoseg.md); a Granada/AmaZulu párok javítva vannak, de a nyers feed továbbra is jelzi őket, mert a research snapshot maga is hibás maradt.',
                  note='Read-only. Apply corrections only via audited PUT /v1/match/{id}/manual-result.')
    Path(args.out).write_text(json.dumps(report, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    print(f"v2={len(v2)} livescore={len(live)} matched={matched} conflicts={len(conflicts)} -> {args.out}")
    return 2 if conflicts else 0


if __name__ == '__main__':
    sys.exit(main())
