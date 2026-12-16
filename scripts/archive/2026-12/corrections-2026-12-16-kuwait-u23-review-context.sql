-- 2026-12-16 — Kuwait U23 (soccerway YPYOUEU6) jóváhagyott review-sorának javítása.
--
-- TERV: docs/superpowers/plans/2026-12-16-kuwait-u23-review-context-fix.md
-- Policy: kuwait-u23-review-2026-12-16
--
-- PROBLÉMA
--   A soccerway YPYOUEU6 aktív ref a helyes céltre mutat: Kuwait U23 [KW]
--   (2026-12-11 relink, 2026-12-14 verify). A hozzá tartozó JÓVÁHAGYOTT
--   review-sor viszont a keresztezett 2026-11-17-i observationből
--   "Saudi Arabia U23" nevet és SA országkódot hordoz.
--
-- BIZONYÍTÉK (forrás-oldal)
--   https://www.soccerway.com/team/kuwait/YPYOUEU6/  → "Kuwait U23"
--   https://www.soccerway.com/match/kuwait-YPYOUEU6/saudi-arabia-ULvtOuns/
--   (a két kód ugyanannak a meccsnek a két oldala; YPYOUEU6 = kuwait,
--    ULvtOuns = saudi-arabia)
--   https://www.futbol24.com/team/AFC/Saudi-Arabia-U23 (ellenőrzés)
--   A 2026-12-11-i identity_ref_relink és a 2026-12-14-i verify audit
--   ugyanezt rögzíti (source_name = kuwait, entity_cc = KW).
--
-- MIT ÍR (csak -v apply=true esetén)
--   identity.review_queue 1 sor (id: 01a1e8a8-5a4d-75ea-9eee-b47c5b6da037):
--     proposed_name: 'Saudi Arabia U23' -> 'Kuwait U23'
--     context.country_code: 'SA' -> 'KW'
--     decision_note: kiegészítés a javítás okával
--   + ops.audit_event: action review_queue_correction, old_row, policy.
--   A refhez, entitáshoz, meccshez, observationhöz nem nyúl.
--
-- IDEMPOTENS: ha a sor már Kuwait U23 / KW, 0 UPDATE és 0 új audit.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-16-kuwait-u23-review-context.sql
--   Élesítés (jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-16-kuwait-u23-review-context.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-16-kuwait-u23-review-context.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE want (
    review_id     uuid PRIMARY KEY,
    ref_id        uuid NOT NULL,
    entity_id     uuid NOT NULL,
    old_name      text NOT NULL,
    new_name      text NOT NULL,
    old_cc        text NOT NULL,
    new_cc        text NOT NULL
) ON COMMIT DROP;

INSERT INTO want VALUES (
    '01a1e8a8-5a4d-75ea-9eee-b47c5b6da037',
    '01a1e8a9-8873-763d-9400-3edbfd46f759',
    '01a1e8a9-8877-72de-80e8-25debce863b2',
    'Saudi Arabia U23',
    'Kuwait U23',
    'SA',
    'KW'
);

-- 1. Jelenlegi állapot + őrök.
CREATE TEMP TABLE state ON COMMIT DROP AS
SELECT w.*,
       q.status                                AS review_status,
       q.source_entity_id                      AS review_source_code,
       q.proposed_name                        AS now_name,
       q.context->>'country_code'             AS now_cc,
       q.decided_by, q.decided_at, q.decision_note,
       (r.id IS NOT NULL)                      AS ref_van,
       r.status                                AS ref_status,
       (r.entity_id = w.entity_id)             AS ref_cel_ok,
       e.canonical_name                        AS entity_name,
       e.merged_into_id                        AS entity_merged,
       tc.code                                 AS entity_cc,
       'x'::text                               AS status
  FROM want w
  LEFT JOIN identity.review_queue q ON q.id = w.review_id
  LEFT JOIN identity.source_entity_ref r ON r.id = w.ref_id
  LEFT JOIN core.entity e ON e.id = w.entity_id
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country tc ON tc.id = t.country_id;

UPDATE state SET status = CASE
    WHEN review_status IS NULL OR review_status <> 'approved'
        THEN 'HIBA: a review-sor nem jóváhagyott'
    WHEN review_source_code IS DISTINCT FROM 'YPYOUEU6'
        THEN 'HIBA: a review-sor forráskódja nem YPYOUEU6'
    WHEN NOT ref_van OR ref_status <> 'active'
        THEN 'HIBA: a ref nincs meg vagy nem aktív'
    WHEN NOT ref_cel_ok
        THEN 'HIBA: a ref nem a Kuwait U23 entitásra mutat'
    WHEN entity_merged IS NOT NULL
        THEN 'HIBA: a célentitás merge-ölt'
    WHEN entity_cc IS DISTINCT FROM new_cc
        THEN 'HIBA: a csapat országa ' || coalesce(entity_cc, 'NULL') || ' (várt ' || new_cc || ')'
    WHEN now_name = new_name AND now_cc = new_cc
        THEN 'már jó'
    WHEN now_name = old_name AND now_cc = old_cc
        THEN 'javítandó'
    ELSE 'HIBA: váratlan jelenlegi érték (' || coalesce(now_name, 'NULL') || ' / ' || coalesce(now_cc, 'NULL') || ')'
END;

DO $$
DECLARE bad record;
BEGIN
    FOR bad IN SELECT review_id, status FROM state WHERE status LIKE 'HIBA%' LOOP
        RAISE EXCEPTION 'MEGÁLLVA: % — %', bad.review_id, bad.status;
    END LOOP;
END $$;

-- 2. Soronkénti kép.
SELECT review_id, review_source_code, now_name, new_name, now_cc, new_cc,
       entity_name, entity_cc, ref_status, status
  FROM state;

-- 3. Élesítés.
\if :apply
WITH old AS (
    SELECT s.review_id, s.new_name, s.new_cc, s.now_name, s.now_cc,
           to_jsonb(q) AS old_row
      FROM state s
      JOIN identity.review_queue q ON q.id = s.review_id
     WHERE s.status = 'javítandó'
       FOR UPDATE OF q
),
upd AS (
    UPDATE identity.review_queue q
       SET proposed_name = o.new_name,
           context = CASE
               WHEN q.context ? 'country_code'
                   THEN jsonb_set(q.context, '{country_code}', to_jsonb(o.new_cc))
               ELSE q.context || jsonb_build_object('country_code', o.new_cc)
           END,
           decision_note = coalesce(q.decision_note || ' | ', '')
               || '2026-12-16: forrás-oldali ellenőrzés szerint a soccerway YPYOUEU6 = Kuwait U23 (KW); a 2026-11-17-i keresztezett observation miatt került ide Saudi Arabia U23 / SA. A ref 2026-12-11 óta a Kuwait U23 [KW] entitásra mutat.'
      FROM old o
     WHERE q.id = o.review_id
    RETURNING q.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'review_queue_correction', 'review_queue', u.id,
       jsonb_build_object(
           'policy', 'kuwait-u23-review-2026-12-16',
           'old_row', o.old_row,
           'old', jsonb_build_object('proposed_name', o.now_name, 'country_code', o.now_cc),
           'new', jsonb_build_object('proposed_name', o.new_name, 'country_code', o.new_cc),
           'reason', 'forrás-oldali ellenőrzés: soccerway YPYOUEU6 = Kuwait U23; a review-név 2026-11-17-i keresztezett observationből származik',
           'evidence_url', 'https://www.soccerway.com/team/kuwait/YPYOUEU6/',
           'ref_id', '01a1e8a9-8873-763d-9400-3edbfd46f759',
           'entity_id', '01a1e8a9-8877-72de-80e8-25debce863b2'),
       now()
  FROM upd u JOIN old o ON o.review_id = u.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. Utóellenőrzés (apply után érdemi).
SELECT q.id, q.proposed_name, q.context->>'country_code' AS country_code,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'review_queue_correction'
           AND a.detail->>'policy' = 'kuwait-u23-review-2026-12-16'
           AND a.subject_id = q.id) AS audit_sor
  FROM identity.review_queue q
 WHERE q.id = '01a1e8a8-5a4d-75ea-9eee-b47c5b6da037';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
