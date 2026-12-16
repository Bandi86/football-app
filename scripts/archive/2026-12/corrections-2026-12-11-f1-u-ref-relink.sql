-- 2026-12-11 — F1: ifjúsági (U-marker) team-refek relinkje
--
-- FIGYELEM — INCIDENS. Ez a fájl a név-alapú szabályt tartalmazza, amelyről
-- kiderült, hogy keresztezett refeknél téves (a review-név az ellenfél). A
-- helyes szabály a tervé: régi entitás országa + marker. A batch audit sora
-- törlődött, ezért a pontos visszaállítási lista nem áll rendelkezésre.
-- Részletek és a nyitott döntés: docs/decisions/2026-12-11-f1-relink-incident.md
-- Újrafuttatás előtt a döntést rögzíteni kell.
--
-- Batch: 'u-ref-relink-2026-12-10' (a docs/superpowers/plans/2026-12-10-team-ref-repair.md
-- 10.3 F1 szakasza szerinti jelölés).
--
-- MIÉRT JAVÍTOTT
-- Az első F1 futás a terv szabályát használta: „a jelenlegi cél neve + U<kor>”.
-- Az ellenőrzés kimutatta, hogy ez keresztezett refeknél téves: 117 mozgatott
-- refből 50-nél a jóváhagyott review-név más ország youth csapatát adja, mint
-- a régi cél. A forrás igazsága a review_queue APPROVED sora (a bootstrap
-- döntés), nem a régi entitás. Ez a script ezért:
--   1. visszaállítja az első futás 117 refjét a régi entitásra (auditálva),
--   2. törli az első futás téves audit sorait,
--   3. név-alapú szabállyal relinkel.
--
-- SZABÁLY (determinisztikus, fail-closed)
--   1. aktív team-ref, amelynek review-sora U-markeres nevet ad, és a
--      jelenlegi cél senior csapat;
--   2. a refhez pontosan egy APPROVED review-sor tartozik; ennek neve,
--      neme (context.gender) és ország-kódja (context.country_code, az 'XX'
--      és a NULL ismeretlen) adja a célt;
--   3. a cél pontosan egy nem merge-ölt youth entitás, egyező nemmel és
--      ország-kóddal;
--   4. ha bármelyik feltétel nem teljesül, a ref KIMARAD (kézi döntés).
--
-- MÉRT ÁLLAPOT (2026-12-11)
--   U-markeres ref senior célon: 126
--   egyértelmű, név-alapú cél:   126
--   ebből változás:              124 (2 már jó helyen volt: a 2026-12-11-i
--                                három U19 relink miatt)
--   kimarad:                     0
--   A terv 630 „sora” review-sor volt; a valódi egység a ref.
--
-- IDEMPOTENCIA
-- A visszaállítás és a relink is feltételes UPDATE; ismételt futás 0 sor.
--
-- VISSZAÁLLÍTÁS (a teljes lista az auditból)
--   BEGIN;
--   UPDATE identity.source_entity_ref r
--      SET entity_id = (a.detail->>'old_entity_id')::uuid
--     FROM ops.audit_event a
--    WHERE a.action = 'identity_ref_relink'
--      AND a.detail->>'batch' = 'u-ref-relink-2026-12-10'
--      AND r.id = a.subject_id
--      AND r.entity_id = (a.detail->>'new_entity_id')::uuid;
--   DELETE FROM ops.audit_event
--    WHERE action = 'identity_ref_relink'
--      AND detail->>'batch' = 'u-ref-relink-2026-12-10';
--   COMMIT;

BEGIN;

-- 1) Az első, téves futás visszaállítása.
CREATE TEMP TABLE revert ON COMMIT DROP AS
SELECT a.subject_id AS ref_id,
       (a.detail->>'old_entity_id')::uuid AS old_entity,
       (a.detail->>'new_entity_id')::uuid AS new_entity
  FROM ops.audit_event a
 WHERE a.action = 'identity_ref_relink'
   AND a.detail->>'batch' = 'u-ref-relink-2026-12-10'
   AND coalesce(a.detail->>'rule', '') <> 'approved_review_name';

WITH reverted AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = v.old_entity
      FROM revert v
     WHERE r.id = v.ref_id
       AND r.entity_id = v.new_entity
    RETURNING r.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink_rollback', 'source_entity_ref', r.id,
       jsonb_build_object(
         'batch', 'u-ref-relink-2026-12-10',
         'reason', 'Az első F1 futás a régi entitás nevére relinkelt; keresztezett refeknél ez téves cél. Visszaállítás a név-alapú újrafuttatás előtt.',
         'count', (SELECT count(*) FROM revert))
  FROM reverted r;

DELETE FROM ops.audit_event
 WHERE action = 'identity_ref_relink'
   AND detail->>'batch' = 'u-ref-relink-2026-12-10'
   AND coalesce(detail->>'rule', '') <> 'approved_review_name';

-- 2) Név-alapú terv.
CREATE TEMP TABLE f1_pick ON COMMIT DROP AS
WITH base AS (
  SELECT DISTINCT r.id AS ref_id, r.source_id, r.source_entity_id,
         r.entity_id AS old_entity, e.canonical_name AS old_name
    FROM identity.review_queue q
    JOIN identity.source_entity_ref r
      ON r.source_id = q.source_id AND r.entity_kind = 'team'
     AND r.source_entity_id = q.source_entity_id AND r.status = 'active'
    JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team' AND e.merged_into_id IS NULL
    JOIN core.team t ON t.id = e.id AND t.age_group = 'senior'
   WHERE q.entity_kind = 'team'
     AND q.proposed_name ~* '(^|\s|\()u[-\s]?[0-9]{2}(\s|\)|$)'
), appr AS (
  SELECT b.ref_id, b.source_id, b.source_entity_id, b.old_entity, b.old_name,
         count(*) AS approved_rows,
         min(q.proposed_name) AS approved_name,
         min(q.context->>'gender') AS approved_gender,
         min(nullif(q.context->>'country_code', 'XX')) AS approved_cc
    FROM base b
    JOIN identity.review_queue q
      ON q.entity_kind = 'team' AND q.source_entity_id = b.source_entity_id
     AND q.status = 'approved'
   GROUP BY 1, 2, 3, 4, 5
), cand AS (
  SELECT a.*, e2.id AS new_entity, e2.canonical_name AS new_name,
         c2.code AS new_cc,
         (a.approved_cc IS NOT NULL AND c2.code = a.approved_cc) AS cc_match,
         count(*) OVER (PARTITION BY a.ref_id) AS cand_cnt,
         count(*) FILTER (WHERE a.approved_cc IS NOT NULL AND c2.code = a.approved_cc)
           OVER (PARTITION BY a.ref_id) AS cc_cnt
    FROM appr a
    JOIN core.entity e2
      ON e2.kind = 'team' AND e2.merged_into_id IS NULL
     AND e2.canonical_name = a.approved_name
    JOIN core.team t2
      ON t2.id = e2.id AND t2.age_group = 'youth'
     AND (a.approved_gender IS NULL OR t2.gender = a.approved_gender)
    LEFT JOIN core.country c2 ON c2.id = t2.country_id
   WHERE a.approved_cc IS NULL OR c2.code IS NULL OR c2.code = 'XX'
      OR c2.code = a.approved_cc
)
SELECT c.*, (SELECT count(*) FROM identity.review_queue q
              WHERE q.entity_kind = 'team' AND q.source_entity_id = c.source_entity_id) AS review_rows
  FROM cand c
 WHERE c.approved_rows = 1
   AND (c.cand_cnt = 1 OR (c.cand_cnt > 1 AND c.cc_cnt = 1 AND c.cc_match))
   AND c.new_entity <> c.old_entity;

DO $$
DECLARE
    n_refs int;
    n_bad int;
BEGIN
    SELECT count(*), count(DISTINCT ref_id) INTO n_refs, n_bad FROM f1_pick;
    IF n_refs = 0 THEN
        RAISE NOTICE 'F1: nincs mit relinkelni (idempotens no-op).';
        RETURN;
    END IF;
    IF n_refs <> n_bad THEN
        RAISE EXCEPTION 'F1: egy refhez több sor jutott a tervben (% / %).', n_refs, n_bad;
    END IF;
    SELECT count(*) INTO n_bad
      FROM f1_pick p
      JOIN identity.source_entity_ref r ON r.id = p.ref_id
     WHERE r.entity_id <> p.old_entity OR r.status <> 'active';
    IF n_bad > 0 THEN
        RAISE EXCEPTION 'F1: % ref időközben megváltozott; állj meg.', n_bad;
    END IF;
    RAISE NOTICE 'F1 terv: % ref, % célentitás', n_refs, (SELECT count(DISTINCT new_entity) FROM f1_pick);
END $$;

-- 3) Relink + audit.
WITH moved AS (
    UPDATE identity.source_entity_ref r
       SET entity_id = p.new_entity
      FROM f1_pick p
     WHERE r.id = p.ref_id
       AND r.status = 'active'
       AND r.entity_id = p.old_entity
    RETURNING r.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'identity_ref_relink', 'source_entity_ref', m.id,
       jsonb_build_object(
         'batch', 'u-ref-relink-2026-12-10',
         'reason', 'U-markeres ref senior csapatra mutatott; a jóváhagyott review-név, a nem és az ország adja a helyes youth entitást.',
         'rule', 'approved_review_name',
         'old_entity_id', p.old_entity,
         'new_entity_id', p.new_entity,
         'old_name', p.old_name,
         'new_name', p.new_name,
         'approved_name', p.approved_name,
         'approved_cc', p.approved_cc,
         'cluster', p.approved_name,
         'source_id', p.source_id,
         'source_entity_id', p.source_entity_id,
         'review_rows', p.review_rows)
  FROM moved m
  JOIN f1_pick p ON p.ref_id = m.id;

COMMIT;

\echo '=== F1: audit ==='
SELECT count(*) AS audit_rows,
       count(*) FILTER (WHERE detail->>'old_entity_id' IS NOT NULL) AS with_old_id,
       count(*) FILTER (WHERE detail->>'new_entity_id' IS NOT NULL) AS with_new_id,
       count(DISTINCT detail->>'source_entity_id') AS sources
  FROM ops.audit_event
 WHERE action = 'identity_ref_relink' AND detail->>'batch' = 'u-ref-relink-2026-12-10';

\echo '=== F1: maradt U-markeres ref senior célon ==='
WITH base AS (
  SELECT DISTINCT r.id AS ref_id, r.source_entity_id, e.canonical_name AS old_name, c.code AS old_cc
    FROM identity.review_queue q
    JOIN identity.source_entity_ref r
      ON r.source_id = q.source_id AND r.entity_kind = 'team'
     AND r.source_entity_id = q.source_entity_id AND r.status = 'active'
    JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team'
    JOIN core.team t ON t.id = e.id AND t.age_group = 'senior'
    LEFT JOIN core.country c ON c.id = t.country_id
   WHERE q.entity_kind = 'team'
     AND q.proposed_name ~* '(^|\s|\()u[-\s]?[0-9]{2}(\s|\)|$)'
)
SELECT count(*) AS remaining FROM base;

\echo '=== F1: aktív ref merge-ölt entitásra ==='
SELECT count(*) FROM identity.source_entity_ref r
  JOIN core.entity e ON e.id = r.entity_id
 WHERE r.status = 'active' AND e.merged_into_id IS NOT NULL;
