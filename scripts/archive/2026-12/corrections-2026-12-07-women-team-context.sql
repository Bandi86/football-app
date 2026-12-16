-- 2026-12-07 — (W)/Women nevű csapatok kontextusának javítása (gender/branch).
--
-- PROBLÉMA
-- A csapat-kontextus eddig csak a verseny nevéből származott. Ha a verseny
-- nevében nincs női jelölő (barátságos, nemzetközi kupa, vegyes bajnokság),
-- egy `X (W)` csapat `gender=male, branch=senior` sorral jött létre. Így az
-- ugyanarra a klubra érkező másik forrás (amely nőiként jelöli) külön
-- entitást kapott: a mérés 3 azonos nevű pár (Australia (W), Colombia (W),
-- Denmark Women / Denmark (W)). Gyökér-javítás: az ingest mostantól a
-- csapatnév markereit is egyesíti a kontextussal (merge_name_markers).
--
-- HATÓKÖR
--   core.team.gender/branch (128 sor) + ops.audit_event. Semmi máshoz nem nyúl.
--   Csak nem összevont entitású, `male/senior` sor, amelynek nevében önálló
--   női token (`W`, `Women`, `Womens`, `női`, `Female`) van.
--   A 2 `female/youth` sort szándékosan nem érinti (a youth ág ott lehet valós).
--
-- IDEMPOTENCIA
-- Az UPDATE feltétele a javítás előtti érték, ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-07-women-team-context.sql
-- Utána: cargo workspace teszt + footballctl integrity (nincs új duplikátum).
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt blokk az audit `old_row`-jából állítja vissza a
-- gender/branch értékeket; maga is idempotens.

\set ON_ERROR_STOP on

BEGIN;

WITH marked AS (
    SELECT t.id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN core.entity e ON e.id = t.entity_id
     WHERE e.merged_into_id IS NULL
       AND t.gender = 'male'
       AND t.branch = 'senior'
       AND EXISTS (
           SELECT 1
             FROM regexp_split_to_table(
                      translate(lower(t.name),
                        'áàâäãåąéèêëęíìîïıóòôöőõøúùûüűçćčñńšśşžźżýÿđłřťğħŧßæœðþ',
                        'aaaaaaaeeeeeiiiiiooooooouuuuucccnnssszzzyydlrtghtsaodt'),
                      '[^a-z0-9]+') tok
            WHERE tok IN ('w','women','womens','noi','female')
       )
       FOR UPDATE
),
fixed AS (
    UPDATE core.team t
       SET gender = 'female',
           branch = 'women'
      FROM marked g
     WHERE t.id = g.id
    RETURNING t.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),
       'cli',
       'team_context_correction',
       'team',
       f.id,
       jsonb_build_object(
           'reason', 'a csapatnév női jelölőt tartalmaz, a sor mégis férfi kontextusú',
           'policy', 'women-name-markers-1.0',
           'from', jsonb_build_object('gender', b.old_row->>'gender',
                                      'branch', b.old_row->>'branch'),
           'to', jsonb_build_object('gender', 'female', 'branch', 'women'),
           'old_row', b.old_row
       ),
       now()
  FROM fixed f
  JOIN marked b ON b.id = f.id;

-- Ellenőrzés: a maradék ellentmondás 0 (különben a script nem végzett teljes munkát).
SELECT count(*) AS remaining_contradictions
  FROM core.team t
  JOIN core.entity e ON e.id = t.entity_id
 WHERE e.merged_into_id IS NULL
   AND t.gender = 'male'
   AND t.branch = 'senior'
   AND EXISTS (
       SELECT 1
         FROM regexp_split_to_table(
                  translate(lower(t.name),
                    'áàâäãåąéèêëęíìîïıóòôöőõøúùûüűçćčñńšśşžźżýÿđłřťğħŧßæœðþ',
                    'aaaaaaaeeeeeiiiiiooooooouuuuucccnnssszzzyydlrtghtsaodt'),
                  '[^a-z0-9]+') tok
        WHERE tok IN ('w','women','womens','noi','female')
   );

COMMIT;

-- VISSZAÁLLÁS (komment, kézzel futtatandó):
-- BEGIN;
-- UPDATE core.team t
--    SET gender = a.detail->'old_row'->>'gender',
--        branch = a.detail->'old_row'->>'branch'
--   FROM ops.audit_event a
--  WHERE a.action = 'team_context_correction'
--    AND a.detail->>'policy' = 'women-name-markers-1.0'
--    AND a.subject_id = t.id
--    AND t.gender = 'female' AND t.branch = 'women';
-- COMMIT;
