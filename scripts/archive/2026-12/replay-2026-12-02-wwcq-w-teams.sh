#!/usr/bin/env bash
# 2026-12-02: WWCQ kanonikus verseny — (W) csapat-identitás auditált javítása.
#
# 1) A 21 meccs 36 férfi csapat-slotját a valódi (W) entitásokra állítja
#    (24 név szerinti pár + Republic of Ireland (W) az "Ireland Women" árvából).
# 2) Az "Ireland Women" árvát "Republic of Ireland (W)"-re nevezi és nemre állítja.
# 3) A törölt duplikátumokból maradt 7 további "… Women" árvát (England, Finland,
#    Italy, Norway, Poland, Ukraine, Wales) a (W) párjába olvasztja, archívummal.
#
# Minden lépés idempotens; a meccs-repointok előképe az ops.audit_event-ben,
# az entitás-merge-ek az ops.entity_merge_archive-ban maradnak.
#
# Használat: scripts/archive/2026-12/replay-2026-12-02-wwcq-w-teams.sh [dry-run|apply]
#   dry-run (alap): tranzakció + ellenőrzések + ROLLBACK
#   apply:          tranzakció + ellenőrzések + COMMIT
set -euo pipefail

MODE="${1:-dry-run}"
case "$MODE" in dry-run|apply) ;; *) echo "ismeretlen mód: $MODE" >&2; exit 2 ;; esac

cd "$(dirname "$0")/.."
set -a; . ./.env; set +a
: "${DATABASE_URL:?DATABASE_URL missing}"

COMP=01a20db2-7453-75ec-9f1c-f4cc37ce8860
ORPHANS="'England Women','Finland Women','Italy Women','Norway Women','Poland Women','Ukraine Women','Wales Women'"

q() { psql "$DATABASE_URL" -At -v ON_ERROR_STOP=1 -c "$1"; }

echo "== preflight ($MODE) =="
# 2026-12-03: a merge-terv B fázisa (R1) már 18 sort átirányított, ezért a
# hátralévő férfi slot 6 (a 3 Republic of Ireland-os sor).
slots=$(q "SELECT count(*) FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id,m.away_team_id)
           WHERE m.competition_id='$COMP' AND t.gender='male';")
matches=$(q "SELECT count(*) FROM core.match WHERE competition_id='$COMP';")
orphans=$(q "SELECT count(*) FROM core.team t WHERE t.name IN ($ORPHANS)
             AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id=t.id OR m.away_team_id=t.id);")
if [ "$slots" = "0" ] && [ "$orphans" = "0" ]; then
  echo "már kész: férfi slot=0, orphan=0, meccs=$matches — nincs írás"
  exit 0
fi
[ "$slots" = "6" ] || { echo "PIROS: férfi slot=$slots (várt 6)"; exit 1; }
[ "$matches" = "40" ] || { echo "PIROS: meccs=$matches (várt 40)"; exit 1; }
[ "$orphans" = "7" ] || { echo "PIROS: orphan=$orphans (várt 7)"; exit 1; }
echo "férfi slot=6, meccs=40, orphan=7"

ACTOR='agent:wwcq-w-team-fix'
END=$([ "$MODE" = "apply" ] && echo "COMMIT" || echo "ROLLBACK")

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<SQL
\set QUIET on
BEGIN;

-- 1) Ireland Women -> Republic of Ireland (W) (team + entity)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), '$ACTOR', 'rename_team_w', 'team', t.id,
       jsonb_build_object('name_before', t.name, 'gender_before', t.gender,
                          'name_after', 'Republic of Ireland (W)', 'gender_after', 'female')
FROM core.team t WHERE t.name = 'Ireland Women' AND t.gender = 'male';

UPDATE core.team
SET name = 'Republic of Ireland (W)', gender = 'female', branch = 'women'
WHERE name = 'Ireland Women' AND gender = 'male';

UPDATE core.entity e
SET canonical_name = 'Republic of Ireland (W)'
WHERE e.canonical_name = 'Ireland Women'
  AND NOT EXISTS (SELECT 1 FROM core.entity x WHERE x.canonical_name = 'Republic of Ireland (W)');

-- 2) 21 meccs repointja a (W) entitásokra
WITH males AS (
  SELECT DISTINCT t.id, t.name
  FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
  WHERE m.competition_id = '$COMP' AND t.gender = 'male'
),
map AS (
  SELECT males.id AS old_id, w.id AS new_id
  FROM males JOIN core.team w ON w.name = males.name || ' (W)' AND w.gender = 'female'
  UNION
  SELECT t.id, r.id
  FROM core.team t, core.team r
  WHERE t.name = 'Republic of Ireland' AND t.gender = 'male'
    AND r.name = 'Republic of Ireland (W)' AND r.gender = 'female'
),
target AS (
  SELECT m.id, m.home_team_id, m.away_team_id, mh.new_id AS nh, ma.new_id AS na
  FROM core.match m
  JOIN map mh ON mh.old_id = m.home_team_id
  JOIN map ma ON ma.old_id = m.away_team_id
  WHERE m.competition_id = '$COMP'
),
aud AS (
  INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
  SELECT gen_random_uuid(), '$ACTOR', 'repoint_w_team', 'match', t.id,
         jsonb_build_object('competition_id', '$COMP',
                            'home_before', t.home_team_id, 'away_before', t.away_team_id,
                            'home_after', t.nh, 'away_after', t.na)
  FROM target t
  RETURNING subject_id
)
UPDATE core.match m
SET home_team_id = t.nh, away_team_id = t.na
FROM target t
WHERE m.id = t.id;

-- 3) A 7 S81 orphan beolvasztása a (W) párba (archívum + soft merge + team törlés)
WITH o AS (
  SELECT t.id AS team_id, t.entity_id, t.name, w.id AS twin_team_id, w.entity_id AS twin_entity_id
  FROM core.team t
  JOIN core.team w ON w.name = replace(t.name, ' Women', '') || ' (W)' AND w.gender = 'female'
  WHERE t.name IN ($ORPHANS)
    AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = t.id OR m.away_team_id = t.id)
),
arch AS (
  INSERT INTO ops.entity_merge_archive (id, survivor_entity_id, duplicate_entity_id, note, payload)
  SELECT gen_random_uuid(), o.twin_entity_id, o.entity_id,
         '2026-12-02: WWCQ W-audit, orphan "' || o.name || '" -> "' || w.name || '"',
         jsonb_build_object('team', to_jsonb(t), 'entity', to_jsonb(e))
  FROM o
  JOIN core.team t ON t.id = o.team_id
  JOIN core.entity e ON e.id = o.entity_id
  JOIN core.team w ON w.id = o.twin_team_id
  WHERE NOT EXISTS (SELECT 1 FROM ops.entity_merge_archive a WHERE a.duplicate_entity_id = o.entity_id)
  RETURNING duplicate_entity_id
),
merged AS (
  UPDATE core.entity e
  SET merged_into_id = o.twin_entity_id
  FROM o WHERE e.id = o.entity_id AND e.merged_into_id IS NULL
  RETURNING e.id
)
DELETE FROM core.team t USING o WHERE t.id = o.team_id;

-- 3b) A beolvasztott orphanok forrás-refjei és aliasai a survívorra. Enélkül
--     aktív ref marad a beolvasztott entitáson, ami kemény integritási hiba
--     ("aktív ref összevont entitásra"), és a későbbi ingest újra az árvát
--     oldaná fel.
WITH o AS (
  SELECT e.id AS old_e, e.merged_into_id AS new_e
  FROM core.entity e
  WHERE e.merged_into_id IS NOT NULL
    AND e.canonical_name IN ('England Women','Finland Women','Italy Women',
                             'Norway Women','Poland Women','Ukraine Women','Wales Women')
)
UPDATE identity.source_entity_ref r SET entity_id = o.new_e
FROM o WHERE r.entity_id = o.old_e AND r.status = 'active';

WITH o AS (
  SELECT e.id AS old_e, e.merged_into_id AS new_e
  FROM core.entity e
  WHERE e.merged_into_id IS NOT NULL
    AND e.canonical_name IN ('England Women','Finland Women','Italy Women',
                             'Norway Women','Poland Women','Ukraine Women','Wales Women')
)
INSERT INTO identity.alias
  (id, entity_id, alias, lang, country_code, gender, age_group, branch, status, method, reviewed_by, reviewed_at)
SELECT gen_random_uuid(), o.new_e, a.alias, a.lang, a.country_code, a.gender, a.age_group,
       a.branch, a.status, a.method, a.reviewed_by, a.reviewed_at
FROM identity.alias a JOIN o ON a.entity_id = o.old_e
ON CONFLICT DO NOTHING;

WITH o AS (
  SELECT e.id AS old_e
  FROM core.entity e
  WHERE e.merged_into_id IS NOT NULL
    AND e.canonical_name IN ('England Women','Finland Women','Italy Women',
                             'Norway Women','Poland Women','Ukraine Women','Wales Women')
)
DELETE FROM identity.alias a USING o WHERE a.entity_id = o.old_e;

-- 4) fail-closed utóellenőrzések a tranzakcióban
DO \$\$
DECLARE
    slots int; total int; res int; orph int; roi int; refs int;
BEGIN
    SELECT count(*) INTO slots FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
     WHERE m.competition_id = '$COMP' AND t.gender = 'male';
    IF slots <> 0 THEN RAISE EXCEPTION 'utóellenőrzés: férfi slot=% (várt 0)', slots; END IF;
    SELECT count(*) INTO total FROM core.match WHERE competition_id = '$COMP';
    IF total <> 40 THEN RAISE EXCEPTION 'utóellenőrzés: meccs=% (várt 40)', total; END IF;
    SELECT count(*) INTO res FROM core.match_result r JOIN core.match m ON m.id = r.match_id
     WHERE m.competition_id = '$COMP';
    IF res <> 40 THEN RAISE EXCEPTION 'utóellenőrzés: eredmény=% (várt 40)', res; END IF;
    SELECT count(*) INTO orph FROM core.team
     WHERE name IN ($ORPHANS)
       AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = team.id OR m.away_team_id = team.id);
    IF orph <> 0 THEN RAISE EXCEPTION 'utóellenőrzés: orphan=% (várt 0)', orph; END IF;
    SELECT count(*) INTO roi FROM core.team WHERE name = 'Republic of Ireland (W)' AND gender = 'female';
    IF roi <> 1 THEN RAISE EXCEPTION 'utóellenőrzés: Republic of Ireland (W)=% (várt 1)', roi; END IF;
    SELECT count(*) INTO refs FROM identity.source_entity_ref r JOIN core.entity e ON e.id = r.entity_id
     WHERE e.merged_into_id IS NOT NULL AND r.status = 'active';
    IF refs <> 0 THEN RAISE EXCEPTION 'utóellenőrzés: aktív ref összevont entitásra=% (várt 0)', refs; END IF;
END \$\$;

\set QUIET off
SELECT 'ferfi_slot' AS mit, count(*)::text AS ertek FROM core.match m
  JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
  WHERE m.competition_id = '$COMP' AND t.gender = 'male'
UNION ALL
SELECT 'meccs', count(*)::text FROM core.match WHERE competition_id = '$COMP'
UNION ALL
SELECT 'eredmeny', count(*)::text FROM core.match_result r JOIN core.match m ON m.id = r.match_id
  WHERE m.competition_id = '$COMP'
UNION ALL
SELECT 'orphan_maradt', count(*)::text FROM core.team
  WHERE name IN ($ORPHANS)
    AND NOT EXISTS (SELECT 1 FROM core.match m WHERE m.home_team_id = team.id OR m.away_team_id = team.id)
UNION ALL
SELECT 'roi_w', count(*)::text FROM core.team WHERE name = 'Republic of Ireland (W)' AND gender = 'female';

$END;
SQL

echo "== $MODE kész =="
if [ "$MODE" = "apply" ]; then
  echo "ellenőrzés kívül: footballctl integrity + /v1/day 2026-10-09, 2026-10-13, 2026-12-01"
fi
