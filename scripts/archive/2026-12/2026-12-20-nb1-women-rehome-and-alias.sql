-- 2026-12-20 — NB I (női): a 2026-11-18-i Ferencváros–Győri ETO 0–3 meccs
-- átkötése a női NB I 2026/27 szezonba női csapatokra, az eredmény
-- visszaállítása, valamint a „Női NB I” alias pótlása a túlélő versenyre.
-- Policy: nb1-women-rehome-2026-12-20
--
-- HÁTTÉR
--   A 2026-11-18 14:00 CET-s Ferencváros–Győri ETO 0–3 meccs
--   (01a1ed5a-eb50-77b9-8f29-3f212eef7179) valójában NŐI NB I 2026/27,
--   12. forduló (tipplap-5593937: a 2026-11-18 07:32-i megfigyelés még
--   „NB I” néven, férfi kontextussal és férfi csapatokkal jött létre; a
--   2026-11-23 10:35-i újramegfigyelés már „NB I (női)” versennyel, de a
--   meccshez nem linkelt). A férfi NB I-ből 2026-12-20-án auditáltan
--   kivettük (canceled, üres eredmény) — ez a script a helyére teszi:
--     * verseny: NB I (női) 01a207c2-463f-73f1-8cbe-0dadc06df887
--     * szezon:  2026/27 01a207c2-4641-75b0-942f-ba62c1dd3c43
--     * csapatok: Ferencváros (női) 01a26497-4e85-751c-814f-a3e521ec44be,
--                 Győri ETO (női) 01a26497-4db7-747e-9619-2befe947e2aa
--     * eredmény: 0–3 (tipplap-5593937 + Sofascore/RedScores/FootyStats)
--   A két női NB I verseny-entitás összevonása külön lépésben történt:
--   footballctl identity merge-competition --from 01a26497-2b6a-… --into
--   01a207c2-463f-73f1-… --force --apply (archive: 01a292f1-ecb0-7585-8530-
--   161ef4f98268, audit: competition_merge). Ez a script EHHEZ nem nyúl.
--
-- HATÓKÖR
--   identity.alias: „Női NB I” (reviewed, manual_review, und/HU) a túlélő
--     NB I (női) entitásra (a merge a „Nöi NB I” és „NB I (női)” aliasokat
--     már felvette).
--   core.match: competition_id/season_id/home_team_id/away_team_id,
--     status 'canceled' -> 'finished' (1 sor).
--   core.match_result: 0–3 sor beszúrása (decided_by='ft', validity='valid').
--   fact.provenance: a home_team_id/away_team_id/kickoff_at kiválasztott
--     sora az 2026-11-23-i női megfigyelésre (01a207c2-45f3-7647-a3b8-
--     c1f9b85b9d43) mutat (a korábbi 2026-11-18-i férfi kontextusú
--     megfigyelés 01a1ed5a-e9c8-750b-ae16-4d20de696cf2 helyett).
--   ops.audit_event: competition_alias_add + match_competition_rehome
--     (old_row, old_provenance másolattal).
--   Semmi máshoz nem nyúl (a menü más meccseihez, publish_gate-hez,
--   odds_snapshot-hoz nem).
--
-- IDEMPOTENCIA
--   A cél csak a várt canceled állapotú férfi NB I-es sorból dolgozik, és
--   csak akkor ír, ha a policy audit még nincs meg; második futás 0 írás.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-nb1-women-rehome-and-alias.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target_match ON COMMIT DROP AS
SELECT m.id AS match_id,
       to_jsonb(m) AS old_row,
       (SELECT coalesce(jsonb_agg(to_jsonb(p)), '[]'::jsonb)
          FROM fact.provenance p
         WHERE p.subject_kind = 'match'
           AND p.subject_id = m.id
           AND p.field_key IN ('home_team_id', 'away_team_id', 'kickoff_at')
           AND p.is_selected) AS old_provenance
  FROM core.match m
  JOIN core.competition tc ON tc.id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
                          AND tc.name = 'NB I (női)'
  JOIN core.season ts ON ts.id = '01a207c2-4641-75b0-942f-ba62c1dd3c43'::uuid
                    AND ts.competition_id = tc.id
                    AND ts.label = '2026/27'
  JOIN core.team ht ON ht.id = '01a26497-4e85-751c-814f-a3e521ec44be'::uuid
                   AND ht.gender = 'female' AND ht.branch = 'women'
  JOIN core.team at ON at.id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid
                   AND at.gender = 'female' AND at.branch = 'women'
  JOIN stage.observation no ON no.id = '01a207c2-45f3-7647-a3b8-c1f9b85b9d43'::uuid
                          AND no.natural_key = 'tipplap-5593937'
                          AND no.normalized_payload->'competition'->>'name' = 'NB I (női)'
 WHERE m.id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid
   AND m.competition_id = '01a1ed5a-eb3f-73b3-9770-6f2dac1a74e4'::uuid
   AND m.season_id = '01a1ed5a-eb3f-73b3-9770-6f2e5db0d952'::uuid
   AND m.status = 'canceled'
   AND m.kickoff_at = '2026-11-18 14:00:00+01'::timestamptz
   AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
   AND NOT EXISTS (
         SELECT 1 FROM ops.audit_event a
          WHERE a.action = 'match_competition_rehome'
            AND a.subject_kind = 'match'
            AND a.subject_id = m.id
            AND a.detail->>'policy' = 'nb1-women-rehome-2026-12-20');

DO $$
DECLARE
  n integer;
  applied integer;
BEGIN
  SELECT count(*) INTO n FROM target_match;
  SELECT count(*) INTO applied
    FROM ops.audit_event
   WHERE action = 'match_competition_rehome'
     AND detail->>'policy' = 'nb1-women-rehome-2026-12-20';
  IF n <> 1 AND applied = 0 THEN
    RAISE EXCEPTION 'előfeltétel: a canceled férfi NB I-es meccs helyett % sor található (eltérő állapot)', n;
  END IF;
END $$;

\echo '== CÉL (dry-run) =='
SELECT match_id, old_row->>'status' AS old_status,
       old_row->>'competition_id' AS old_competition_id,
       jsonb_array_length(old_provenance) AS old_provenance_rows
  FROM target_match;

\if :apply
-- 1) „Női NB I” alias a túlélő versenyre (ha még nincs)
WITH ins AS (
    INSERT INTO identity.alias
        (id, entity_id, alias, lang, country_code, status, method)
    SELECT gen_random_uuid(), '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid,
           'Női NB I', 'und', 'HU', 'reviewed', 'manual_review'
     WHERE NOT EXISTS (
           SELECT 1 FROM identity.alias a
            WHERE a.entity_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
              AND a.alias = 'Női NB I')
    ON CONFLICT DO NOTHING
    RETURNING id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_alias_add', 'competition',
       '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid,
       jsonb_build_object(
         'policy', 'nb1-women-rehome-2026-12-20',
         'alias', 'Női NB I',
         'lang', 'und',
         'country_code', 'HU',
         'method', 'manual_review',
         'note', 'A női NB I kanonikus neve „NB I (női)”; a magyar helyesírású „Női NB I” alias a túlélő versenyre (a merge „Nöi NB I” és „NB I (női)” aliasokat vett fel).'),
       now()
  FROM ins;

-- 2) meccs átkötése a női NB I 2026/27-be női csapatokkal + audit
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_rehome', 'match', t.match_id,
       jsonb_build_object(
         'policy', 'nb1-women-rehome-2026-12-20',
         'note', 'NB I (női) 2026/27, 12. forduló: Ferencváros (női) 0–3 Győri ETO (női); a 2026-11-18-i férfi NB I-es felvitel (férfi csapatokkal, kézi 0–3 eredménnyel) helyesbítése. Forrás: tipplap-5593937 (2026-11-23, NB I (női)) + Sofascore/RedScores/FootyStats.',
         'old_row', t.old_row,
         'old_provenance', t.old_provenance,
         'new_competition_id', '01a207c2-463f-73f1-8cbe-0dadc06df887',
         'new_season_id', '01a207c2-4641-75b0-942f-ba62c1dd3c43',
         'new_home_team_id', '01a26497-4e85-751c-814f-a3e521ec44be',
         'new_away_team_id', '01a26497-4db7-747e-9619-2befe947e2aa',
         'new_status', 'finished',
         'new_result', jsonb_build_object('home_ft', 0, 'away_ft', 3)),
       now()
  FROM target_match t;

UPDATE core.match m
   SET competition_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid,
       season_id = '01a207c2-4641-75b0-942f-ba62c1dd3c43'::uuid,
       home_team_id = '01a26497-4e85-751c-814f-a3e521ec44be'::uuid,
       away_team_id = '01a26497-4db7-747e-9619-2befe947e2aa'::uuid,
       status = 'finished',
       updated_at = now()
  FROM target_match t
 WHERE m.id = t.match_id;

INSERT INTO core.match_result
    (match_id, home_ft, away_ft, validity, decided_at, reason, decided_by)
SELECT t.match_id, 0, 3, 'valid', now(),
       'NB I (női) 2026/27, 12. forduló: Ferencváros (női) 0–3 Győri ETO (női); tipplap-5593937 (2026-11-23, NB I (női)) + Sofascore/RedScores/FootyStats; a 2026-11-18-i férfi NB I-es felvitel helyesbítése.',
       'ft'
  FROM target_match t
ON CONFLICT (match_id) DO NOTHING;

-- 3) a kiválasztott provenance a női megfigyelésre mutasson
UPDATE fact.provenance p
   SET observation_id = '01a207c2-45f3-7647-a3b8-c1f9b85b9d43'::uuid
  FROM target_match t
 WHERE p.subject_kind = 'match'
   AND p.subject_id = t.match_id
   AND p.field_key IN ('home_team_id', 'away_team_id', 'kickoff_at')
   AND p.is_selected
   AND p.observation_id = '01a1ed5a-e9c8-750b-ae16-4d20de696cf2'::uuid;

\echo '== UTÓELLENŐRZÉS =='
SELECT m.id, m.status, m.competition_id, m.season_id, m.home_team_id, m.away_team_id,
       r.home_ft, r.away_ft, r.decided_by
  FROM core.match m
  JOIN core.match_result r ON r.match_id = m.id
 WHERE m.id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid;

SELECT count(*) AS noi_2026_27_meccs
  FROM core.match
 WHERE competition_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
   AND season_id = '01a207c2-4641-75b0-942f-ba62c1dd3c43'::uuid;

SELECT count(*) AS noi_2025_26_meccs
  FROM core.match
 WHERE competition_id = '01a207c2-463f-73f1-8cbe-0dadc06df887'::uuid
   AND season_id = '01a26497-2b6b-77b1-9677-b72db1ab83f4'::uuid;

SELECT count(*) AS ferfi_nb1_meccs
  FROM core.match
 WHERE competition_id = '01a1ed5a-eb3f-73b3-9770-6f2dac1a74e4'::uuid;

SELECT p.field_key, p.observation_id, o.normalized_payload->'competition'->>'name' AS comp
  FROM fact.provenance p
  JOIN stage.observation o ON o.id = p.observation_id
 WHERE p.subject_kind = 'match'
   AND p.subject_id = '01a1ed5a-eb50-77b9-8f29-3f212eef7179'::uuid
   AND p.field_key IN ('home_team_id', 'away_team_id', 'kickoff_at')
   AND p.is_selected
 ORDER BY 1;

COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
