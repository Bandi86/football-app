-- 2026-12-12 — LaLiga 2 [ES] alatti uruguayi meccsek: verseny-hozzárendelés
-- javítása a Segunda División (UY) felé.
--
-- MIÉRT ÜRES A LISTA
-- A 2026-12-12-i dedupe (S318) után nincs olyan LaLiga 2-es sor, amely a
-- Segunda División (UY) egy fordulóját ábrázolná:
--   * 41 sor duplikátum volt, archivalt törlés történt;
--   * a 42. sor (2026-07-11 Huracán–Colón) szintén duplikátum, az is törölve.
-- Ezért a verseny-hozzárendelésre ma 0 jelölt van. A script a szabályt tartja
-- nyilván: ha egy későbbi ingest mégis ilyen sort hoz, az itt javítható.
--
-- SZABÁLY (mikor verseny-hozzárendelés és nem dedupe)
--   Jelölt: LaLiga 2 [ES] sor, ahol MINDKÉT csapat országa UY, ÉS nincs párja
--   a Segunda División (UY) versenyben ugyanazzal a csapatpárral.
--   Ha van pár, a helyes lépés dedupe (nem átírás) — azt ez a script nem
--   kezeli, hogy ne keletkezzen duplikált meccs.
--
-- CÉL
--   A `Segunda División` nevű, UY országú verseny, a sor saját szezonjában.
--   Ha a cél verseny vagy a szezon nem található, a sor kimarad (a script nem
--   találja ki).
--
-- AUDIT
--   `ops.audit_event`, action = `match_competition_reassign`,
--   subject_kind = `match`, batch = `laliga2-competition-reassign-2026-12-12`,
--   detail: old_competition_id, new_competition_id, old_row (teljes előtte-kép),
--   evidence (a szabály szövege).
--
-- IDEMPOTENCIA
--   Csak azt a sort írja, amelyik most is a LaLiga 2 versenyben van.
--   Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-12-laliga2-competition-reassign.sql
--   Élesítés (jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-12-laliga2-competition-reassign.sql
--
-- VISSZAÁLLÁS
--   A relink audit `old_competition_id` mezőjéből; a fájl végén kommentelt
--   blokk, maga is idempotens, saját rollback-audittal.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Cél verseny: Segunda División (UY), a sor saját szezonjával.
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT c.id AS competition_id, c.name, s.id AS season_id, s.label
  FROM core.competition c
  JOIN core.season s ON s.competition_id = c.id
  LEFT JOIN core.country cc ON cc.id = c.country_id
 WHERE c.name = 'Segunda División'
   AND coalesce(cc.code, '') = 'UY';

-- 2. Jelöltek: LaLiga 2-es sor, mindkét csapat UY, nincs párja a célversenyben.
CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT m.id AS match_id, m.competition_id AS old_competition_id,
       m.season_id AS old_season_id, m.kickoff_at, m.status,
       he.canonical_name AS home, ae.canonical_name AS away,
       tgt.competition_id AS new_competition_id, tgt.season_id AS new_season_id
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.entity he ON he.id = h.entity_id
  JOIN core.country hc ON hc.id = h.country_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.entity ae ON ae.id = a.entity_id
  JOIN core.country ac ON ac.id = a.country_id
  JOIN target tgt ON tgt.season_id = m.season_id
 WHERE c.name = 'LaLiga 2'
   AND hc.code = 'UY'
   AND ac.code = 'UY'
   AND NOT EXISTS (
       SELECT 1 FROM core.match p
        WHERE p.competition_id = tgt.competition_id
          AND p.home_team_id = m.home_team_id
          AND p.away_team_id = m.away_team_id);

-- 3. Őr: mennyi a jelölt, és mindegyikhez van-e cél.
SELECT (SELECT count(*) FROM cand)                                AS jeloltek,
       (SELECT count(*) FROM target)                              AS cel_verseny_szezon,
       (SELECT count(*) FROM cand WHERE new_competition_id IS NULL) AS cel_nelkul,
       (SELECT count(*) FROM cand WHERE old_competition_id = new_competition_id) AS mar_a_celon;

SELECT match_id, kickoff_at, status, home, away, new_competition_id
  FROM cand ORDER BY kickoff_at;

-- 4. Élesítés.
\if :apply
WITH before AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m JOIN cand k ON k.match_id = m.id
       FOR UPDATE OF m
),
moved AS (
    UPDATE core.match m
       SET competition_id = k.new_competition_id,
           season_id = coalesce(k.new_season_id, m.season_id)
      FROM cand k
     WHERE m.id = k.match_id
       AND m.competition_id = k.old_competition_id
       AND m.competition_id <> k.new_competition_id
    RETURNING m.id, m.competition_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_competition_reassign', 'match', mv.id,
       jsonb_build_object(
         'batch', 'laliga2-competition-reassign-2026-12-12',
         'reason', 'A meccs a Segunda División Profesional (UY) fordulója; a LaLiga 2 [ES] besorolás hibás.',
         'rule', 'uy_both_teams_no_pair_in_target',
         'old_competition_id', b.old_row->>'competition_id',
         'new_competition_id', mv.competition_id,
         'old_row', b.old_row),
       now()
  FROM moved mv JOIN before b ON b.id = mv.id;
\else
\echo 'DRY-RUN: írás nincs (--apply a végrehajtáshoz).'
\endif

-- 5. Utóellenőrzés.
SELECT count(*) FILTER (WHERE m.competition_id = k.new_competition_id) AS celon,
       count(*) FILTER (WHERE m.competition_id = k.old_competition_id) AS meg_alakulatlan
  FROM cand k JOIN core.match m ON m.id = k.match_id;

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
--            (a.detail->>'old_competition_id')::uuid AS old_competition
--       FROM ops.audit_event a
--      WHERE a.action = 'match_competition_reassign'
--        AND a.detail->>'batch' = 'laliga2-competition-reassign-2026-12-12'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action = 'match_competition_reassign_rollback'
--                           AND r.subject_id = a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m
--        SET competition_id = b.old_competition
--       FROM applied b
--      WHERE m.id = b.id AND m.competition_id <> b.old_competition
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_competition_reassign_rollback', 'match', r.id,
--        jsonb_build_object('batch', 'laliga2-competition-reassign-2026-12-12',
--                           'reason', 'rollback: vissza a LaLiga 2 besorolásra'),
--        now()
--   FROM restored r;
-- COMMIT;
