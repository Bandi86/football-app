-- 2026-12-16 — leállított duplikátum-placeholderek kapu-sorainak törlése.
-- Policy: publish-gate-placeholder-purge-2026-12-16
-- A placeholder archivált sor (duplicate_placeholder=true): sosem publikálható.
-- A benne szándékosan megtartott archív eredmény miatt viszont a kapu
-- RESULT_STATUS_INVARIANT blokkert írt rá (539 sor), és a természetes-kulcs
-- számláló is élő duplikátumnak látta (16 pár). A kód ezután nem számol
-- kaput a placeholderekre; ez a script a meglévő derivált sorokat tisztítja.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE t ON COMMIT DROP AS
SELECT id FROM core.match WHERE duplicate_placeholder;
SELECT count(*) AS placeholder FROM t;
SELECT state, count(*) FROM ops.publish_gate g
 WHERE g.match_id IN (SELECT id FROM t) GROUP BY 1;
\if :apply
WITH del AS (
  DELETE FROM ops.publish_gate g USING t WHERE g.match_id = t.id RETURNING g.id
), ins AS (
  INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
  SELECT gen_random_uuid(),'cli','publish_gate_purge','publish_gate',gen_random_uuid(),
    jsonb_build_object('policy','publish-gate-placeholder-purge-2026-12-16',
      'deleted', (SELECT count(*) FROM del)), now()
  RETURNING id
)
SELECT count(*) AS torolt_kapu_sor FROM del;
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
