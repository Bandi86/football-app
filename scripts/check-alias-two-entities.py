#!/usr/bin/env python3
"""108 alias-pár ellenőrzés: hány pár mutat két különböző csapat-entitásra?

Bemenet: docs/superpowers/plans/2026-12-10-alias-108-list.md táblája.
Egy pár akkor „két entitásra mutató”, ha a forrásnév foldolt alakjával
azonos nevű, AZONOS kontextusú (ország, nem, korosztály, ág), még nem
merge-ölt, MÁS csapat-entitás létezik.

Futtatás: set -a && . ./.env && set +a && python3 scripts/check-alias-two-entities.py
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LIST = os.path.join(ROOT, "docs/superpowers/plans/2026-12-10-alias-108-list.md")


def psql(sql: str):
    r = subprocess.run(
        ["psql", os.environ["DATABASE_URL"], "-v", "ON_ERROR_STOP=1",
         "-P", "pager=off", "-F", "|#|", "-A", "-t", "-c", sql],
        capture_output=True, text=True,
    )
    if r.returncode != 0:
        sys.exit(r.stderr)
    return [line.split("|#|") for line in r.stdout.splitlines() if line.strip()]


def load_pairs():
    pairs = []
    for line in open(LIST, encoding="utf-8"):
        if not line.startswith("| "):
            continue
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if len(cells) != 6 or not cells[0].isdigit():
            continue
        pairs.append({
            "no": cells[0],
            "alias": cells[1],
            "target_name": cells[2],
            "country": cells[3],
            "entity_id": cells[4].strip("`"),
        })
    return pairs


def main():
    pairs = load_pairs()
    if not pairs:
        sys.exit("nincs beolvasott pár")

    values = ",\n".join(
        "('%s','%s','%s','%s'::uuid)" % (
            p["no"], p["alias"].replace("'", "''"),
            p["target_name"].replace("'", "''"), p["entity_id"])
        for p in pairs
    )
    rows = psql(f"""
WITH pairs(no, alias, target_name, entity_id) AS (VALUES {values}),
ctx AS (
    SELECT p.no, p.alias, p.entity_id, p.target_name,
           identity.fold_name(p.alias) fn,
           t.country_id, t.gender, t.age_group, t.branch
      FROM pairs p
      JOIN core.team t ON t.entity_id = p.entity_id
),
hits AS (
    SELECT c.no, c.alias, c.target_name,
           count(*) FILTER (WHERE e.merged_into_id IS NULL) AS hit
      FROM ctx c
      JOIN core.team t2
        ON identity.fold_name(t2.name) = c.fn
       AND t2.country_id IS NOT DISTINCT FROM c.country_id
       AND t2.gender = c.gender
       AND t2.age_group = c.age_group
       AND t2.branch = c.branch
       AND t2.entity_id <> c.entity_id
      JOIN core.entity e ON e.id = t2.entity_id
     GROUP BY 1, 2, 3
)
SELECT h.no, h.alias, h.target_name, h.hit
  FROM hits h WHERE h.hit > 0 ORDER BY h.no::int;
""")
    bad = [(r[0], r[1], r[2], r[3]) for r in rows]
    print(f"beolvasott pár: {len(pairs)}")
    print(f"két entitásra mutató pár: {len(bad)}")
    for no, alias, target, hit in bad:
        print(f"  #{no:>3}  {alias} -> {target}  ({hit} másik entitás)")
    return 0 if not bad else 1


if __name__ == "__main__":
    sys.exit(main())
