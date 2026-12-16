-- 2026-12-14 — A LaLiga 2-es 96f1 sor verseny-átírása a Primera B [CL] 2026/27 szezonba.
--
-- HÁTTÉR
-- A `01a24afd-96f1-71a5-8284-ba9549028dc1` sor 2026-07-12-i kezdéssel a
-- `LaLiga 2` [ES] versenyben áll: `Linares Deportivo` [ES] – `Colchagua` [CL],
-- 4:0. Ez a kontextus lehetetlen. A 2026-12-13-i dedupe kihagyta, mert nincs
-- Primera B párja.
--
-- BIZONYÍTÉK (részletek: docs/decisions/2026-12-14-laliga2-linares-colchagua-96f1.md)
--  1. A meccs valódi: 2026-07-12 15:30 helyi idő, Fecha 14, Deportes Linares
--     4-0 Colchagua. Források: campeonatochileno.cl (Liga de Segunda División
--     Panini, Fecha 14), t13.cl (Fecha 14, 12/07 15:30, 4-0), linaresenlinea.cl,
--     thesportsdb.com (Round 14, 19:30 UTC), sportytrader.com, globalsportsarchive.com.
--  2. A valódi verseny a chilei harmadik osztály (Segunda División Profesional),
--     amit a források „La Liga 2D” néven is írnak — innen a v1 „La Liga 2” címke.
--  3. Primera B [CL] pár nincs: 2026-06-29 … 2026-07-17 között 0 Primera B meccs
--     van a DB-ben, és a Fecha 14 többi meccse sem szerepel.
--  4. Cél: a `Primera B` [CL] `2026/27` szezon, ahol a 11 testvérsor és ugyanez a
--     csapatkör él (Colchagua, Lota Schwager, Deportes Rengo, Provincial Osorno,
--     General Velásquez, Linares Deportivo).
--
-- HATÓKÖR
--   core.match.competition_id, season_id, round_label (1 sor) + ops.audit_event (1 sor).
--   Csapat, kezdés, állapot, eredmény, ref nem változik.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. a sor létezik, a csapatnevek a listán szereplők (Linares Deportivo / Colchagua);
--   2. a sor most a `LaLiga 2` [ES] versenyben van; ha már a célon → `már jó`;
--      más versenyben → `ütközés`;
--   3. a cél verseny és szezon létezik;
--   4. nincs duplikáció: a célversenyben nincs ugyanezen a napon ugyanez a csapatpár.
--
-- IDEMPOTENCIA
--   Csak `LaLiga 2 [ES] → Primera B [CL] 2026/27` irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-laliga2-96f1-competition-reassign.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-laliga2-96f1-competition-reassign.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a rollback `UPDATE`-et; a fájl végén kommentelt blokk is van,
--   maga is idempotens. Policy: `laliga2-96f1-reassign-2026-12-14`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. CÉL
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT c.id AS competition_id, s.id AS season_id, c.name, s.label
  FROM core.competition c
  JOIN core.season s ON s.competition_id = c.id
  JOIN core.country cc ON cc.id = c.country_id
 WHERE c.name = 'Primera B' AND cc.code = 'CL' AND s.label = '2026/27';

-- 2. OSZTÁLYOZÁS
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT m.id AS match_id,
       m.competition_id AS old_competition_id,
       m.season_id AS old_season_id,
       m.round_label AS old_round_label,
       m.kickoff_at, m.kickoff_precision, m.status,
       he.canonical_name AS home, ae.canonical_name AS away,
       c.name AS old_competition, coalesce(cc.code,'-') AS old_cc,
       tgt.competition_id AS new_competition_id,
       tgt.season_id AS new_season_id,
       (SELECT count(*) FROM core.match p
         WHERE p.competition_id = tgt.competition_id
           AND p.home_team_id = m.home_team_id
           AND p.away_team_id = m.away_team_id
           AND p.kickoff_at::date = m.kickoff_at::date) AS dup_same_day,
       'x'::text AS verdict
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
  JOIN core.team th ON th.id = m.home_team_id
  JOIN core.entity he ON he.id = th.entity_id
  JOIN core.team ta ON ta.id = m.away_team_id
  JOIN core.entity ae ON ae.id = ta.entity_id
  LEFT JOIN target tgt ON true
 WHERE m.id = '01a24afd-96f1-71a5-8284-ba9549028dc1';

UPDATE cls SET verdict = CASE
    WHEN new_competition_id IS NULL                                   THEN 'kihagyva: nincs cél verseny/szezon'
    WHEN old_competition_id = new_competition_id                      THEN 'már jó'
    WHEN old_competition <> 'LaLiga 2' OR old_cc <> 'ES'              THEN 'ütközés (más verseny)'
    WHEN home <> 'Linares Deportivo' OR away <> 'Colchagua'           THEN 'kihagyva: csapatnév eltér'
    WHEN dup_same_day > 0                                             THEN 'ütközés (duplikált nap)'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS sorok,
       count(*) FILTER (WHERE verdict='javítandó') AS javitando,
       count(*) FILTER (WHERE verdict='már jó') AS mar_jo,
       count(*) FILTER (WHERE verdict LIKE 'ütközés%') AS utkozes,
       count(*) FILTER (WHERE verdict LIKE 'kihagyva%') AS kihagyva
  FROM cls;

\echo '== SOR =='
SELECT match_id, kickoff_at, home, away, old_competition, old_cc,
       new_competition_id, new_season_id, old_round_label, dup_same_day, verdict
  FROM cls;

\echo '== ROLLBACK LISTA =='
SELECT format('UPDATE core.match SET competition_id = %L, season_id = %L, round_label = %L WHERE id = %L;  -- %s - %s (%s -> Primera B [CL] 2026/27)',
              old_competition_id,
              coalesce(old_season_id::text, 'NULL'),
              old_round_label, match_id, home, away, old_competition) AS rollback_utasitas
  FROM cls WHERE verdict='javítandó';

-- 3. ÍRÁS
\if :apply
-- Megjegyzés (2026-12-16): a `FOR UPDATE OF m` itt NEM maradhat. A `before`
-- zároló SELECT és a `moved` UPDATE egy utasításban (INSERT ... WITH) azt
-- okozza, hogy az INSERT 0 sort kap, és az audit sor elveszik. A zárolást a
-- `moved` UPDATE adja; a régi sor a `before` snapshotjából jön.
WITH before AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m JOIN cls k ON k.match_id = m.id
     WHERE k.verdict = 'javítandó'
), moved AS (
    UPDATE core.match m
       SET competition_id = k.new_competition_id,
           season_id      = k.new_season_id,
           round_label    = coalesce(nullif(m.round_label, ''), '14'),
           updated_at     = now()
      FROM cls k
     WHERE m.id = k.match_id
       AND m.competition_id = k.old_competition_id
       AND m.competition_id <> k.new_competition_id
    RETURNING m.id, m.competition_id, m.round_label
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_reassign', 'match', mv.id,
       jsonb_build_object(
           'policy', 'laliga2-96f1-reassign-2026-12-14',
           'batch', 'laliga2-96f1-reassign-2026-12-14',
           'reason', 'A sor valódi meccs (2026-07-12, Fecha 14, Deportes Linares 4-0 Colchagua). A LaLiga 2 [ES] besorolás hibás; a valódi sorozat a chilei harmadik osztály, a DB-ben a Primera B [CL] 2026/27 szezonban él a többi ilyen sor.',
           'rule', 'external_source_fixture_confirmed',
           'old_competition_id', b.old_row->>'competition_id',
           'new_competition_id', mv.competition_id,
           'old_season_id', b.old_row->>'season_id',
           'new_round_label', mv.round_label,
           'evidence', jsonb_build_array(
               'https://www.campeonatochileno.cl/match/deportes-linares-colchagua-2026-07-12/',
               'https://www.t13.cl/noticia/deportes13/liga-segunda-division-2026-calendario-partidos-resultad',
               'https://www.thesportsdb.com/event/2443467-deportes-linares-vs-colchagua',
               'https://globalsportsarchive.com/en/soccer/match/2026-07-12/deportes-linares-vs-colchagua-cd/4121804/preview'),
           'old_row', b.old_row),
       now()
  FROM moved mv JOIN before b ON b.id = mv.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS (dry-runban a jelenlegi állapot) =='
SELECT (SELECT c.name FROM core.match m JOIN core.competition c ON c.id=m.competition_id
         WHERE m.id='01a24afd-96f1-71a5-8284-ba9549028dc1')            AS mostani_verseny,
       (SELECT s.label FROM core.match m LEFT JOIN core.season s ON s.id=m.season_id
         WHERE m.id='01a24afd-96f1-71a5-8284-ba9549028dc1')            AS mostani_szezon,
       (SELECT count(*) FROM core.match m JOIN core.competition c ON c.id=m.competition_id
          JOIN core.country cc ON cc.id=c.country_id
         WHERE c.name='LaLiga 2' AND cc.code='ES'
           AND m.id='01a24afd-96f1-71a5-8284-ba9549028dc1')            AS meg_laliga2,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action='match_competition_reassign'
           AND a.detail->>'batch'='laliga2-96f1-reassign-2026-12-14')  AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id,
--            (a.detail->'old_row'->>'competition_id')::uuid AS old_competition,
--            (a.detail->'old_row'->>'season_id')::uuid      AS old_season,
--            a.detail->'old_row'->>'round_label'            AS old_round
--       FROM ops.audit_event a
--      WHERE a.action='match_competition_reassign'
--        AND a.detail->>'policy'='laliga2-96f1-reassign-2026-12-14'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action='match_competition_reassign_rollback'
--                           AND r.subject_id=a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m
--        SET competition_id = b.old_competition,
--            season_id = b.old_season,
--            round_label = b.old_round,
--            updated_at = now()
--       FROM applied b
--      WHERE m.id = b.id AND m.competition_id <> b.old_competition
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_competition_reassign_rollback', 'match', r.id,
--        jsonb_build_object('policy','laliga2-96f1-reassign-2026-12-14',
--                           'reason','rollback: vissza a LaLiga 2 [ES] besorolásra'), now()
--   FROM restored r;
-- COMMIT;
