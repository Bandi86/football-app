#!/bin/bash
# 2026-12-03 — W-entitás rendbetétel:
#   A) a CONCACAF WWCQ 2 Play-In sora férfi csapat-entitást használ -> (W) párra repoint;
#   B) 5 „… Women” duplikátum entitás beolvasztása a valódi (W) entitásba
#      (Netherlands/Sweden/Switzerland/Germany/Latvia).
# Minden lépés idempotens; a meccs-repointok előképe az ops.audit_event-ben,
# az entitás-merge-ek az ops.entity_merge_archive-ban maradnak.
# Nem része: Andorra Women (U19 W kategória, nem felnőtt-duplikátum),
# Azerbaijan Women és Bangladesh Women (nincs (W) párjuk).
set -uo pipefail
MODE="${1:-dry-run}"
if [ "$MODE" != "dry-run" ] && [ "$MODE" != "apply" ]; then
  echo "használat: $0 [dry-run|apply]"; exit 2
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
set -a; . ./.env; set +a
: "${DATABASE_URL:?DATABASE_URL hiányzik a .env-ből}"

CONCACAF='01a1fc05-55f7-7261-90bd-4e75c8e2ec08'
ACTOR='agent:w-women-orphans-2026-12-03'
Q() { psql "$DATABASE_URL" -X -q -tA -c "$1"; }

# --- preflight -------------------------------------------------------------
slots=$(Q "SELECT count(*) FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
           WHERE m.competition_id='$CONCACAF' AND t.gender<>'female';")
cm=$(Q "SELECT count(*) FROM core.match WHERE competition_id='$CONCACAF';")
done_=$(Q "SELECT count(*) FROM core.team WHERE id IN (
             '01a2304d-9865-7239-815b-126f400f6992','01a2304d-96ef-72ae-a018-4b34e6208fcb',
             '01a2304d-9f18-759e-a33e-c9d1ea244f08','01a22601-a706-7186-800c-a261f75ddff0',
             '01a220da-f76c-7300-a9b7-c232b8fe66e7');")
PAIRS_SQL="SELECT a.id||' '||b.id FROM core.match a JOIN core.match b
  ON a.kickoff_at=b.kickoff_at AND a.home_team_id=b.home_team_id AND a.away_team_id=b.away_team_id
  JOIN core.competition ca ON ca.id=a.competition_id JOIN core.competition cb ON cb.id=b.competition_id
 WHERE a.competition_id='$CONCACAF' AND cb.name='CONCACAF Play-In'"
pairs=$(Q "$PAIRS_SQL" | wc -l | tr -d ' ')
if [ "$slots" = "0" ] && [ "$done_" = "0" ] && [ "$pairs" = "0" ]; then
  echo "már kész: nincs férfi slot, sem duplikátum entitás, sem CONCACAF pár"; exit 0
fi
[ "$slots" = "0" ] || [ "$slots" = "4" ] || { echo "PIROS: férfi slot=$slots (várt 0 vagy 4)"; exit 1; }
[ "$cm" = "8" ] || { echo "PIROS: CONCACAF meccs=$cm (várt 8)"; exit 1; }
[ "$done_" = "0" ] || [ "$done_" = "5" ] || { echo "PIROS: duplikátum entitás=$done_ (várt 0 vagy 5)"; exit 1; }
[ "$pairs" = "0" ] || [ "$pairs" = "2" ] || { echo "PIROS: CONCACAF pár=$pairs (várt 0 vagy 2)"; exit 1; }
if [ "$slots" = "4" ]; then
  dup=$(Q "WITH map(old_id,new_id) AS (VALUES
      ('01a1fa03-1e6b-7313-9db0-1d49d8ae8e19'::uuid,'01a1fc05-5e50-718f-adcd-aa14042a0d9b'::uuid),
      ('01a1e8a9-8887-7295-a215-637bf7e14836'::uuid,'01a1fc05-5626-710a-97f4-0d76b8a0944a'::uuid),
      ('01a1fb4c-a14b-736a-b1a1-ffcefff668be'::uuid,'01a1fc05-5f5d-7431-850b-bab0ab7fe524'::uuid),
      ('01a1fa03-1dae-7066-b9d7-d26481c38418'::uuid,'01a1fc05-5e85-77a2-bbb4-2c91c10fac74'::uuid))
    SELECT count(*) FROM core.match d
     JOIN map mh ON mh.old_id=d.home_team_id JOIN map ma ON ma.old_id=d.away_team_id
     WHERE d.competition_id='$CONCACAF'
       AND EXISTS (SELECT 1 FROM core.match s WHERE s.id<>d.id
                    AND s.kickoff_at=d.kickoff_at AND s.home_team_id=mh.new_id AND s.away_team_id=ma.new_id);")
  [ "$dup" = "0" ] || { echo "PIROS: repoint után duplikált fixture=$dup (várt 0)"; exit 1; }
fi
echo "preflight OK: CONCACAF férfi slot=$slots, meccs=$cm, duplikátum entitás=$done_, repoint-utáni pár=$pairs"

# 0) A repoint után láthatóvá vált duplikált fixture-ök merge-e (auditált CLI-út).
#    Túlélő a hivatalos WWCQ CONCACAF sor, áldozat a generikus „CONCACAF Play-In” sor.
if [ "$pairs" != "0" ]; then
  while read -r survivor duplicate; do
    [ -n "$survivor" ] || continue
    echo "pair merge: survivor=$survivor duplicate=$duplicate"
    if [ "$MODE" = "apply" ]; then
      ./rust/target/debug/footballctl dedupe pair --survivor "$survivor" --duplicate "$duplicate" \
        --note "2026-12-03: CONCACAF WWCQ Play-In azonos fixture a generikus 'CONCACAF Play-In' sorral; a hivatalos WWCQ CONCACAF sor marad, a generikus bukketsor archiválva" \
        || { echo "PIROS: pair merge hiba"; exit 1; }
    fi
  done <<< "$(Q "$PAIRS_SQL")"
fi

END=$([ "$MODE" = "apply" ] && echo "COMMIT" || echo "ROLLBACK")
STRICT=$([ "$MODE" = "apply" ] && echo "on" || echo "off")
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v strict="$STRICT" <<SQL
\set QUIET on
BEGIN;
SET LOCAL app.strict = :'strict';

-- 1) CONCACAF WWCQ 2 Play-In sor: férfi -> (W) entitás, auditált repoint
WITH map(old_id,new_id) AS (VALUES
    ('01a1fa03-1e6b-7313-9db0-1d49d8ae8e19'::uuid,'01a1fc05-5e50-718f-adcd-aa14042a0d9b'::uuid),
    ('01a1e8a9-8887-7295-a215-637bf7e14836'::uuid,'01a1fc05-5626-710a-97f4-0d76b8a0944a'::uuid),
    ('01a1fb4c-a14b-736a-b1a1-ffcefff668be'::uuid,'01a1fc05-5f5d-7431-850b-bab0ab7fe524'::uuid),
    ('01a1fa03-1dae-7066-b9d7-d26481c38418'::uuid,'01a1fc05-5e85-77a2-bbb4-2c91c10fac74'::uuid)),
target AS (
  SELECT m.id, m.home_team_id, m.away_team_id, mh.new_id AS nh, ma.new_id AS na
  FROM core.match m
  JOIN map mh ON mh.old_id = m.home_team_id
  JOIN map ma ON ma.old_id = m.away_team_id
  WHERE m.competition_id = '$CONCACAF'
),
aud AS (
  INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
  SELECT gen_random_uuid(), '$ACTOR', 'repoint_w_team', 'match', t.id,
         jsonb_build_object('competition_id', '$CONCACAF',
                            'home_before', t.home_team_id, 'away_before', t.away_team_id,
                            'home_after', t.nh, 'away_after', t.na)
  FROM target t RETURNING subject_id
)
UPDATE core.match m SET home_team_id = t.nh, away_team_id = t.na
FROM target t WHERE m.id = t.id;

-- 2) A Germany Women / Latvia Women meccseinek repointja a (W) párra (audit)
WITH map(old_id,new_id) AS (VALUES
    ('01a22601-a706-7186-800c-a261f75ddff0'::uuid,'01a20db2-9f7c-73d5-8498-9ffbfb6a3fda'::uuid),
    ('01a220da-f76c-7300-a9b7-c232b8fe66e7'::uuid,'01a20dcf-73ac-7589-b327-c8ab0ac715fa'::uuid)),
target AS (
  SELECT m.id, m.home_team_id, m.away_team_id,
         COALESCE(mh.new_id, m.home_team_id) AS nh,
         COALESCE(ma.new_id, m.away_team_id) AS na
  FROM core.match m
  LEFT JOIN map mh ON mh.old_id = m.home_team_id
  LEFT JOIN map ma ON ma.old_id = m.away_team_id
  WHERE mh.old_id IS NOT NULL OR ma.old_id IS NOT NULL
),
aud AS (
  INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
  SELECT gen_random_uuid(), '$ACTOR', 'repoint_w_team', 'match', t.id,
         jsonb_build_object('reason', 'orphan_w_entity_merge',
                            'home_before', t.home_team_id, 'away_before', t.away_team_id,
                            'home_after', t.nh, 'away_after', t.na)
  FROM target t RETURNING subject_id
)
UPDATE core.match m SET home_team_id = t.nh, away_team_id = t.na
FROM target t WHERE m.id = t.id;

-- 3) 5 „… Women” duplikátum beolvasztása a (W) entitásba
WITH pairs(old_team, new_team, old_name, new_name) AS (VALUES
    ('01a2304d-9865-7239-815b-126f400f6992'::uuid,'01a20db2-7c78-7245-bc31-02d54bf0c03a'::uuid,'Netherlands Women','Netherlands (W)'),
    ('01a2304d-96ef-72ae-a018-4b34e6208fcb'::uuid,'01a20db2-9a17-71e0-a68c-c8010efc220e'::uuid,'Sweden Women','Sweden (W)'),
    ('01a2304d-9f18-759e-a33e-c9d1ea244f08'::uuid,'01a20db2-82cd-772b-94d0-d67597896909'::uuid,'Switzerland Women','Switzerland (W)'),
    ('01a22601-a706-7186-800c-a261f75ddff0'::uuid,'01a20db2-9f7c-73d5-8498-9ffbfb6a3fda'::uuid,'Germany Women','Germany (W)'),
    ('01a220da-f76c-7300-a9b7-c232b8fe66e7'::uuid,'01a20dcf-73ac-7589-b327-c8ab0ac715fa'::uuid,'Latvia Women','Latvia (W)')),
o AS (
  SELECT t.id AS team_id, t.entity_id, t.name, w.id AS twin_team_id, w.entity_id AS twin_entity_id,
         p.new_name
  FROM pairs p
  JOIN core.team t ON t.id = p.old_team
  JOIN core.team w ON w.id = p.new_team
),
arch AS (
  INSERT INTO ops.entity_merge_archive (id, survivor_entity_id, duplicate_entity_id, note, payload)
  SELECT gen_random_uuid(), o.twin_entity_id, o.entity_id,
         '2026-12-03: W-entitás takarítás, duplikátum „' || o.name || '” -> „' || o.new_name || '” (női felnőtt válogatott, forrás: livescore vs fm)',
         jsonb_build_object('team', to_jsonb(t), 'entity', to_jsonb(e))
  FROM o JOIN core.team t ON t.id = o.team_id JOIN core.entity e ON e.id = o.entity_id
  WHERE NOT EXISTS (SELECT 1 FROM ops.entity_merge_archive a WHERE a.duplicate_entity_id = o.entity_id)
  RETURNING duplicate_entity_id
),
merged AS (
  UPDATE core.entity e SET merged_into_id = o.twin_entity_id
  FROM o WHERE e.id = o.entity_id AND e.merged_into_id IS NULL
  RETURNING e.id
)
DELETE FROM core.team t USING o WHERE t.id = o.team_id;

-- 3b) A beolvasztott entitások refjei és aliasai a survívorra
WITH o AS (
  SELECT e.id AS old_e, e.merged_into_id AS new_e FROM core.entity e
  WHERE e.merged_into_id IS NOT NULL AND e.canonical_name IN
        ('Netherlands Women','Sweden Women','Switzerland Women','Germany Women','Latvia Women')
)
UPDATE identity.source_entity_ref r SET entity_id = o.new_e
FROM o WHERE r.entity_id = o.old_e AND r.status = 'active';

WITH o AS (
  SELECT e.id AS old_e, e.merged_into_id AS new_e FROM core.entity e
  WHERE e.merged_into_id IS NOT NULL AND e.canonical_name IN
        ('Netherlands Women','Sweden Women','Switzerland Women','Germany Women','Latvia Women')
)
INSERT INTO identity.alias (id, entity_id, alias, lang, country_code, gender, age_group, branch, status, method, reviewed_by, reviewed_at)
SELECT gen_random_uuid(), o.new_e, a.alias, a.lang, a.country_code, a.gender, a.age_group,
       a.branch, a.status, a.method, a.reviewed_by, a.reviewed_at
FROM identity.alias a JOIN o ON a.entity_id = o.old_e
ON CONFLICT DO NOTHING;

WITH o AS (
  SELECT e.id AS old_e FROM core.entity e
  WHERE e.merged_into_id IS NOT NULL AND e.canonical_name IN
        ('Netherlands Women','Sweden Women','Switzerland Women','Germany Women','Latvia Women')
)
DELETE FROM identity.alias a USING o WHERE a.entity_id = o.old_e;

-- 4) fail-closed utóellenőrzések
DO \$\$
DECLARE slots int; cm int; dup int; orph int; refs int; moved int;
BEGIN
    SELECT count(*) INTO slots FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
     WHERE m.competition_id = '$CONCACAF' AND t.gender <> 'female';
    IF slots <> 0 THEN RAISE EXCEPTION 'utóellenőrzés: CONCACAF férfi slot=% (várt 0)', slots; END IF;
    SELECT count(*) INTO cm FROM core.match WHERE competition_id = '$CONCACAF';
    IF cm <> 8 THEN RAISE EXCEPTION 'utóellenőrzés: CONCACAF meccs=% (várt 8)', cm; END IF;
    -- A duplikátum-őr cross-competition: a repoint latens párt hozhat felszínre.
    -- Dry-runban a pár-merge még nem futott le, ezért ott csak mérünk.
    SELECT count(*) INTO dup FROM core.match d WHERE d.competition_id = '$CONCACAF'
      AND EXISTS (SELECT 1 FROM core.match s WHERE s.id<>d.id
                  AND s.kickoff_at=d.kickoff_at AND s.home_team_id=d.home_team_id AND s.away_team_id=d.away_team_id);
    IF current_setting('app.strict', true) = 'on' AND dup <> 0 THEN
        RAISE EXCEPTION 'utóellenőrzés: duplikált fixture=% (várt 0)', dup;
    END IF;
    SELECT count(*) INTO orph FROM core.team WHERE id IN (
        '01a2304d-9865-7239-815b-126f400f6992','01a2304d-96ef-72ae-a018-4b34e6208fcb',
        '01a2304d-9f18-759e-a33e-c9d1ea244f08','01a22601-a706-7186-800c-a261f75ddff0',
        '01a220da-f76c-7300-a9b7-c232b8fe66e7');
    IF orph <> 0 THEN RAISE EXCEPTION 'utóellenőrzés: töröletlen duplikátum=% (várt 0)', orph; END IF;
    SELECT count(*) INTO refs FROM identity.source_entity_ref r JOIN core.entity e ON e.id = r.entity_id
     WHERE e.merged_into_id IS NOT NULL AND r.status = 'active';
    IF refs <> 0 THEN RAISE EXCEPTION 'utóellenőrzés: aktív ref összevont entitásra=% (várt 0)', refs; END IF;
    SELECT count(*) INTO moved FROM identity.source_entity_ref r
     WHERE r.entity_id IN ('01a20db2-7c78-7245-bc31-02d54bf0c03a','01a20db2-9a17-71e0-a68c-c8010efc220e',
                           '01a20db2-82cd-772b-94d0-d67597896909','01a20db2-9f7c-73d5-8498-9ffbfb6a3fda',
                           '01a20dcf-73ac-7589-b327-c8ab0ac715fa') AND r.entity_kind='team' AND r.status='active';
    IF moved < 5 THEN RAISE EXCEPTION 'utóellenőrzés: survívor aktív ref=% (várt >=5)', moved; END IF;
END \$\$;

\set QUIET off
SELECT 'concacaf_ferfi_slot' AS mit, count(*)::text AS ertek FROM core.match m
  JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
  WHERE m.competition_id = '$CONCACAF' AND t.gender <> 'female'
UNION ALL
SELECT 'concacaf_meccs', count(*)::text FROM core.match WHERE competition_id='$CONCACAF'
UNION ALL
SELECT 'duplikatum_maradt', count(*)::text FROM core.team WHERE id IN (
    '01a2304d-9865-7239-815b-126f400f6992','01a2304d-96ef-72ae-a018-4b34e6208fcb',
    '01a2304d-9f18-759e-a33e-c9d1ea244f08','01a22601-a706-7186-800c-a261f75ddff0',
    '01a220da-f76c-7300-a9b7-c232b8fe66e7')
UNION ALL
SELECT 'aktualizalt_match', count(*)::text FROM core.match m
  WHERE m.home_team_id IN ('01a20db2-7c78-7245-bc31-02d54bf0c03a','01a20db2-9a17-71e0-a68c-c8010efc220e',
                           '01a20db2-82cd-772b-94d0-d67597896909','01a20db2-9f7c-73d5-8498-9ffbfb6a3fda',
                           '01a20dcf-73ac-7589-b327-c8ab0ac715fa')
     OR m.away_team_id IN ('01a20db2-7c78-7245-bc31-02d54bf0c03a','01a20db2-9a17-71e0-a68c-c8010efc220e',
                           '01a20db2-82cd-772b-94d0-d67597896909','01a20db2-9f7c-73d5-8498-9ffbfb6a3fda',
                           '01a20dcf-73ac-7589-b327-c8ab0ac715fa');

$END;
SQL

echo "== $MODE kész =="
if [ "$MODE" = "apply" ]; then
  echo "ellenőrzés kívül: footballctl integrity + /v1/day 2026-12-02 + /v1/team lista"
fi
