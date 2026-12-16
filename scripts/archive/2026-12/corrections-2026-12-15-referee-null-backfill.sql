-- 2026-12-15 — referee_entity_id backfill azokra a meccsekre, amelyeknek van
-- forrás bíró-sora (fact.match_official role='referee') és a forrás neve
-- pontosan 1 aktív referee entitásra oldódik, de referee_entity_id NULL.
--
-- TERV: docs/superpowers/plans/2026-12-15-referee-null-backfill.md
-- ELLENŐRZÉS: scripts/archive/2026-12/check-2026-12-15-referee-null-backfill.sql (read-only)
-- VISSZAÁLLÁS: scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql
--
-- FELOLDÁS (szigorú, nincs fuzzy, nincs ország-találgatás)
--   Egy forrás név pontosan akkor oldódik fel, ha a foldolt neve
--   (identity.fold_name) pontosan egy aktív referee entitásra illeszkedik:
--     - core.entity.kind = 'referee' AND merged_into_id IS NULL, ÉS
--     - vagy fold(canonical_name) = fold(név),
--       vagy van status='reviewed' identity.alias, aminek fold(alias) = fold(név).
--   Egy meccs akkor 'javítandó', ha MINDEN official referee sora feloldódik
--   (nincs többjelöltes vagy feloldhatatlan sor), és az összes sor ugyanarra
--   az EGY entitásra mutat. Minden más eset kimarad és listázódik.
--
-- HATÓKÖR
--   core.match.referee_entity_id (csak ahol most NULL) + updated_at = now()
--   + ops.audit_event sor meccsenként (action='referee_null_backfill',
--   detail: policy, batch, old_referee_entity_id, new_referee_entity_id,
--   official_rows, old_row = a meccs teljes előtte-állapota).
--   Nem nyúl: fact.match_official, core.entity, identity.alias, egyéb meccs-oszlop.
--
-- IDEMPOTENCIA
--   A lista csak referee_entity_id IS NULL sorokat vesz fel; a második futás
--   0 sort frissít és 0 auditot ír.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT + temp táblák, a végén ROLLBACK):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -f scripts/archive/2026-12/corrections-2026-12-15-referee-null-backfill.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--       -v apply=true -f scripts/archive/2026-12/corrections-2026-12-15-referee-null-backfill.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;
SET LOCAL statement_timeout = '300s';

-- 1. Forrás bíró-sorok (minden forrás, role='referee').
CREATE TEMP TABLE mo ON COMMIT DROP AS
SELECT o.match_id, o.source_id, o.name
  FROM fact.match_official o
 WHERE o.role = 'referee';

-- 2. Egyedi forrás-nevek a feloldáshoz.
CREATE TEMP TABLE names ON COMMIT DROP AS
SELECT DISTINCT name FROM mo;

-- 3. Névenkénti jelölt entitások: aktív referee entitás kanonikus neve vagy
--    reviewed aliasa foldolva pontosan egyezik a forrás névvel.
CREATE TEMP TABLE cand ON COMMIT DROP AS
SELECT fn, array_agg(DISTINCT entity_id ORDER BY entity_id) AS ents
  FROM (
        SELECT identity.fold_name(n.name) AS fn, e.id AS entity_id
          FROM names n
          JOIN core.entity e
            ON e.kind = 'referee'
           AND e.merged_into_id IS NULL
           AND identity.fold_name(e.canonical_name) = identity.fold_name(n.name)
        UNION
        SELECT identity.fold_name(n.name) AS fn, a.entity_id
          FROM names n
          JOIN identity.alias a
            ON identity.fold_name(a.alias) = identity.fold_name(n.name)
           AND a.status = 'reviewed'
          JOIN core.entity e
            ON e.id = a.entity_id
           AND e.kind = 'referee'
           AND e.merged_into_id IS NULL
       ) u
 GROUP BY fn;

-- 4. Soronkénti feloldás a referee_entity_id = NULL meccsekre.
CREATE TEMP TABLE res ON COMMIT DROP AS
SELECT m.id AS match_id,
       mo.name,
       mo.source_id,
       s.code AS source_code,
       cand.ents,
       (cand.ents IS NOT NULL AND cardinality(cand.ents) = 1) AS egyertelmu
  FROM core.match m
  JOIN mo ON mo.match_id = m.id
  JOIN ops.source s ON s.id = mo.source_id
  LEFT JOIN cand ON cand.fn = identity.fold_name(mo.name)
 WHERE m.referee_entity_id IS NULL;

-- 5. Meccs-szintű besorolás: minden sor feloldódik-e, és ugyanarra az 1
--    entitásra-e.
CREATE TEMP TABLE cls ON COMMIT DROP AS
WITH mc AS (
    SELECT match_id,
           count(*) AS official_rows,
           count(*) FILTER (WHERE egyertelmu) AS resolved_rows,
           count(*) FILTER (WHERE NOT egyertelmu AND cardinality(ents) > 1) AS ambiguous_rows,
           count(*) FILTER (WHERE NOT egyertelmu AND COALESCE(cardinality(ents), 0) = 0) AS unmatched_rows,
           (array_agg(DISTINCT ents[1]) FILTER (WHERE egyertelmu)) AS jeloltek
      FROM res
     GROUP BY match_id
)
SELECT mc.match_id,
       mc.official_rows,
       mc.resolved_rows,
       mc.ambiguous_rows,
       mc.unmatched_rows,
       mc.jeloltek,
       mc.jeloltek[1] AS entity_id,
       'x'::text AS verdict
  FROM mc;

UPDATE cls SET verdict = CASE
    WHEN official_rows = resolved_rows
     AND ambiguous_rows = 0
     AND unmatched_rows = 0
     AND cardinality(jeloltek) = 1
     AND EXISTS (SELECT 1 FROM core.entity e
                  WHERE e.id = cls.entity_id
                    AND e.kind = 'referee'
                    AND e.merged_into_id IS NULL)
        THEN 'javítandó'
    WHEN ambiguous_rows > 0 OR cardinality(jeloltek) > 1
        THEN 'kihagyva: több entitásra oldódó név'
    WHEN unmatched_rows > 0 OR cardinality(jeloltek) = 0
        THEN 'kihagyva: nincs egyértelmű jelölt'
    ELSE 'kihagyva: ismeretlen ok'
  END;

-- Bizonyíték a naplóhoz (meccsenként az official sorok forrása + neve).
CREATE TEMP TABLE ev ON COMMIT DROP AS
SELECT match_id,
       jsonb_agg(jsonb_build_object('source_code', source_code,
                                    'name', name,
                                    'source_id', source_id)
                 ORDER BY source_code, name) AS official_rows
  FROM res
 GROUP BY match_id;

-- 6. Írásra kerülő lista (csak 'javítandó').
CREATE TEMP TABLE plan ON COMMIT DROP AS
SELECT c.match_id,
       c.entity_id AS new_referee_entity_id,
       e.canonical_name AS new_referee_name,
       ev.official_rows
  FROM cls c
  JOIN core.entity e ON e.id = c.entity_id
  JOIN ev ON ev.match_id = c.match_id
 WHERE c.verdict = 'javítandó';

-- 7. Dry-run kép: összesítő, kihagyottak, kiválasztott entitások, minta.
\echo '== ÖSSZESÍTŐ =='
SELECT (SELECT count(*) FROM cls) AS null_ref_meccs_official_sorral,
       (SELECT count(*) FROM cls WHERE verdict = 'javítandó') AS javitando,
       (SELECT count(*) FROM cls WHERE verdict <> 'javítandó') AS kihagyott,
       (SELECT count(*) FROM plan) AS backfill_meccsek,
       (SELECT count(DISTINCT new_referee_entity_id) FROM plan) AS erintett_entitas,
       (SELECT count(*) FROM ev WHERE match_id IN (SELECT match_id FROM plan)) AS official_sorok_backfill;

\echo '== FORRÁSOK A BACKFILLBEN =='
SELECT s.code, count(*) AS official_sorok, count(DISTINCT r.match_id) AS meccsek
  FROM res r JOIN ops.source s ON s.id = r.source_id
 WHERE r.match_id IN (SELECT match_id FROM plan)
 GROUP BY 1 ORDER BY 2 DESC;

\echo '== ENTITÁS-REF FORRÁSOK (a backfill cél-entitásai) =='
SELECT s.code, r.status, count(DISTINCT r.entity_id) AS entitasok
  FROM plan p
  JOIN identity.source_entity_ref r
    ON r.entity_id = p.new_referee_entity_id AND r.entity_kind = 'referee'
  JOIN ops.source s ON s.id = r.source_id
 GROUP BY 1, 2 ORDER BY 3 DESC;

\echo '== KIHAGYOTT MECCSek (elvárt: 4) =='
SELECT c.match_id, c.verdict, c.official_rows, c.resolved_rows,
       c.ambiguous_rows, c.unmatched_rows,
       (SELECT string_agg(x.source_code || ':' || x.name, ' | ')
          FROM res x WHERE x.match_id = c.match_id) AS official_nevek,
       (SELECT string_agg(e.canonical_name, ' | ' ORDER BY e.canonical_name)
          FROM res x, unnest(x.ents) jid
          JOIN core.entity e ON e.id = jid
         WHERE x.match_id = c.match_id AND cardinality(x.ents) > 1) AS jelolt_entitasok
  FROM cls c
 WHERE c.verdict <> 'javítandó'
 ORDER BY c.match_id;

\echo '== TOP 10 CÉL-ENTITÁS (meccsszám) =='
SELECT p.new_referee_name, p.new_referee_entity_id, count(*) AS meccsek
  FROM plan p
 GROUP BY 1, 2 ORDER BY 3 DESC, 1 LIMIT 10;

\echo '== MINTA (5 meccs) =='
SELECT p.match_id, p.new_referee_name, p.official_rows
  FROM plan p
 ORDER BY p.match_id LIMIT 5;

-- 8. Írás: csak -v apply=true esetén. Egy tranzakció, soronként FOR UPDATE,
--    old_row audit meccsenként.
\if :apply
WITH before AS (
    SELECT m.id,
           m.referee_entity_id AS old_referee_entity_id,
           to_jsonb(m) AS old_row,
           p.new_referee_entity_id,
           p.official_rows
      FROM core.match m
      JOIN plan p ON p.match_id = m.id
     WHERE m.referee_entity_id IS NULL
       FOR UPDATE OF m
),
upd AS (
    UPDATE core.match m
       SET referee_entity_id = b.new_referee_entity_id,
           updated_at = now()
      FROM before b
     WHERE m.id = b.id
       AND m.referee_entity_id IS NULL
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'referee_null_backfill', 'match', u.id,
       jsonb_build_object(
           'policy', 'referee-null-backfill-2026-12-15',
           'batch', 'referee-null-backfill-2026-12-15',
           'reason', 'van forrás bíró-sor; a forrás név pontosan 1 aktív referee entitásra oldódik; referee_entity_id NULL volt',
           'rule', 'fold(canonical_name) vagy fold(reviewed alias) pontos egyezés; nincs fuzzy',
           'old_referee_entity_id', b.old_referee_entity_id,
           'new_referee_entity_id', b.new_referee_entity_id,
           'official_rows', b.official_rows,
           'old_row', b.old_row),
       now()
  FROM upd u
  JOIN before b ON b.id = u.id;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 9. Utóellenőrzés (dry-runban a jelenlegi állapot; apply után az új).
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM cls WHERE verdict = 'javítandó') AS meg_javitando_meccs,
       (SELECT count(*) FROM cls WHERE verdict = 'javítandó'
           AND (SELECT m.referee_entity_id FROM core.match m WHERE m.id = cls.match_id) IS NOT NULL) AS cel_meccs_kitoltve,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'referee_null_backfill'
           AND a.detail->>'policy' = 'referee-null-backfill-2026-12-15') AS audit_sor,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'referee_null_backfill_rollback'
           AND a.detail->>'policy' = 'referee-null-backfill-2026-12-15') AS audit_rollback_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás: scripts/archive/2026-12/rollback-2026-12-15-referee-null-backfill.sql
-- (dry-run alapból, -v apply=true ír; az audit old_row/referee mezőjéből).
