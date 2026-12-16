#!/usr/bin/env python3
"""A/B 149 → 47 elcsúszott ref: forrás-oldali ellenőrzés (soccerway match URL).

A 2026-12-11-i F1 javítás után 47 ref nem a régi és nem is az A/B célon áll.
Ehhez a script a forrás saját nevét kéri le:

    https://www.soccerway.com/match/x-<saját kód>/y-<ellenfél kód>/
      -> 307 -> /match/<saját név>-<saját kód>/<ellenfél>-<ellenfél kód>/

Bemenet: az A/B lista (scripts/archive/2026-12/corrections-2026-12-11-ab-relink-149.sql)
149 sora, ebből a fix_unique refek, amelyek most "máshol" állnak.

Kimenet: /tmp/ab149-evidence.json + stdout TSV:
    ref_id, kod, ab_nev, most_cc, most_nev, source_slug, source_name,
    ellenfel_kod, evidence_url, dontes

A lekérés 1 kérés/másodperc (robots: a /match/ engedélyezett).
Írást nem végez.
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request

UA = "football-app-v2/0.1 (local dev; evidence check)"
AB_SQL = "scripts/archive/2026-12/corrections-2026-12-11-ab-relink-149.sql"
OUT = "/tmp/ab149-evidence.json"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def psql(sql: str) -> list[list[str]]:
    res = subprocess.run(
        ["psql", os.environ["DATABASE_URL"], "-v", "ON_ERROR_STOP=1", "-P", "pager=off",
         "-F", "\t", "-A", "-t", "-c", sql],
        capture_output=True, text=True,
    )
    if res.returncode != 0:
        sys.stderr.write(res.stderr)
        raise SystemExit(f"psql hiba: {res.returncode}")
    return [line.split("\t") for line in res.stdout.splitlines() if line.strip()]


def fix_rows() -> list[tuple]:
    src = open(AB_SQL, encoding="utf-8").read()
    body = src.split("INSERT INTO fix VALUES", 1)[1].split(";", 1)[0]
    return re.findall(
        r"\((\d+),'([0-9a-f-]+)','([^']*)','([^']*)','([^']*)','([0-9a-f-]+)','([0-9a-f-]+)','([AB])'\)",
        body,
    )


def main() -> None:
    rows = fix_rows()
    values = ",\n".join(
        "(%s::int,'%s'::uuid,'%s'::text,'%s'::text,'%s'::text,"
        "'%s'::uuid,'%s'::uuid,'%s'::text)" % r for r in rows
    )
    sql = f"""
        WITH fix (row_no, ref_id, src_name, old_cc, new_cc, old_entity_id,
                  new_entity_id, class) AS (VALUES {values}),
        fix_unique AS (
        SELECT DISTINCT ON (ref_id) * FROM fix
         WHERE ref_id NOT IN (SELECT ref_id FROM fix GROUP BY ref_id
                              HAVING count(DISTINCT new_entity_id) > 1)
         ORDER BY ref_id, row_no)
        SELECT f.ref_id, r.source_entity_id, f.src_name, coalesce(ec.code,'-'),
               et.canonical_name, r.entity_id
          FROM fix_unique f
          JOIN identity.source_entity_ref r ON r.id = f.ref_id
          LEFT JOIN core.entity et ON et.id = r.entity_id
          LEFT JOIN core.team tt ON tt.entity_id = et.id
          LEFT JOIN core.country ec ON ec.id = tt.country_id
         WHERE r.entity_id <> f.old_entity_id
           AND r.entity_id <> f.new_entity_id
         ORDER BY 1
    """
    target = {r[0]: r for r in psql(sql)}
    print(f"elcsúszott ref: {len(target)}", file=sys.stderr)

    opp = psql("""
        with codes as (select distinct source_entity_id
                         from identity.source_entity_ref
                        where entity_kind='team' and status='active'),
        mo as (select o.source_record_key,
                      o.normalized_payload->>'source_home_id' h,
                      o.normalized_payload->>'source_away_id' a,
                      o.observed_at
                 from stage.observation o join ops.source s on s.id = o.source_id
                where s.code = 'soccerway' and o.entity_kind = 'match'
                  and o.aspect = 'match_core')
        select distinct on (c.source_entity_id) c.source_entity_id,
               case when mo.h = c.source_entity_id then mo.a else mo.h end
          from codes c join mo on mo.h = c.source_entity_id or mo.a = c.source_entity_id
         order by c.source_entity_id, mo.observed_at desc
    """)
    other = {code: oc for code, oc in opp}
    print(f"ellenfél kód: {len(other)}", file=sys.stderr)

    opener = urllib.request.build_opener(NoRedirect)
    cache: dict[tuple[str, str], str | None] = {}
    out = []
    for i, (ref_id, code, ab_name, cur_cc, cur_name, entity_id) in enumerate(target.values(), 1):
        oc = other.get(code)
        slug = None
        url = None
        if oc:
            url = f"https://www.soccerway.com/match/x-{code}/y-{oc}/"
            if (code, oc) not in cache:
                try:
                    resp = opener.open(
                        urllib.request.Request(url, method="HEAD", headers={"User-Agent": UA}),
                        timeout=25,
                    )
                    loc = resp.headers.get("Location", "")
                except urllib.error.HTTPError as err:
                    loc = err.headers.get("Location", "") or ""
                except Exception as err:  # noqa: BLE001
                    loc = f"ERR {err}"
                time.sleep(1.2)
                seg = None
                if "/match/" in loc:
                    for part in loc.rstrip("/").split("/"):
                        if part.endswith(code):
                            seg = part[: -(len(code) + 1)]
                            break
                cache[(code, oc)] = seg.replace("-", " ") if seg else None
            slug = cache[(code, oc)]
        out.append({
            "ref_id": ref_id, "code": code, "ab_name": ab_name,
            "cur_cc": cur_cc, "cur_name": cur_name, "cur_entity_id": entity_id,
            "opponent_code": oc, "evidence_url": url,
            "source_slug": slug, "source_name": slug,
        })
        if i % 10 == 0:
            print(f"lekérve {i}/{len(target)}", file=sys.stderr)

    with open(OUT, "w", encoding="utf-8") as fh:
        json.dump(out, fh, ensure_ascii=False, indent=1)

    print("ref_id\tkod\tab_nev\tmost_cc\tmost_nev\tsource_name\tellenfel\tevidence_url")
    for row in out:
        print("\t".join(str(row.get(k) or "") for k in
                        ("ref_id", "code", "ab_name", "cur_cc", "cur_name",
                         "source_name", "opponent_code", "evidence_url")))
    got = sum(1 for r in out if r["source_name"])
    print(f"feloldva: {got}/{len(out)}", file=sys.stderr)


if __name__ == "__main__":
    main()
