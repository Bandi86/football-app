#!/bin/bash
# 2026-12-03 — Republic of Ireland (W) identity lezárás.
#
# Kontextus: a 3 WWCQ-sor (2026-10-09, 2026-10-13, 2026-12-01) már át van
# irányítva a `Republic of Ireland (W)` entitásra (audit: repoint_w_team,
# rename_team_w 2026-12-03 09:43). A megmaradt, 0 meccses férfi orphan
# `Republic of Ireland` (01a20db2-738e-7614-954c-d3203bfc1dc6) tartja a
# `research:espn:4178` horgonyt, ezért egy következő espn-betöltés újra a
# férfi entitáshoz kötné a női sorokat.
#
# Bizonyíték a döntéshez: az espn:4178 forrás csak a 3 női WWCQ-meccsben
# szerepel (Kazakhstan–RoI 10-09, RoI–Kazakhstan 10-13, Poland–RoI 12-01),
# ezért a helyes entitás a `Republic of Ireland (W)` (female, branch=women,
# livescore:9539). Az orphan aliasai (`Republic of Ireland`, `Ireland Women`)
# tévesen `male` nemmel szerepelnek, ezeket a merge `female`-re állítja.
#
# Idempotens: ha az orphan már be van olvasztva, „már kész”-t ír és kilép 0-val.
set -uo pipefail
MODE="${1:-dry-run}"
if [ "$MODE" != "dry-run" ] && [ "$MODE" != "apply" ]; then
  echo "használat: $0 [dry-run|apply]"; exit 2
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
set -a; . ./.env; set +a
: "${DATABASE_URL:?DATABASE_URL hiányzik a .env-ből}"

S='01a2304d-99cb-72e9-83c9-5504229253ca'   # Republic of Ireland (W), survivor
D='01a20db2-738e-7614-954c-d3203bfc1dc6'   # Republic of Ireland (male orphan), duplicate
WWCQ='01a20db2-7453-75ec-9f1c-f4cc37ce8860'
ACTOR='agent:roi-w-identity-2026-12-03'
NOTE="2026-12-03: a 0 meccses férfi „Republic of Ireland” orphan beolvasztva a „Republic of Ireland (W)” entitásba; az espn:4178 forrás csak a 3 női WWCQ-meccsben szerepel, ezért a női entitás a helyes horgony. Az aliasok neme male->female javítva."
Q() { psql "$DATABASE_URL" -X -q -tA -c "$1"; }

# --- preflight -------------------------------------------------------------
surv=$(Q "SELECT count(*) FROM core.team WHERE id='$S' AND gender='female' AND name='Republic of Ireland (W)';")
[ "$surv" = "1" ] || { echo "PIROS: a survivor entitás nem a várt (female, Republic of Ireland (W))"; exit 1; }

team_d=$(Q "SELECT count(*) FROM core.team WHERE id='$D';")
merged_d=$(Q "SELECT count(*) FROM core.entity WHERE id='$D' AND merged_into_id='$S';")
if [ "$team_d" = "0" ] && [ "$merged_d" = "1" ]; then
  echo "már kész: az orphan be van olvasztva a Republic of Ireland (W) entitásba"; exit 0
fi
[ "$team_d" = "1" ] || { echo "PIROS: duplicate team sor=$team_d (várt 1)"; exit 1; }
dmatch=$(Q "SELECT count(*) FROM core.match WHERE home_team_id='$D' OR away_team_id='$D';")
[ "$dmatch" = "0" ] || { echo "PIROS: a duplicate entitásnak $dmatch meccse van (várt 0)"; exit 1; }
slots=$(Q "SELECT count(*) FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
           WHERE m.competition_id='$WWCQ' AND t.gender<>'female';")
cm=$(Q "SELECT count(*) FROM core.match WHERE competition_id='$WWCQ';")
cr=$(Q "SELECT count(*) FROM core.match m JOIN core.match_result r ON r.match_id=m.id
        WHERE m.competition_id='$WWCQ';")
[ "$slots" = "0" ] || { echo "PIROS: WWCQ férfi slot=$slots (várt 0)"; exit 1; }
[ "$cm" = "40" ] || { echo "PIROS: WWCQ meccs=$cm (várt 40)"; exit 1; }
[ "$cr" = "40" ] || { echo "PIROS: WWCQ eredmény=$cr (várt 40)"; exit 1; }
refs=$(Q "SELECT count(*) FROM identity.source_entity_ref WHERE entity_kind='team' AND entity_id='$D';")
als=$(Q "SELECT count(*) FROM identity.alias WHERE entity_id='$D';")
echo "preflight OK: orphan meccs=0, WWCQ férfi slot=$slots, meccs=$cm, eredmény=$cr, orphan ref=$refs, orphan alias=$als"
[ "$MODE" = "apply" ] || { echo "dry-run: nem írtam adatot"; exit 0; }

STRICT=on
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v strict="$STRICT" <<SQL || { echo "PIROS: apply hiba"; exit 1; }
\set QUIET on
BEGIN;
SET LOCAL app.strict = :'strict';

-- 1) archívum: teljes team+entity+ref+alias kép a visszaállításhoz
INSERT INTO ops.entity_merge_archive (id, survivor_entity_id, duplicate_entity_id, note, payload)
SELECT gen_random_uuid(), '$S', '$D', '$NOTE',
       jsonb_build_object(
         'team', (SELECT to_jsonb(t) FROM core.team t WHERE t.id='$D'),
         'entity', (SELECT to_jsonb(e) FROM core.entity e WHERE e.id='$D'),
         'refs', (SELECT coalesce(jsonb_agg(to_jsonb(r)),'[]'::jsonb) FROM identity.source_entity_ref r
                   WHERE r.entity_kind='team' AND r.entity_id='$D'),
         'aliases', (SELECT coalesce(jsonb_agg(to_jsonb(a)),'[]'::jsonb) FROM identity.alias a WHERE a.entity_id='$D'))
WHERE NOT EXISTS (SELECT 1 FROM ops.entity_merge_archive WHERE duplicate_entity_id='$D');

-- 2) forrás-refek áthelyezése (espn:4178 -> W entitás)
UPDATE identity.source_entity_ref SET entity_id='$S'
 WHERE entity_kind='team' AND entity_id='$D';

-- 3) aliasok áthelyezése + nem javítása (a női oldal nevei)
UPDATE identity.alias SET entity_id='$S', gender='female' WHERE entity_id='$D';
UPDATE identity.alias SET gender='female'
 WHERE entity_id='$S' AND alias='Ireland Women' AND gender IS DISTINCT FROM 'female';

-- 4) entitás soft-merge + team sor törlése
UPDATE core.entity SET merged_into_id='$S' WHERE id='$D';
DELETE FROM core.team WHERE id='$D';

-- 5) audit
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
VALUES (gen_random_uuid(), '$ACTOR', 'merge_team_roi_w', 'team', '$S',
        jsonb_build_object('survivor', '$S', 'duplicate', '$D',
                           'reason', 'espn:4178 csak női WWCQ-meccsekben; 0 meccses férfi orphan',
                           'alias_gender_fix', 'male->female'));

-- 6) postflight a tranzakción belül
DO \$\$
DECLARE t int; m uuid; s int; a int; e int; c int; r int;
BEGIN
  SELECT count(*) INTO t FROM core.team WHERE id='$D';
  SELECT merged_into_id INTO m FROM core.entity WHERE id='$D';
  SELECT count(*) INTO s FROM identity.source_entity_ref WHERE entity_kind='team' AND entity_id='$D';
  SELECT count(*) INTO e FROM identity.source_entity_ref WHERE entity_kind='team' AND source_entity_id='espn:4178' AND entity_id='$S';
  SELECT count(*) INTO a FROM identity.alias WHERE entity_id='$S' AND gender='female';
  SELECT count(*) INTO c FROM core.match WHERE competition_id='$WWCQ';
  SELECT count(*) INTO r FROM core.match mm JOIN core.match_result rr ON rr.match_id=mm.id WHERE mm.competition_id='$WWCQ';
  IF t<>0 THEN RAISE EXCEPTION 'duplicate team sor maradt: %', t; END IF;
  IF m IS DISTINCT FROM '$S' THEN RAISE EXCEPTION 'entity.merged_into_id rossz: %', m; END IF;
  IF s<>0 THEN RAISE EXCEPTION 'orphan ref maradt: %', s; END IF;
  IF e<>1 THEN RAISE EXCEPTION 'espn:4178 nem a survivoron van: %', e; END IF;
  IF a<2 THEN RAISE EXCEPTION 'female alias a survivoron: %', a; END IF;
  IF c<>40 OR r<>40 THEN RAISE EXCEPTION 'WWCQ meccs/eredmény: % / %', c, r; END IF;
END \$\$;
COMMIT;
SQL

echo "apply OK"
Q "SELECT 'orphan_team='||count(*) FROM core.team WHERE id='$D';"
Q "SELECT 'orphan_merged_into='||coalesce(merged_into_id::text,'-') FROM core.entity WHERE id='$D';"
Q "SELECT 'espn4178_entity='||entity_id FROM identity.source_entity_ref WHERE entity_kind='team' AND source_entity_id='espn:4178';"
Q "SELECT 'wwcq_male_slots='||count(*) FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
     WHERE m.competition_id='$WWCQ' AND t.gender<>'female';"
