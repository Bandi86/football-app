-- 2026-12-14 — Primera Nacional: a Colón 2026-07-11-i sorának igazítása a valódi meccshez.
--
-- HÁTTÉR
-- A `01a1e9e9-2d4f-76da-ad8a-e438cde112f2` sor most: Huracán Ingeniero White – Colón,
-- 2026-07-11, 0-2. A valódi meccs: Colón – Central Norte, 2026-07-12, 4-0 (fecha 20).
-- Terv: docs/superpowers/plans/2026-12-14-primera-nacional-colon-central-norte-fix.md
--
-- BIZONYÍTÉK
--  1. Forrás-rekord: `v1-2116896` (Primera Nacional 2026):
--     home `v1t-19368` = Colón, away `v1t-8128` = Central Norte, eredmény 4-0.
--     A sor másik rekordja (`v1-2628063`, „La Liga 2”) adta a mostani oldalakat
--     (v1t-7295 = Huracán Ingeniero White, v1t-19368 = Colón) és a 0-2-t.
--  2. Külső források: ESPN (Colón 4-0 Central Norte, 2026-07-12, Brigadier López),
--     unosantafe.com.ar (2026-07-12: 4-0, fecha 20, gólok Lago 2, Bonanasea 2),
--     ESPN 2026-07-11-i arg.2 lista (Colón nincs a szombati meccsek között).
--  3. A Huracán Ingeniero White valódi klub, de Primera Nacional-meccse csak ez az egy
--     (a többi 18 meccse 2017-es Torneo Regional Federal Amateur).
--
-- HATÓKÖR
--   core.match: home_team_id, away_team_id, kickoff_at, round_label (1 sor)
--   core.match_result: home_ft, away_ft (1 sor)
--   ops.audit_event: 1 sor (apply esetén)
--   Verseny, szezon, állapot, forrás-ref, archívum nem változik.
--
-- ŐRÖK
--   1. a sor létezik, versenye Primera Nacional [AR], a mostani oldalai a várt képet adják;
--   2. a két célcsapat él, nincs merge-ölve, AR, senior férfi;
--   3. a forrás-rekord (`v1-2116896`) payloadja a Colón / Central Norte / 4-0 képet adja;
--   4. nincs duplikáció: a Primera Nacionalban nincs más Colón–Central Norte sor 2026-07-12-én.
--
-- IDEMPOTENCIA
--   Csak akkor ír, ha a hazai csapat még a Huracán Ingeniero White. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-primera-nacional-colon-central-norte.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-primera-nacional-colon-central-norte.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a rollback utasításokat; a fájl végén kommentelt blokk is van,
--   maga is idempotens. Policy: `colon-central-norte-2026-12-14`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. KÍVÁNT ÁLLAPOT (fix azonosítók)
CREATE TEMP TABLE want ON COMMIT DROP AS
SELECT '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'::uuid AS match_id,
       '01a1e9e6-e876-7381-8243-a69d93e74749'::uuid AS new_home_entity,
       '01a20d19-5c1e-74b5-b8de-30e0b2db79b4'::uuid AS new_away_entity,
       '01a1e9e6-e86f-7694-a762-3b6487753869'::uuid AS old_home_entity,
       '2026-07-12 12:00:00+00'::timestamptz        AS new_kickoff,
       '20'::text                                   AS new_round,
       4::smallint                                  AS new_home_ft,
       0::smallint                                  AS new_away_ft;

-- 2. OSZTÁLYOZÁS
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.match_id, m.id IS NOT NULL AS match_exists,
       m.competition_id, c.name AS competition, coalesce(cc.code,'-') AS competition_cc,
       m.season_id, m.kickoff_at, m.kickoff_precision, m.round_label, m.status,
       m.home_team_id, m.home_team_id AS old_home_team_id, m.away_team_id, w.old_home_entity,
       he.id AS he_id, he.canonical_name AS now_home, ae.canonical_name AS now_away,
       nh_t.id AS new_home_team, nh_e.canonical_name AS new_home, nh_e.merged_into_id AS new_home_merged,
       coalesce(nhc.code,'-') AS new_home_cc, nh_t.gender AS new_home_gender, nh_t.age_group AS new_home_age,
       na_t.id AS new_away_team, na_e.canonical_name AS new_away, na_e.merged_into_id AS new_away_merged,
       coalesce(nac.code,'-') AS new_away_cc, na_t.gender AS new_away_gender, na_t.age_group AS new_away_age,
       w.new_kickoff, w.new_round, w.new_home_ft, w.new_away_ft,
       (SELECT res.home_ft FROM core.match_result res WHERE res.match_id = m.id) AS cur_home_ft,
       (SELECT res.away_ft FROM core.match_result res WHERE res.match_id = m.id) AS cur_away_ft,
       (SELECT count(*) FROM stage.observation o
         WHERE o.entity_kind='match' AND o.aspect='match_core' AND o.natural_key='v1-2116896'
           AND jsonb_extract_path_text(o.normalized_payload,'source_home_id')='v1t-19368'
           AND jsonb_extract_path_text(o.normalized_payload,'source_away_id')='v1t-8128'
           AND jsonb_extract_path_text(o.normalized_payload,'result','home_ft')='4'
           AND jsonb_extract_path_text(o.normalized_payload,'result','away_ft')='0') AS source_ok,
       (SELECT count(*) FROM core.match p
         WHERE p.id <> w.match_id AND p.competition_id = m.competition_id
           AND p.home_team_id = nh_t.id AND p.away_team_id = na_t.id
           AND p.kickoff_at::date = w.new_kickoff::date) AS dup_same_day,
       'x'::text AS verdict
  FROM want w
  LEFT JOIN core.match m ON m.id = w.match_id
  LEFT JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
  LEFT JOIN core.team h ON h.id = m.home_team_id
  LEFT JOIN core.entity he ON he.id = h.entity_id
  LEFT JOIN core.team a ON a.id = m.away_team_id
  LEFT JOIN core.entity ae ON ae.id = a.entity_id
  LEFT JOIN core.team nh_t ON nh_t.entity_id = w.new_home_entity
  LEFT JOIN core.entity nh_e ON nh_e.id = nh_t.entity_id
  LEFT JOIN core.country nhc ON nhc.id = nh_t.country_id
  LEFT JOIN core.team na_t ON na_t.entity_id = w.new_away_entity
  LEFT JOIN core.entity na_e ON na_e.id = na_t.entity_id
  LEFT JOIN core.country nac ON nac.id = na_t.country_id;

UPDATE cls SET verdict = CASE
    WHEN NOT match_exists                                  THEN 'kihagyva: hiányzó sor'
    WHEN competition <> 'Primera Nacional' OR competition_cc <> 'AR' THEN 'kihagyva: más verseny'
    WHEN home_team_id = new_home_team AND away_team_id = new_away_team AND round_label = new_round
         AND coalesce(cur_home_ft,-1) = new_home_ft AND coalesce(cur_away_ft,-1) = new_away_ft
                                                          THEN 'már jó'
    WHEN he_id IS DISTINCT FROM old_home_entity            THEN 'ütközés (más hazai csapat)'
    WHEN new_home_team IS NULL OR new_away_team IS NULL    THEN 'kihagyva: hiányzó célcsapat'
    WHEN new_home_merged IS NOT NULL OR new_away_merged IS NOT NULL THEN 'kihagyva: célcsapat merge-ölt'
    WHEN new_home_cc <> 'AR' OR new_away_cc <> 'AR'        THEN 'kihagyva: célcsapat nem AR'
    WHEN new_home_gender <> 'male' OR new_away_gender <> 'male'
      OR new_home_age <> 'senior' OR new_away_age <> 'senior' THEN 'kihagyva: célcsapat kontextus eltér'
    WHEN source_ok = 0                                    THEN 'kihagyva: forrás-egyezés nincs'
    WHEN dup_same_day > 0                                 THEN 'ütközés (duplikált nap)'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS sorok,
       count(*) FILTER (WHERE verdict='javítandó')      AS javitando,
       count(*) FILTER (WHERE verdict='már jó')         AS mar_jo,
       count(*) FILTER (WHERE verdict LIKE 'ütközés%')  AS utkozes,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%') AS kihagyva
  FROM cls;

\echo '== SOR =='
SELECT match_id, competition, competition_cc, now_home, now_away,
       new_home, new_away, kickoff_at AS mostani_kezdes, new_kickoff AS cel_kezdes,
       cur_home_ft||'-'||cur_away_ft AS mostani_eredmeny,
       new_home_ft||'-'||new_away_ft AS cel_eredmeny,
       source_ok, dup_same_day, verdict
  FROM cls;

\echo '== ROLLBACK LISTA =='
SELECT format('UPDATE core.match SET home_team_id=%L, away_team_id=%L, kickoff_at=%L, round_label=%L WHERE id=%L;',
              home_team_id, away_team_id, kickoff_at, round_label, match_id) ||
       format(' UPDATE core.match_result SET home_ft=%s, away_ft=%s WHERE match_id=%L;',
              cur_home_ft, cur_away_ft, match_id) AS rollback_utasitas
  FROM cls WHERE verdict='javítandó';

-- 3. ÍRÁS
\if :apply
WITH before AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m JOIN cls k ON k.match_id = m.id
     WHERE k.verdict = 'javítandó'
       FOR UPDATE OF m
), before_res AS (
    SELECT r.match_id, to_jsonb(r) AS old_row
      FROM core.match_result r JOIN cls k ON k.match_id = r.match_id
     WHERE k.verdict = 'javítandó'
       FOR UPDATE OF r
), moved AS (
    UPDATE core.match m
       SET home_team_id = k.new_home_team,
           away_team_id = k.new_away_team,
           kickoff_at   = k.new_kickoff,
           round_label  = k.new_round,
           updated_at   = now()
      FROM cls k
     WHERE m.id = k.match_id
       AND m.home_team_id = k.old_home_team_id
    RETURNING m.id
), moved_res AS (
    UPDATE core.match_result r
       SET home_ft = k.new_home_ft, away_ft = k.new_away_ft
      FROM cls k
     WHERE r.match_id = k.match_id AND k.verdict = 'javítandó'
    RETURNING r.match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_identity_correction', 'match', mv.id,
       jsonb_build_object(
           'policy', 'colon-central-norte-2026-12-14',
           'batch', 'colon-central-norte-2026-12-14',
           'reason', 'A sor a valódi Colón–Central Norte 2026-07-12-i meccs (4-0, fecha 20); a mostani oldalakat és a 0-2-t a rossz orientációjú v1 rekord adta.',
           'rule', 'source_record_v1_2116896',
           'source_record', 'v1-2116896',
           'old_row', b.old_row,
           'old_result_row', (SELECT br.old_row FROM before_res br WHERE br.match_id = b.id),
           'evidence', jsonb_build_array(
               'stage.observation v1-2116896: home v1t-19368 (Colón), away v1t-8128 (Central Norte), 4-0',
               'ESPN: Colón 4-0 Central Norte, 2026-07-12',
               'unosantafe.com.ar 2026-07-12: 4-0, fecha 20',
               'ESPN arg.2 2026-07-11: Colón nincs a szombati meccsek között')),
       now()
  FROM moved mv JOIN before b ON b.id = mv.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS (dry-runban a jelenlegi állapot) =='
SELECT h.canonical_name AS haza, a.canonical_name AS vendeg, m.kickoff_at, m.round_label,
       res.home_ft||'-'||res.away_ft AS eredmeny
  FROM core.match m
  JOIN core.team th ON th.id=m.home_team_id JOIN core.entity h ON h.id=th.entity_id
  JOIN core.team ta ON ta.id=m.away_team_id JOIN core.entity a ON a.id=ta.entity_id
  LEFT JOIN core.match_result res ON res.match_id=m.id
 WHERE m.id='01a1e9e9-2d4f-76da-ad8a-e438cde112f2';
SELECT count(*) AS dup_colon_central_norte_0712
  FROM core.match p
 WHERE p.home_team_id IN (SELECT id FROM core.team WHERE entity_id='01a1e9e6-e876-7381-8243-a69d93e74749')
   AND p.away_team_id IN (SELECT id FROM core.team WHERE entity_id='01a20d19-5c1e-74b5-b8de-30e0b2db79b4')
   AND p.kickoff_at::date = '2026-07-12';
SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'batch'='colon-central-norte-2026-12-14';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS match_id, a.detail->'old_row' AS old_match,
--            a.detail->'old_result_row' AS old_result, a.created_at
--       FROM ops.audit_event a
--      WHERE a.action='match_identity_correction'
--        AND a.detail->>'policy'='colon-central-norte-2026-12-14'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action='match_identity_correction_rollback'
--                           AND r.subject_id=a.subject_id AND r.created_at > a.created_at)
-- ), restored_match AS (
--     UPDATE core.match m
--        SET home_team_id = (b.old_match->>'home_team_id')::uuid,
--            away_team_id = (b.old_match->>'away_team_id')::uuid,
--            kickoff_at   = (b.old_match->>'kickoff_at')::timestamptz,
--            round_label  = b.old_match->>'round_label',
--            updated_at   = now()
--       FROM applied b
--      WHERE m.id = b.match_id AND m.home_team_id <> (b.old_match->>'home_team_id')::uuid
--     RETURNING m.id
-- ), restored_res AS (
--     UPDATE core.match_result r
--        SET home_ft = (b.old_result->>'home_ft')::smallint,
--            away_ft = (b.old_result->>'away_ft')::smallint
--       FROM applied b
--      WHERE r.match_id = b.match_id AND b.old_result IS NOT NULL
--     RETURNING r.match_id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_identity_correction_rollback', 'match', rm.id,
--        jsonb_build_object('policy','colon-central-norte-2026-12-14',
--                           'reason','rollback: vissza a javítás előtti sorra'), now()
--   FROM restored_match rm;
-- COMMIT;
