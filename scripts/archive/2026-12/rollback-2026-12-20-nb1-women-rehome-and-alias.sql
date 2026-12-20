-- 2026-12-20 — Rollback: a női NB I 2026/27-es meccs átkötésének, a
-- „Női NB I” aliasnak és a női NB I verseny-merge-nek a visszavonása.
-- Policy: nb1-women-rehome-2026-12-20
-- Alapból dry-run; élesítés: -v apply=true. Idempotens.
--
-- Sorrend:
--   1) a 2026-11-18-i meccs vissza a férfi NB I-be (canceled, eredmény nélkül),
--      a kiválasztott provenance vissza a 2026-11-18-i megfigyelésre;
--   2) a „Női NB I” alias törlése a túlélő verseny-entitásról;
--   3) a verseny-merge visszabontása a 01a292f1-ecb0-7585-8530-161ef4f98268
--      archívumból: a 132 db 2025/26-os meccs és a 2025/26 season vissza a
--      Nöi NB I versenyre, a beolvadó core.competition sor és entitás-alias
--      visszaállítása, merged_into_id törlése. (A tipplap source-ref a
--      túlélőn marad, az archívumban a beolvadónak nem volt refje.)
-- Csak akkor ír, ha a policy audit megvan és a rollback audit még nincs.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

-- 1) meccs-visszaállítás célja
CREATE TEMP TABLE target_match ON COMMIT DROP AS
SELECT a.subject_id AS match_id,
       a.detail->'old_row' AS old_row,
       a.detail->'old_provenance' AS old_provenance
  FROM ops.audit_event a
  JOIN core.match m ON m.id = a.subject_id
 WHERE a.action = 'match_competition_rehome'
   AND a.subject_kind = 'match'
   AND a.detail->>'policy' = 'nb1-women-rehome-2026-12-20'
   AND a.subject_id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid
   AND m.competition_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event r
          WHERE r.action = 'match_competition_rehome_rollback'
            AND r.subject_kind = 'match'
            AND r.subject_id = a.subject_id
            AND r.created_at > a.created_at)
 ORDER BY a.created_at DESC
 LIMIT 1;

-- 2) alias-törlés célja
CREATE TEMP TABLE target_alias ON COMMIT DROP AS
SELECT a.subject_id AS entity_id, a.detail->>'alias' AS alias
  FROM ops.audit_event a
  JOIN identity.alias al ON al.entity_id = a.subject_id
                        AND al.alias = a.detail->>'alias'
 WHERE a.action = 'competition_alias_add'
   AND a.subject_kind = 'competition'
   AND a.detail->>'policy' = 'nb1-women-rehome-2026-12-20'
   AND a.subject_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event r
          WHERE r.action = 'competition_alias_remove'
            AND r.subject_kind = 'competition'
            AND r.subject_id = a.subject_id
            AND r.detail->>'policy' = 'nb1-women-rehome-2026-12-20'
            AND r.created_at > a.created_at)
 ORDER BY a.created_at DESC
 LIMIT 1;

-- 3) merge-visszabontás célja
CREATE TEMP TABLE target_merge ON COMMIT DROP AS
SELECT ar.id AS archive_id,
       ar.survivor_entity_id,
       ar.duplicate_entity_id,
       ar.payload
  FROM ops.entity_merge_archive ar
 WHERE ar.id = '01a292f1-ecb0-7585-8530-161ef4f98268'::uuid
   AND ar.survivor_entity_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
   AND ar.duplicate_entity_id = '01a26497-2b6a-7708-94ba-88cb5fedc3b8'::uuid
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event r
          WHERE r.action = 'competition_merge_rollback'
            AND r.subject_kind = 'competition'
            AND r.subject_id = ar.survivor_entity_id
            AND r.detail->>'archive_id' = ar.id::text);

\echo '== ÖSSZESÍTŐ =='
SELECT (SELECT count(*) FROM target_match) AS meccs_visszaallitas,
       (SELECT count(*) FROM target_alias) AS alias_torles,
       (SELECT count(*) FROM target_merge) AS merge_visszabontas;

\if :apply
-- 1) meccs vissza a férfi NB I-be (canceled), eredmény törlése
DELETE FROM core.match_result r
 USING target_match t
 WHERE r.match_id = t.match_id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_rehome_rollback', 'match', t.match_id,
       jsonb_build_object(
         'policy', 'nb1-women-rehome-2026-12-20',
         'reason', 'rollback: a 2026-11-18-i meccs vissza a férfi NB I 2026/27-be, canceled állapotban, eredmény nélkül',
         'restored_row', t.old_row),
       now()
  FROM target_match t;

UPDATE core.match m
   SET competition_id = (t.old_row->>'competition_id')::uuid,
       season_id = (t.old_row->>'season_id')::uuid,
       home_team_id = (t.old_row->>'home_team_id')::uuid,
       away_team_id = (t.old_row->>'away_team_id')::uuid,
       status = t.old_row->>'status',
       round_label = t.old_row->>'round_label',
       updated_at = now()
  FROM target_match t
 WHERE m.id = t.match_id;

-- provenance vissza az 2026-11-18-i megfigyelésre (ahol az audit rögzítette)
UPDATE fact.provenance p
   SET observation_id = (op->>'observation_id')::uuid
  FROM target_match t,
       LATERAL jsonb_array_elements(t.old_provenance) op
 WHERE p.subject_kind = 'match'
   AND p.subject_id = t.match_id
   AND p.field_key = op->>'field_key'
   AND p.is_selected
   AND p.observation_id = '01a207c2-45f3-7647-a3b8-c1f9b85b9d43'::uuid;

-- 2) „Női NB I” alias törlése
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_alias_remove', 'competition', t.entity_id,
       jsonb_build_object(
         'policy', 'nb1-women-rehome-2026-12-20',
         'alias', t.alias,
         'reason', 'rollback: a hozzáadott „Női NB I” alias törlése'),
       now()
  FROM target_alias t;

DELETE FROM identity.alias a
 USING target_alias t
 WHERE a.entity_id = t.entity_id
   AND a.alias = t.alias
   AND a.method = 'manual_review';

-- 3) verseny-merge visszabontása az archívumból
INSERT INTO core.competition
SELECT * FROM jsonb_populate_record(
       null::core.competition,
       (SELECT payload->'competition'->'duplicate' FROM target_merge))
ON CONFLICT (id) DO NOTHING;

UPDATE core.entity e
   SET merged_into_id = NULL
  FROM target_merge t
 WHERE e.id = t.duplicate_entity_id;

UPDATE core.match m
   SET competition_id = t.duplicate_entity_id,
       updated_at = now()
  FROM target_merge t
 WHERE m.competition_id = t.survivor_entity_id
   AND m.id IN (SELECT (x)::uuid FROM jsonb_array_elements_text(t.payload->'match_ids') x);

UPDATE core.season s
   SET competition_id = t.duplicate_entity_id
  FROM target_merge t
 WHERE s.competition_id = t.survivor_entity_id
   AND s.id IN (SELECT (x->>'id')::uuid FROM jsonb_array_elements(t.payload->'seasons') x);

-- a merge által a survivorra tett „Nöi NB I” alias levétele, a beolvadó
-- archív aliasainak visszaállítása
DELETE FROM identity.alias a
 USING target_merge t
 WHERE a.entity_id = t.survivor_entity_id
   AND a.alias = 'Nöi NB I'
   AND a.lang = 'und'
   AND a.country_code = 'HU'
   AND a.method = 'import';

INSERT INTO identity.alias
SELECT * FROM jsonb_populate_recordset(
       null::identity.alias,
       (SELECT payload->'aliases' FROM target_merge))
ON CONFLICT DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_merge_rollback', 'competition', t.survivor_entity_id,
       jsonb_build_object(
         'policy', 'nb1-women-rehome-2026-12-20',
         'archive_id', t.archive_id,
         'duplicate_entity_id', t.duplicate_entity_id,
         'matches_moved_back', jsonb_array_length(t.payload->'match_ids'),
         'seasons_moved_back', jsonb_array_length(t.payload->'seasons'),
         'reason', 'rollback: a Nöi NB I beolvasztásának visszabontása az entity_merge_archive archívumból'),
       now()
  FROM target_merge t;

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, m.status, m.competition_id, m.season_id,
       (SELECT count(*) FROM core.match_result r WHERE r.match_id = m.id) AS result_rows
  FROM core.match m
 WHERE m.id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid;

SELECT c.id, c.name, (SELECT count(*) FROM core.match m WHERE m.competition_id = c.id) AS meccs,
       (SELECT string_agg(s.label, ', ' ORDER BY s.label) FROM core.season s WHERE s.competition_id = c.id) AS seasonok
  FROM core.competition c
 WHERE c.id IN ('01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid,
                '01a26497-2b6a-7708-94ba-88cb5fedc3b8'::uuid)
 ORDER BY c.id;

SELECT e.id, e.canonical_name, e.merged_into_id
  FROM core.entity e
 WHERE e.id IN ('01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid,
                '01a26497-2b6a-7708-94ba-88cb5fedc3b8'::uuid);

COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
