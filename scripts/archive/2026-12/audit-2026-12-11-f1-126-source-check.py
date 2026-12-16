#!/usr/bin/env python3
"""F1 126: forrás-oldali ellenőrzés (soccerway match URL slug).

1. összegyűjti a 126 refet (xmin 48971630 = 68 maradék + 49005632 = 58 javított)
2. minden kódhoz kiválaszt egy ellenfelet a match observation-ökből
3. lementi az audit sorokat fájlba (még írás előtt)
4. lementi a tervet JSON-ba
5. 1 kérés/másodperc alatt lekéri a kanonikus URL-t, és kiolvassa a saját nevet
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

UA = "football-app-v2/0.1 (local dev; evidence check)"
OUT = "/tmp/f1-126"


def psql(sql: str) -> list[list[str]]:
    res = subprocess.run(
        ["psql", os.environ["DATABASE_URL"], "-v", "ON_ERROR_STOP=1", "-P", "pager=off",
         "-F", "|#|", "-A", "-t", "-c", sql],
        capture_output=True, text=True,
    )
    if res.returncode != 0:
        sys.stderr.write(res.stderr)
        raise SystemExit(f"psql hiba: {res.returncode}")
    out = res.stdout
    return [line.split("|#|") for line in out.splitlines() if line.strip()]


def main() -> None:
    refs = psql("""
        with r as (
            select s.id, s.source_id, s.source_entity_id, s.entity_id, s.xmin::text xm
              from identity.source_entity_ref s
             where s.entity_kind = 'team' and s.status = 'active'
               and s.xmin::text in ('48971630', '49005632')),
        obs as (
            select r.id,
                   (select ob.normalized_payload->>'name'
                      from stage.observation ob
                     where ob.entity_kind = 'team' and ob.source_record_key = r.source_entity_id
                       and ob.source_id = r.source_id
                     order by ob.observed_at desc limit 1) obs_name
              from r)
        select r.id, r.source_entity_id, r.xm, t.name, coalesce(cc.code, '-'),
               o.obs_name, t.entity_id
          from r
          join core.team t on t.entity_id = r.entity_id
          left join core.country cc on cc.id = t.country_id
          join obs o on o.id = r.id
         order by 1
    """)
    plan = {}
    for ref_id, code, xm, cur_name, cur_cc, obs_name, entity_id in refs:
        plan[ref_id] = {
            "ref_id": ref_id, "code": code, "xmin": xm, "cur_name": cur_name,
            "cur_cc": cur_cc, "obs_name": obs_name, "entity_id": entity_id,
        }
    print("refs:", len(plan))

    # ellenfél kód minden refhez: legfrissebb match observation, ahol a kód szerepel
    opp = psql("""
        with codes as (
            select distinct source_entity_id from identity.source_entity_ref
             where entity_kind='team' and status='active'
               and xmin::text in ('48971630','49005632')),
        mo as (
            select o.source_record_key,
                   o.normalized_payload->>'source_home_id' h,
                   o.normalized_payload->>'source_away_id' a,
                   o.observed_at
              from stage.observation o join ops.source s on s.id = o.source_id
             where s.code = 'soccerway' and o.entity_kind = 'match' and o.aspect = 'match_core')
        select distinct on (c.source_entity_id) c.source_entity_id,
               case when mo.h = c.source_entity_id then mo.a else mo.h end as other_code
          from codes c join mo on mo.h = c.source_entity_id or mo.a = c.source_entity_id
         order by c.source_entity_id, mo.observed_at desc
    """)
    other = {code: oc for code, oc in opp}
    print("opponents:", len(other))

    # audit mentés MÉG az írás előtt
    audit = subprocess.run(
        ["psql", os.environ["DATABASE_URL"], "-v", "ON_ERROR_STOP=1", "-A", "-t", "-c",
         "select coalesce(jsonb_agg(to_jsonb(a) order by a.created_at), '[]'::jsonb)::text "
         "from ops.audit_event a where a.action like 'identity_ref_%' "
         "or a.detail->>'batch' like '%relink%'"],
        capture_output=True, text=True, check=True).stdout
    with open(f"{OUT}-audit-backup.json", "w", encoding="utf-8") as fh:
        fh.write(audit)
    print("audit rows saved:", len(json.loads(audit)))

    with open(f"{OUT}-plan.json", "w", encoding="utf-8") as fh:
        json.dump({"refs": plan, "other": other}, fh, ensure_ascii=False, indent=1)

    # forrás-oldali név lekérése
    cache = {}
    done = 0
    for ref_id, item in plan.items():
        code = item["code"]
        oc = other.get(code)
        item["other_code"] = oc
        item["source_slug"] = None
        if not oc:
            continue
        key = (code, oc)
        if key not in cache:
            url = f"https://www.soccerway.com/match/x-{code}/y-{oc}/"
            try:
                req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": UA})
                opener = urllib.request.build_opener(NoRedirect)
                resp = opener.open(req, timeout=20)
                loc = resp.headers.get("Location", "")
            except urllib.error.HTTPError as err:
                loc = err.headers.get("Location", "")
            except Exception as err:  # noqa: BLE001
                loc = f"ERR {err}"
            time.sleep(1.2)
            if "/match/" in loc and loc.rstrip("/").endswith(f"{code}"):
                segment = loc.rstrip("/").rsplit("/", 1)[-1]
                cache[key] = segment[: -(len(code) + 1)].replace("-", " ")
            elif f"{code}" in loc:
                segment = [p for p in loc.rstrip("/").split("/") if p.endswith(code)]
                cache[key] = segment[0][: -(len(code) + 1)].replace("-", " ") if segment else None
            else:
                cache[key] = None
        item["source_slug"] = cache[key]
        done += 1
        if done % 20 == 0:
            print(f"fetched {done}/{len(plan)}", flush=True)

    with open(f"{OUT}-plan.json", "w", encoding="utf-8") as fh:
        json.dump({"refs": plan, "other": other}, fh, ensure_ascii=False, indent=1)
    got = sum(1 for v in plan.values() if v["source_slug"])
    print("resolved:", got, "of", len(plan))


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


if __name__ == "__main__":
    main()
