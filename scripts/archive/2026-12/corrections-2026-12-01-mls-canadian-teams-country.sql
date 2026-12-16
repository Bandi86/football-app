-- 2026-12-01 — Három kanadai MLS-klub országának javítása US → CA.
--
-- PROBLÉMA
-- A Toronto FC, a CF Montréal és a Vancouver Whitecaps kanadai klubok, de a
-- betöltés US országgal rögzítette őket. Emiatt
--   * a kanadai bajnokságban (Canadian Championship, verseny-ország CA) a
--     kanadai derbi „két külföldi csapat" lett → FOREIGN_TEAMS_DOMESTIC_COMPETITION
--     withheld (2 meccs: 2026-09-03, 2026-09-17),
--   * az MLS-en belüli kanadai derbi csak azért nem tüzelt, mert a csapatok
--     US-ként azonosak voltak a verseny országával — vagyis a hiba elfedte a
--     valódi cross-border helyzetet.
--
-- HATÓKÖR
--   core.team.country_id (3 sor) + ops.audit_event. Nem nyúl semmi máshoz.
--
-- IDEMPOTENCIA
-- Az UPDATE csak a `country_id <> CA` sorokra illeszkedik, ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f scripts/archive/2026-12/corrections-2026-12-01-mls-canadian-teams-country.sql
-- Utána kötelező reverify: 2026-09-03, 2026-09-17, 2026-10-10, 2026-11-07.
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt blokk az audit `old_row`-jából állítja vissza a
-- country_id-t; maga is idempotens.

\set ON_ERROR_STOP on

BEGIN;

WITH targets(id) AS (
    VALUES
        ('01a20c91-001e-76cb-8f2b-535745ed8777'::uuid), -- CF Montréal
        ('01a20c91-01fe-75b9-878a-c97389bf4bc0'::uuid), -- Toronto FC
        ('01a1fc04-e25f-766c-87b0-a8f035c4c6d0'::uuid)  -- Vancouver Whitecaps
),
before AS (
    SELECT t.id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN targets g ON g.id = t.id
     WHERE t.country_id IS DISTINCT FROM '01a1e8a1-dd16-73f6-b08b-6a23b6b9ec86'::uuid
       FOR UPDATE
),
fixed AS (
    UPDATE core.team t
       SET country_id = '01a1e8a1-dd16-73f6-b08b-6a23b6b9ec86'::uuid
      FROM before b
     WHERE t.id = b.id
    RETURNING t.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),
       'cli',
       'team_country_correction',
       'team',
       f.id,
       jsonb_build_object(
           'reason', 'kanadai MLS-klub US-ként rögzítve; a kanadai derbi ezért külföldi párként viselkedett',
           'policy', 'mls-canadian-clubs-1.0',
           'from_country_id', b.old_row->>'country_id',
           'to_country_id', '01a1e8a1-dd16-73f6-b08b-6a23b6b9ec86',
           'old_row', b.old_row
       ),
       now()
  FROM fixed f
  JOIN before b ON b.id = f.id;

-- Ellenőrzés: mindhárom klub CA, és nincs több US-ra állított kanadai klub.
SELECT e.canonical_name AS team, co.code AS country
  FROM core.team t
  JOIN core.entity e ON e.id = t.entity_id
  LEFT JOIN core.country co ON co.id = t.country_id
 WHERE t.id IN (
        '01a20c91-001e-76cb-8f2b-535745ed8777',
        '01a20c91-01fe-75b9-878a-c97389bf4bc0',
        '01a1fc04-e25f-766c-87b0-a8f035c4c6d0')
 ORDER BY 1;

COMMIT;

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id, a.detail->'old_row' AS old_row
--       FROM ops.audit_event a
--      WHERE a.action = 'team_country_correction'
--        AND a.detail->>'policy' = 'mls-canadian-clubs-1.0'
--        AND NOT EXISTS (
--            SELECT 1 FROM ops.audit_event r
--             WHERE r.action = 'team_country_correction_rollback'
--               AND r.subject_id = a.subject_id
--               AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.team t
--        SET country_id = (b.old_row->>'country_id')::uuid
--       FROM applied b
--      WHERE t.id = b.id
--        AND t.country_id = '01a1e8a1-dd16-73f6-b08b-6a23b6b9ec86'::uuid
--     RETURNING t.id
-- )
-- INSERT INTO ops.audit_event
--     (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', r.id,
--        jsonb_build_object('policy', 'mls-canadian-clubs-1.0',
--                           'reason', 'rollback: vissza US országra'),
--        now()
--   FROM restored r;
-- COMMIT;
