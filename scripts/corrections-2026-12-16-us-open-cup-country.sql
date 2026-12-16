-- 2026-12-16 — US Open Cup: amerikai klubok rossz országkódja -> US.
-- Policy: us-open-cup-country-2026-12-16
-- A US Open Cup amerikai verseny; a benne szereplő csapatok US klubok. A rossz
-- kódok név-token heurisztika melléktermékei (pl. "Flint City Bucks" -> NO,
-- "BYU Cougars" -> GY). A célhalmazt a verseny + nem-US ország adja, ezért
-- idempotens: a második futás 0 sort talál.
\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT DISTINCT tm.id, coalesce(c.code,'NULL') AS from_cc
  FROM core.match m
  JOIN core.competition cp ON cp.id = m.competition_id AND cp.name = 'US Open Cup'
  JOIN core.team tm ON tm.id IN (m.home_team_id, m.away_team_id)
  LEFT JOIN core.country c ON c.id = tm.country_id
 WHERE coalesce(c.code,'') <> 'US';
SELECT from_cc, count(*) FROM target GROUP BY 1 ORDER BY 1;
-- csapat
WITH old AS (
  SELECT x.id, to_jsonb(x) AS old_row FROM core.team x WHERE x.id IN (SELECT id FROM target)
), upd AS (
  UPDATE core.team x SET country_id=(SELECT id FROM core.country WHERE code='US')
    FROM old o WHERE x.id=o.id RETURNING x.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','team_country_correction','team',u.id,
  jsonb_build_object('policy','us-open-cup-country-2026-12-16','to_cc','US',
    'evidence','US Open Cup résztvevő, amerikai amatőr/lower-division klub','old_row',o.old_row), now()
  FROM upd u JOIN old o ON o.id=u.id;
-- entitás
WITH old AS (
  SELECT e.id, to_jsonb(e) AS old_row FROM core.entity e WHERE e.id IN (SELECT id FROM target)
), upd AS (
  UPDATE core.entity e SET country_id=(SELECT id FROM core.country WHERE code='US')
    FROM old o WHERE e.id=o.id RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),'cli','entity_country_correction','entity',u.id,
  jsonb_build_object('policy','us-open-cup-country-2026-12-16','to_cc','US',
    'evidence','US Open Cup résztvevő','old_row',o.old_row), now()
  FROM upd u JOIN old o ON o.id=u.id;
SELECT count(*) AS audit_sor FROM ops.audit_event
 WHERE detail->>'policy'='us-open-cup-country-2026-12-16';
\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
