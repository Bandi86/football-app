-- 2026-12-15 — Al Shorta [SY]: az entitás országának beállítása SY-ra.
--
-- TERV / BIZONYÍTÉK
--   docs/superpowers/plans/2026-12-15-open-decisions-closeout.md
--   - Meccs: 01a1f39d-3b4a-7026-b265-30eef79529f0, 2026-11-19, Premier League
--     [SY], Al Shorta – Tishreen (forrás: 365Scores, TheSportsDB, Darbah).
--   - A csapat (core.team) országa már SY; az entitás (core.entity.country_id)
--     országa még NULL. Ez a lépés csak az entitás-országot állítja SY-ra.
--
-- HATÓKÖR
--   core.entity.country_id (1 sor) + ops.audit_event
--   (action='entity_country_correction', old_row másolattal,
--   policy='al-shorta-sy-2026-12-15'). Nem nyúl csapathoz, névhez, aliasokhoz,
--   meccshez, versenyhez.
--
-- ŐRÖK
--   az entitás él, nincs merge-ölve, kind='team'; a csapat országa SY;
--   az entitás országa NULL vagy SY (más ország: ÜTKÖZÉS).
--
-- IDEMPOTENCIA
--   Csak NULL → SY irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- UTÓLÉPÉS
--   Opcionális: footballctl reverify --from 2026-11-19 --to 2026-11-19
--   (a csapat országa nem változik, ezért gate-hatás nincs).
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-15-al-shorta-sy-entity-country-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

DO $$
DECLARE
    e record;
    v_sy uuid;
BEGIN
    SELECT id, kind, merged_into_id, country_id INTO e
      FROM core.entity WHERE id = '01a1f398-e4c3-7512-a4ff-10b71a156b46';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'MEGÁLLVA: az Al Shorta [SY] entitás nem található';
    END IF;
    IF e.kind <> 'team' THEN
        RAISE EXCEPTION 'MEGÁLLVA: az entitás nem team (kind=%)', e.kind;
    END IF;
    IF e.merged_into_id IS NOT NULL THEN
        RAISE EXCEPTION 'MEGÁLLVA: az entitás merge-ölt';
    END IF;
    SELECT id INTO v_sy FROM core.country WHERE code = 'SY';
    IF v_sy IS NULL THEN
        RAISE EXCEPTION 'MEGÁLLVA: SY ország nem található';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM core.team t
                    WHERE t.entity_id = e.id AND t.country_id = v_sy) THEN
        RAISE EXCEPTION 'MEGÁLLVA: a csapat országa nem SY (nem ez a szelet)';
    END IF;
    IF e.country_id IS NOT NULL AND e.country_id <> v_sy THEN
        RAISE EXCEPTION 'ÜTKÖZÉS: az entitás országa nem NULL és nem SY';
    END IF;
END $$;

\echo '--- 0. jelenlegi állapot (elvárt: entitás ország NULL, csapat SY) ---'
SELECT e.id, e.canonical_name,
       coalesce(ec.code, 'NULL') AS entity_cc, coalesce(tc.code, 'NULL') AS team_cc
  FROM core.entity e
  JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country ec ON ec.id = e.country_id
  LEFT JOIN core.country tc ON tc.id = t.country_id
 WHERE e.id = '01a1f398-e4c3-7512-a4ff-10b71a156b46';

WITH old AS (
    SELECT e.id, to_jsonb(e) AS old_row
      FROM core.entity e
     WHERE e.id = '01a1f398-e4c3-7512-a4ff-10b71a156b46'
), upd AS (
    UPDATE core.entity e
       SET country_id = (SELECT id FROM core.country WHERE code = 'SY')
      FROM old o
     WHERE e.id = o.id
       AND e.country_id IS DISTINCT FROM (SELECT id FROM core.country WHERE code = 'SY')
    RETURNING e.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_country_correction', 'entity', u.id,
       jsonb_build_object('policy', 'al-shorta-sy-2026-12-15',
                          'from_cc', NULL, 'to_cc', 'SY',
                          'reason', 'Al Shorta (Damaszkusz) szír klub; Premier League [SY] 2026-11-19; forrás: 365Scores, TheSportsDB, Darbah',
                          'old_row', o.old_row),
       now()
  FROM upd u
  JOIN old o ON o.id = u.id;

\echo '--- utóellenőrzés: entitás és csapat országa (elvárt: SY / SY) ---'
SELECT e.id, e.canonical_name,
       coalesce(ec.code, 'NULL') AS entity_cc, coalesce(tc.code, 'NULL') AS team_cc
  FROM core.entity e
  JOIN core.team t ON t.entity_id = e.id
  LEFT JOIN core.country ec ON ec.id = e.country_id
  LEFT JOIN core.country tc ON tc.id = t.country_id
 WHERE e.id = '01a1f398-e4c3-7512-a4ff-10b71a156b46';

\echo '--- audit a policy-ra ---'
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'policy' = 'al-shorta-sy-2026-12-15'
 GROUP BY action ORDER BY 1;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
