#!/usr/bin/env python3
"""statsinfo lefedettség-mérő (read-only) — napi linkelés + xG arány.

A `footballctl statsinfo-import` napi kimenete után megmutatja, mennyi a
valódi lefedettség: a v2 lezárt (finished/awarded, exact) meccsei közül
hánynak van statsinfo linkje, és ebből hánynak van xG-je.

Használat:
    set -a && source .env && set +a
    python3 scripts/statsinfo-coverage.py [--days 14] [--csv]

Kimenet: naponkénti tábla + országonkénti top lista + összesítő.
Nem ír adatot; csak SELECT.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
from collections import defaultdict

SQL_DAILY = """
WITH d AS (
  SELECT generate_series((CURRENT_DATE - $1::int)::date, CURRENT_DATE - 1, interval '1 day')::date AS day
),
fin AS (
  SELECT m.id, m.kickoff_at::date AS day
    FROM core.match m
   WHERE m.kickoff_at >= CURRENT_DATE - $1::int - 1
     AND m.kickoff_at < CURRENT_DATE
     AND m.status IN ('finished','awarded') AND m.kickoff_precision = 'exact'
),
lnk AS (
  SELECT r.entity_id, ms.home_xg
    FROM identity.source_entity_ref r
    JOIN ops.source s ON s.id = r.source_id
    LEFT JOIN fact.match_stats ms ON ms.match_id = r.entity_id AND ms.source_id = r.source_id
   WHERE s.code = 'statsinfo' AND r.entity_kind = 'match' AND r.status = 'active'
)
SELECT d.day::text,
       count(f.id) AS finished,
       count(l.entity_id) AS linked,
       count(l.home_xg) AS with_xg
  FROM d
  LEFT JOIN fin f ON f.day = d.day
  LEFT JOIN lnk l ON l.entity_id = f.id
 GROUP BY 1 ORDER BY 1
"""

SQL_BY_COUNTRY = """
WITH fin AS (
  SELECT m.id, coalesce(k.code, '') AS cc
    FROM core.match m
    JOIN core.competition c ON c.id = m.competition_id
    LEFT JOIN core.country k ON k.id = c.country_id
   WHERE m.kickoff_at >= CURRENT_DATE - $1::int - 1
     AND m.kickoff_at < CURRENT_DATE
     AND m.status IN ('finished','awarded') AND m.kickoff_precision = 'exact'
),
lnk AS (
  SELECT r.entity_id
    FROM identity.source_entity_ref r
    JOIN ops.source s ON s.id = r.source_id
   WHERE s.code = 'statsinfo' AND r.entity_kind = 'match' AND r.status = 'active'
)
SELECT f.cc, count(*) AS finished, count(l.entity_id) AS linked
  FROM fin f LEFT JOIN lnk l ON l.entity_id = f.id
 GROUP BY 1 HAVING count(*) >= 10
 ORDER BY count(*) DESC
"""

SQL_TOTALS = """
SELECT count(*) FILTER (WHERE s.code = 'statsinfo'),
       count(*) FILTER (WHERE s.code = 'statsinfo' AND ms.home_xg IS NOT NULL)
  FROM identity.source_entity_ref r
  JOIN ops.source s ON s.id = r.source_id
  LEFT JOIN fact.match_stats ms ON ms.match_id = r.entity_id AND ms.source_id = r.source_id
 WHERE r.entity_kind = 'match' AND r.status = 'active'
"""


def run(db: str, sql: str) -> list[list[str]]:
    proc = subprocess.run(
        ["psql", db, "-X", "-q", "-tA", "-F", "\t", "-c", sql],
        capture_output=True, text=True,
    )
    if proc.returncode != 0:
        raise SystemExit(proc.stderr.strip()[:600])
    return [line.split("\t") for line in proc.stdout.strip("\n").split("\n") if line]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=14)
    ap.add_argument("--csv", action="store_true")
    args = ap.parse_args()
    db = os.environ.get("DATABASE_URL")
    if not db:
        print("DATABASE_URL kötelező (source .env)", file=sys.stderr)
        return 2
    days = args.days

    daily = run(db, SQL_DAILY.replace("$1::int", str(days)))
    countries = run(db, SQL_BY_COUNTRY.replace("$1::int", str(days)))
    totals = run(db, SQL_TOTALS.replace("$1::int", str(days)))

    if args.csv:
        print("day,finished,linked,with_xg")
        for day, fin, lnk, xg in daily:
            print(f"{day},{fin},{lnk},{xg}")
        print()
        print("country,finished,linked")
        for cc, fin, lnk in countries:
            print(f"{cc or '-'},{fin},{lnk}")
        return 0

    print(f"== statsinfo lefedettseg (utolso {days} nap, v2 finished exact) ==")
    print(f"{'nap':12s} {'finished':>9s} {'linked':>8s} {'xG':>6s} {'%':>7s}")
    tf = tl = tx = 0
    for day, fin, lnk, xg in daily:
        fin, lnk, xg = int(fin), int(lnk), int(xg)
        tf += fin; tl += lnk; tx += xg
        pct = 100.0 * lnk / fin if fin else 0.0
        print(f"{day:12s} {fin:9d} {lnk:8d} {xg:6d} {pct:6.1f}%")
    print(f"{'OSSZES':12s} {tf:9d} {tl:8d} {tx:6d} {100.0*tl/tf if tf else 0:6.1f}%")

    print("\n== orszagonkent (>=10 finished) ==")
    for cc, fin, lnk in countries:
        fin, lnk = int(fin), int(lnk)
        print(f"{(cc or '-'):8s} {fin:6d} {lnk:6d} {100.0*lnk/fin if fin else 0:5.1f}%")

    if totals and totals[0]:
        print(f"\nostal statsinfo ref: {totals[0][0]} | ebbol van xG: {totals[0][1]}")
    return 0


def _unused() -> None:  # pragma: no cover - a defaultdict import jövőbeli bövítéshez
    _ = defaultdict


if __name__ == "__main__":
    raise SystemExit(main())
