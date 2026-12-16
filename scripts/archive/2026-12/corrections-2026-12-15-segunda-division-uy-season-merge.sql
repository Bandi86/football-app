-- 2026-12-15 — Segunda División [UY]: a két „2026/27” season-sor egyesítése.
--
-- HÁTTÉR
-- A `Segunda División` [UY] (01a1fb4c-cce7-714b-bfb7-a969244b438a) meccseihez
-- két külön core.season sor tartozik, mindkettő „2026/27” címkével:
--   - 01a1e933-6b8a-771b-ad14-028c852c8904  (tulajdonos: LaLiga 2 [ES])  → 30 meccs
--   - 01a1fb4c-cce7-714b-bfb7-a96af8e56bab  (tulajdonos: Segunda División [UY]) → 104 meccs
-- A 30 sor a v1-importból maradt: a versenye már Segunda División [UY], de a
-- season_id a LaLiga 2 2026/27 szezonjára mutat. Mind a 30 forduló nélküli
-- (round_label NULL), 27 `finished`, 3 `canceled`; dátumuk 2026-05-22 … 2026-10-12.
-- A 47 páros dedupe-listán az archivalt 20 duplikátumból 19-nek ugyanez a
-- LaLiga 2 season volt (a már törölt sorok), a mostani 6 élő duplikátumból
-- 3 canceled sora van ebben a szezonban (Atenas–Colon, Colon–Cerrito,
-- Colon–Rentistas), és 1 finished (Oriental–Miramar) — ez a 4 pár a 104 soros
-- cél-szezonnal átfed.
--
-- DÖNTÉS (docs/decisions/2026-12-15-segunda-division-uy-season-merge.md)
-- A helyes szezon a verseny saját 2026/27 szezonja (01a1fb4c-cce7-714b-bfb7-a96af8e56bab):
-- a szezon tulajdonosa a verseny, ugyanazok a csapatok (13 közös klub), a
-- fordulók 12–26 ott vannak, és a 30 sorból 4 pár ehhez a szezonhoz kapcsolódik.
-- A LaLiga 2 [ES] 2026/27 szezonja marad a LaLigáé (456 saját + 67 Primera
-- Nacional + 11 Primera B meccsel); a 30 sor csak átkerül.
-- NEM része ennek a scriptnek: a verseny `2026` címkéjű szezonja (89 meccs,
-- ugyanezek a klubok, forduló nélkül) és a `2026/27` viszonya — az külön döntés
-- (a rendszerben 45 versenynél van évszámos és split-year címke átfedésben).
--
-- HATÓKÖR
--   core.match.season_id (30 sor) + ops.audit_event (ugyanannyi sor).
--   core.season nem változik (nem törlünk és nem módosítunk szezont).
--
-- IDEMPOTENCIA
--   Csak olyan sort ír át, amelynek season_id-je még a régi (LaLiga 2) szezon.
--   Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-segunda-division-uy-season-merge.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-segunda-division-uy-season-merge.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a 30 rollback UPDATE-et (a régi season_id-vel), és a fájl
--   végén kommentelt, idempotens rollback blokk van. Policy:
--   `segunda-division-uy-season-merge-2026-12-15`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Őr: a két szezon létezése, tulajdonosa, címkéje, a cél-szezon versenye,
--    a jelölt-szám és a core.standing hivatkozás (döntési doksi 4.1).
DO $$
DECLARE
    v_old_owner text;
    v_new_owner text;
    v_old_label text;
    v_new_label text;
    v_new_comp  uuid;
    v_cnt       int;
    v_standing  int;
BEGIN
    SELECT c.name, s.label INTO v_old_owner, v_old_label
      FROM core.season s JOIN core.competition c ON c.id = s.competition_id
     WHERE s.id = '01a1e933-6b8a-771b-ad14-028c852c8904';
    SELECT c.name, s.label, s.competition_id INTO v_new_owner, v_new_label, v_new_comp
      FROM core.season s JOIN core.competition c ON c.id = s.competition_id
     WHERE s.id = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab';
    IF v_old_owner IS DISTINCT FROM 'LaLiga 2' OR v_new_owner IS DISTINCT FROM 'Segunda División' THEN
        RAISE EXCEPTION 'őr: a szezon-tulajdonos nem a várt (old=%, new=%)', v_old_owner, v_new_owner;
    END IF;
    IF v_old_label IS DISTINCT FROM '2026/27' OR v_new_label IS DISTINCT FROM '2026/27' THEN
        RAISE EXCEPTION 'őr: a szezoncímke nem a várt (old=%, new=%)', v_old_label, v_new_label;
    END IF;
    IF v_new_comp IS DISTINCT FROM '01a1fb4c-cce7-714b-bfb7-a969244b438a' THEN
        RAISE EXCEPTION 'őr: a cél-szezon nem a Segunda División [UY] versenyé (competition=%)', v_new_comp;
    END IF;
    SELECT count(*) INTO v_cnt
      FROM core.match m
     WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
       AND m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904';
    IF v_cnt NOT IN (27, 30) THEN
        RAISE EXCEPTION 'őr: a várt 30 (vagy dedupe után 27) sor helyett % sor van', v_cnt;
    END IF;
    -- A régi szezonban nem állhat olyan standing sor, amely az érintett
    -- csapatokhoz tartozik (különben a szezon-váltás elárvítaná).
    SELECT count(*) INTO v_standing
      FROM core.standing st
     WHERE st.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904'
       AND st.team_id IN (
           SELECT t.id
             FROM core.match m
             JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
            WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
              AND m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904');
    IF v_standing <> 0 THEN
        RAISE EXCEPTION 'őr: a régi szezonban % standing sor tartozik az érintett csapatokhoz', v_standing;
    END IF;
END $$;

-- 2. Jelöltek.
CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT m.id, m.competition_id, m.season_id AS old_season_id,
       '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'::uuid AS new_season_id,
       m.status, m.round_label, m.kickoff_at, m.kickoff_precision, m.home_team_id, m.away_team_id
  FROM core.match m
 WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
   AND m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904';

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS javitando_sor,
       count(*) FILTER (WHERE status = 'finished') AS finished,
       count(*) FILTER (WHERE status = 'canceled') AS canceled,
       count(*) FILTER (WHERE round_label IS NOT NULL) AS fordulos,
       min((kickoff_at AT TIME ZONE 'Europe/Budapest')::date) AS kezdet,
       max((kickoff_at AT TIME ZONE 'Europe/Budapest')::date) AS veg
  FROM cand;

\echo '== SOROK =='
SELECT c.status, coalesce(c.round_label,'NULL') fordulo, c.kickoff_precision prec,
       to_char(c.kickoff_at AT TIME ZONE 'Europe/Budapest','YYYY-MM-DD HH24:MI') bp,
       eh.canonical_name haza, ea.canonical_name vendeg, c.id AS match_id
  FROM cand c
  JOIN core.team th ON th.id = c.home_team_id JOIN core.entity eh ON eh.id = th.entity_id
  JOIN core.team ta ON ta.id = c.away_team_id JOIN core.entity ea ON ea.id = ta.entity_id
 ORDER BY c.kickoff_at;

\echo '== ÁTFEDÉS a cél-szezon 104 meccsével (azonos csapatpár, <= 2 nap) =='
SELECT count(*) AS atfedo_par
  FROM cand c
  JOIN core.match t ON t.season_id = c.new_season_id AND t.id <> c.id
   AND least(t.home_team_id, t.away_team_id) = least(c.home_team_id, c.away_team_id)
   AND greatest(t.home_team_id, t.away_team_id) = greatest(c.home_team_id, c.away_team_id)
   AND abs(extract(epoch from (t.kickoff_at - c.kickoff_at))) <= 2*86400;

\echo '== ROLLBACK LISTA =='
SELECT format('UPDATE core.match SET season_id = %L WHERE id = %L;  -- %s',
              old_season_id, id, id) AS rollback_utasitas
  FROM cand ORDER BY kickoff_at;

-- 3. ÍRÁS
\if :apply
WITH before AS (
    SELECT m.id, m.season_id AS old_season_id, to_jsonb(m) AS old_row
      FROM core.match m JOIN cand k ON k.id = m.id
     WHERE m.season_id = k.old_season_id
       FOR UPDATE OF m
), moved AS (
    UPDATE core.match m SET season_id = k.new_season_id
      FROM before b JOIN cand k ON k.id = b.id
     WHERE m.id = b.id AND m.season_id = b.old_season_id
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_season_correction', 'match', mv.id,
       jsonb_build_object(
           'policy', 'segunda-division-uy-season-merge-2026-12-15',
           'batch', 'segunda-division-uy-season-merge-2026-12-15',
           'reason', 'A meccs versenye Segunda División [UY]; a season_id korábban a LaLiga 2 [ES] 2026/27 szezonjára mutatott.',
           'competition_id', k.competition_id,
           'from_season_id', b.old_season_id,
           'to_season_id', k.new_season_id,
           'from_season_label', '2026/27',
           'to_season_label', '2026/27',
           'match_status', k.status,
           'old_row', b.old_row),
       now()
  FROM moved mv JOIN before b ON b.id = mv.id JOIN cand k ON k.id = mv.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. Utóellenőrzés (dry-runban a jelenlegi állapot)
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM core.match m
          JOIN core.season s ON s.id = m.season_id
         WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
           AND s.competition_id <> m.competition_id)               AS idegen_seasonu_sor,
       (SELECT count(*) FROM core.match m
         WHERE m.season_id = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab') AS cel_szezon_sor,
       (SELECT count(*) FROM core.match m
         WHERE m.season_id = '01a1e933-6b8a-771b-ad14-028c852c8904') AS laliga2_szezon_sor,
       (SELECT count(*) FROM core.match)                           AS osszes_meccs,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_season_correction'
           AND a.detail->>'batch' = 'segunda-division-uy-season-merge-2026-12-15') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS match_id,
--            (a.detail->>'from_season_id')::uuid AS old_season,
--            a.created_at
--       FROM ops.audit_event a
--      WHERE a.action = 'match_season_correction'
--        AND a.detail->>'policy' = 'segunda-division-uy-season-merge-2026-12-15'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action = 'match_season_correction_rollback'
--                           AND r.subject_id = a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m SET season_id = b.old_season
--       FROM applied b
--      WHERE m.id = b.match_id AND m.season_id <> b.old_season
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_season_correction_rollback', 'match', r.id,
--        jsonb_build_object('policy', 'segunda-division-uy-season-merge-2026-12-15',
--                           'reason', 'rollback: vissza a LaLiga 2 [ES] 2026/27 szezonra',
--                           'to_season_id', '01a1e933-6b8a-771b-ad14-028c852c8904'), now()
--   FROM restored r;
-- COMMIT;
