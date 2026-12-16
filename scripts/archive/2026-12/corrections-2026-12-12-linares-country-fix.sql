-- 2026-12-12 — Linares Deportivo: csapat-ország CL → ES (S311).
--
-- FORRÁS
-- docs/superpowers/plans/2026-12-11-country-only-refs.md, „team-ország (1 ref)”
-- sor: ref `01a1e9e6-e870-74d6-889f-af870a678ef5` (v1-import, forrás ország ES),
-- cél csapat országa CL (Chile).
--
-- BIZONYÍTÉK (a meccs-verseny országa, nem névhasonlóság)
--   2026-12-12-i mérés, 188 meccs:
--     ES versenyek  176  Primera Federación 77, Segunda División RFEF 36,
--                        Copa del Rey 22, La Liga 16, Segunda Division RFEF:
--                        Group 4 13, LaLiga 2 12 (mind `canceled`)
--     CL versenyek   12  Primera B, mind `finished` — ezek a 12 chilei meccs
--                        párja a fenti `canceled` LaLiga 2 helyőrzőknek
--   Nem lezárt meccs: ES 164, CL 12 → 164 > 3 × 12. A csapat országa ES.
--
-- HATÓKÖR
--   core.team.country_id (1 sor) + ops.audit_event.
--   Nem nyúl meccshez, versenyhez, entitáshoz, névhez, refhez.
--   A 12 chilei meccs entitás-hozzárendelése NEM része ennek a szeletnek
--   (külön duplikátum/identitás döntés).
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. a ref aktív, `entity_kind='team'`, a cél entitás él (nincs merge-ölve);
--   2. a csapat mostani országa CL; ha már ES → `már jó`, más → `ÜTKÖZÉS`;
--   3. a forrás review-kontextusának országkódja ES;
--   4. a bizonyíték ma is áll: nem lezárt ES-meccs > 3 × nem lezárt CL-meccs,
--      és az ES-meccs > 0.
--
-- IDEMPOTENCIA
--   Csak CL → ES irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-12-linares-country-fix.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-12-linares-country-fix.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-12-linares-country-fix-rollback.sql
--
-- FIGYELEM (S312, 2026-12-12)
--   A pontos besorolási szabály (scripts/archive/2026-12/check-2026-12-12-country-only-rule.sql)
--   ezt a sort R5 (több hazai ország) alá teszi: D = {ES, CL}. A script tehát
--   NEM automatikus javítás. Csak tudatos kézi döntéssel futtatható, és előbb
--   a 12 chilei Primera B-meccs entitás-hozzárendelését kell rendezni.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Kiinduló adat.
CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT r.id AS ref_id, r.source_id, r.source_entity_id, r.status AS ref_status,
       e.id AS entity_id, e.canonical_name, e.merged_into_id,
       t.id AS team_id, t.gender, t.age_group, t.branch,
       c.id AS now_country_id, coalesce(c.code,'NULL') AS now_cc,
       s.code AS source
  FROM identity.source_entity_ref r
  JOIN core.entity e ON e.id = r.entity_id
  LEFT JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country c ON c.id = t.country_id
  LEFT JOIN ops.source s ON s.id = r.source_id
 WHERE r.id = '01a1e9e6-e870-74d6-889f-af870a678ef5';

-- 2. Meccs-verseny bizonyíték: országonkénti meccsszám (lezárt / nem lezárt).
CREATE TEMP TABLE ev ON COMMIT DROP AS
SELECT coalesce(cc.code,'NULL') AS comp_cc,
       count(*) AS matches,
       count(*) FILTER (WHERE m.status <> 'canceled') AS open_matches,
       jsonb_object_agg(co.name, n) AS by_competition
  FROM target g
  JOIN core.match m ON m.home_team_id = g.team_id OR m.away_team_id = g.team_id
  JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = co.country_id
  JOIN LATERAL (SELECT count(*) AS n
                  FROM core.match m2
                 WHERE m2.competition_id = co.id
                   AND (m2.home_team_id = g.team_id OR m2.away_team_id = g.team_id)) x ON true
 GROUP BY 1;

-- 3. Besorolás.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT g.*,
       coalesce((SELECT open_matches FROM ev WHERE comp_cc = 'ES'), 0) AS es_open,
       coalesce((SELECT open_matches FROM ev WHERE comp_cc = 'CL'), 0) AS cl_open,
       coalesce((SELECT matches      FROM ev WHERE comp_cc = 'ES'), 0) AS es_all,
       coalesce((SELECT matches      FROM ev WHERE comp_cc = 'CL'), 0) AS cl_all,
       (SELECT by_competition FROM ev WHERE comp_cc = 'ES') AS es_breakdown,
       (SELECT by_competition FROM ev WHERE comp_cc = 'CL') AS cl_breakdown,
       EXISTS (SELECT 1 FROM identity.review_queue q
                WHERE q.source_id = g.source_id AND q.entity_kind = 'team'
                  AND q.source_entity_id = g.source_entity_id
                  AND 'ES' = ANY (string_to_array(upper(coalesce(q.context->>'country_code','')), ','))) AS src_cc_ok,
       'x'::text AS status
  FROM target g;

UPDATE cls SET status = CASE
    WHEN ref_status <> 'active'     THEN 'kihagyva: a ref nem aktív'
    WHEN merged_into_id IS NOT NULL THEN 'kihagyva: merge-ölt entitás'
    WHEN team_id IS NULL            THEN 'kihagyva: hiányzó csapat'
    WHEN now_cc = 'ES'              THEN 'már jó'
    WHEN now_cc IS DISTINCT FROM 'CL' THEN 'ütközés (más ország)'
    WHEN NOT src_cc_ok              THEN 'kihagyva: forrás kód nem ES'
    WHEN es_open = 0 OR es_open <= 3 * cl_open THEN 'kihagyva: a bizonyíték nem áll'
    ELSE 'javítandó' END;

-- 4. Őr és bizonyíték.
SELECT canonical_name AS team, now_cc, source, status,
       es_open, cl_open, es_all, cl_all, es_breakdown, cl_breakdown
  FROM cls;

SELECT count(*) AS to_fix,
       count(*) FILTER (WHERE status = 'már jó') AS already_fixed,
       count(*) FILTER (WHERE status LIKE 'ütközés%') AS conflict
  FROM cls;

-- 5. Élesítés: csak `-v apply=true` esetén.
\if :apply
WITH before AS (
    SELECT t.id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN cls ON cls.team_id = t.id
     WHERE cls.status = 'javítandó'
       FOR UPDATE OF t
),
fixed AS (
    UPDATE core.team t
       SET country_id = nc.id
      FROM before b, core.country nc
     WHERE t.id = b.id AND nc.code = 'ES'
    RETURNING t.id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object(
           'policy', 'team-country-linares-2026-12-12',
           'batch', 'country-only-refs-team-2026-12-12',
           'ref_id', cl.ref_id,
           'source', cl.source,
           'group', 'team-ország',
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'from_cc', cl.now_cc,
           'to_cc', 'ES',
           'evidence', 'a meccsek többsége spanyol versenyekben van (nem lezárt ES 164 > 3 × 12 CL); a CL-meccsek a LaLiga 2 helyőrzők canceled párjai',
           'evidence_detail', jsonb_build_object(
               'es_open', cl.es_open, 'cl_open', cl.cl_open,
               'es_all', cl.es_all, 'cl_all', cl.cl_all,
               'es_by_competition', cl.es_breakdown,
               'cl_by_competition', cl.cl_breakdown),
           'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN cls cl ON cl.team_id = fi.id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 6. Utóellenőrzés.
SELECT coalesce(c.code,'NULL') AS cc_after FROM cls cl JOIN core.team t ON t.id = cl.team_id
  LEFT JOIN core.country c ON c.id = t.country_id;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
