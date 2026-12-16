-- 2026-12-13 — 4 játékvezető országának pótlása (approve_create ország-ág).
--
-- PROBLÉMA
-- Az `approve_create` a kontextust eddig csak `team` fajtánál építette fel,
-- ezért a személyfajták (referee, player, manager) entitásai mindig NULL
-- országot kaptak — akkor is, ha a review-sor kontextusában volt érvényes
-- `country_code`. A javítás után a négy érintett bíró országa utólag
-- pótolható a review-sor kontextusából.
--
-- HATÓKÖR
--   core.entity.country_id (legfeljebb 4 sor) + ops.audit_event.
--   Nem nyúl meccshez, névhez, aliashoz, refhez, review-sorhoz.
--
-- BIZONYÍTÉK (minden sorra, futás közben újra ellenőrizve)
--   1. az entitás él (`merged_into_id IS NULL`), `kind='referee'`;
--   2. az entitás országa most NULL (idempotencia: mást nem írunk át);
--   3. van aktív, `manual_review` source-ref, és a review-sor `approved`;
--   4. a review-sor kontextusában az új kód szerepel;
--   5. a `core.country` sor létezik (nincs ország-találgatás).
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT, a végén ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-13-referee-country-fill.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-13-referee-country-fill.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-13-referee-country-fill-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Pótlási lista: entitás, review-sor, elvárt név, új kód.
CREATE TEMP TABLE want (
    entity_id   uuid PRIMARY KEY,
    queue_id    uuid NOT NULL,
    expect_name text NOT NULL,
    new_cc      text NOT NULL
) ON COMMIT DROP;

INSERT INTO want (entity_id, queue_id, expect_name, new_cc) VALUES
    ('01a26928-9af7-7059-97a9-9c1163800116','01a21167-5cea-7688-8899-3e45b3fe3e75','A Simmonds','GB-SCT'),
    ('01a26928-b313-73d3-b440-23308512b53b','01a21167-5a6d-729c-88cb-85494b07b7ab','C Spence','GB-SCT'),
    ('01a26929-1945-75e0-8644-2e737e9010d8','01a21167-5d3a-75ab-9bab-7df923f3ac6f','R Donaldson','GB-SCT'),
    ('01a26929-2b32-753b-b3a1-92394a7e082d','01a21167-5d7b-7411-989d-b85d4c9dd751','T Denholm','GB-SCT');

-- 2. Besorolás (minden sor, indoklással). Csak a `javítandó` kap írást.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.entity_id, w.queue_id, w.expect_name, w.new_cc,
       e.id IS NOT NULL            AS entity_exists,
       e.kind                      AS entity_kind,
       e.canonical_name,
       e.merged_into_id,
       coalesce(c.code,'NULL')     AS now_cc,
       q.status                    AS queue_status,
       coalesce(q.context->>'country_code','') AS queue_cc,
       (SELECT count(*) FROM identity.source_entity_ref r
         WHERE r.entity_id = w.entity_id AND r.status = 'active'
           AND r.entity_kind = 'referee') AS active_refs,
       nc.id IS NOT NULL           AS country_exists,
       coalesce((SELECT code FROM core.country WHERE id = e.country_id),'NULL') AS now_cc2,
       'x'::text AS status
  FROM want w
  LEFT JOIN core.entity e ON e.id = w.entity_id
  LEFT JOIN core.country c ON c.id = e.country_id
  LEFT JOIN identity.review_queue q ON q.id = w.queue_id
  LEFT JOIN core.country nc ON nc.code = w.new_cc;

UPDATE cls SET status = CASE
    WHEN NOT entity_exists            THEN 'kihagyva: hiányzó entitás'
    WHEN entity_kind <> 'referee'     THEN 'kihagyva: nem referee'
    WHEN merged_into_id IS NOT NULL   THEN 'kihagyva: merge-ölt entitás'
    WHEN canonical_name <> expect_name THEN 'kihagyva: név eltér'
    WHEN now_cc = new_cc              THEN 'már jó'
    WHEN now_cc <> 'NULL'             THEN 'ütközés (más ország)'
    WHEN queue_status <> 'approved'   THEN 'kihagyva: review nem approved'
    WHEN NOT (new_cc = ANY (string_to_array(upper(replace(queue_cc,' ','')), ',')))
                                      THEN 'kihagyva: forrás kód nem egyezik'
    WHEN active_refs = 0              THEN 'kihagyva: nincs aktív ref'
    WHEN NOT country_exists           THEN 'kihagyva: ismeretlen országkód'
    ELSE 'javítandó' END;

-- 3. Őr: számok.
SELECT count(*) AS list_rows,
       count(*) FILTER (WHERE status = 'javítandó')            AS to_fix,
       count(*) FILTER (WHERE status = 'már jó')               AS already_fixed,
       count(*) FILTER (WHERE status = 'ütközés (más ország)') AS conflict,
       count(*) FILTER (WHERE status LIKE 'kihagyva%')         AS skipped
  FROM cls;

-- 4. Soronkénti kép.
SELECT status, expect_name, new_cc, now_cc, queue_cc, active_refs
  FROM cls
 ORDER BY CASE WHEN status = 'javítandó' THEN 0 ELSE 1 END, status, expect_name;

-- 5. Élesítés: csak `-v apply=true` esetén. Egy tranzakció, soronként zárolva.
\if :apply
WITH before AS (
    SELECT e.id, e.country_id AS old_country_id, e.canonical_name, to_jsonb(e) AS old_row
      FROM core.entity e
      JOIN cls ON cls.entity_id = e.id
     WHERE cls.status = 'javítandó'
       FOR UPDATE OF e
),
fixed AS (
    UPDATE core.entity e
       SET country_id = nc.id
      FROM before b
      JOIN cls ON cls.entity_id = b.id
      JOIN core.country nc ON nc.code = cls.new_cc
     WHERE e.id = b.id
       AND e.country_id IS NULL
    RETURNING e.id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'referee_country_fill', 'entity', fi.id,
       jsonb_build_object(
           'policy', 'person-country-from-review-context-2026-12-13',
           'note', 'referee-country-2026-12-13',
           'queue_id', cls.queue_id,
           'name', b.canonical_name,
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'new_cc', cls.new_cc,
           'evidence', 'jóváhagyott referee review-sor country_code-ja; az approve_create ország-ága korábban csak csapatnál épült fel, ezért NULL ország',
           'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN cls ON cls.entity_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 6. Utóellenőrzés (apply után érdemi).
SELECT count(*) FILTER (WHERE c.code = cl.new_cc) AS correct_after,
       count(*) FILTER (WHERE e.country_id IS NULL) AS still_null
  FROM cls cl
  JOIN core.entity e ON e.id = cl.entity_id
  LEFT JOIN core.country c ON c.id = e.country_id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás: scripts/archive/2026-12/corrections-2026-12-13-referee-country-fill-rollback.sql
