-- 2026-12-25 — placeholder meccsek, placeholder refek és rossz verseny-refek tisztítása
-- Policy: placeholder-match-and-ref-cleanup-2026-12-25
--
-- HÁTTÉR
--   A research forrás (fotmob/espn) placeholder csapatneveket is hozott:
--   `5th ranked`/`4th ranked` (Liga MX negyeddöntő), `TBD Home`/`TBD Away`
--   (NCAAW második kör, Coupe de France, női barátságos). A régi
--   placeholder-felismerő csak a 4th/5th ranked alakot ismerte, ezért a
--   forrás-rekordok kanonikus meccset és csapat-entitást kaptak.
--
--   Forrás-bizonyítékok:
--   - Coupe de France 8. kör, 2026-11-28 13:30: OCPAM Charleville–Stade de
--     Reims 0-2 (FFF, Stade de Reims, RTBF). A `TBD Home–Stade de Reims` sor
--     ugyanabban a pillanatban futó placeholder duplikátum; a valódi sor
--     `Charleville–Reims` (01a220da-2dd1-7221-a7ed-d120547a3ec8).
--   - Liga MX Apertura 2026 negyeddöntő: mind a nyolc valódi mérkőzés külön
--     kanonikus sorban van (Toluca–Atlas, Monterrey–América, Pachuca–Chivas,
--     León–Cruz Azul, visszavágók); a `5th ranked–4th ranked` sorok négy
--     fotmob placeholder összeolvadt fantom sorai.
--   - NCAAW Soccer 2026-11-27 20:00 UTC: minden valódi második kör meccs
--     külön sorban (Duke–Michigan, Texas Tech–Villanova, BYU–Utah State,
--     Kansas–UCLA, South Carolina–Florida State, Purdue–Houston); a
--     `TBD Home–TBD Away` 3-0 fantom sor.
--   - Női barátságos, 2026-11-29 12:30 UTC: Indonesia (W) 2-0 Bhutan (W),
--     Supersoccer Arena, Kudus (RRI, Global Sports Archive, Foot Mercato).
--     A placeholder sor away csapata `TBD Away` helyett Bhutan (W)
--     (01a2260e-93ca-7434-931c-d0333b31c007).
--   - `Liga II|ROM`/`Liga II|ROU` refek a profil nélküli 2a0b409c entitásra
--     mutattak; a valódi Liga II entitás 9cc45b64-4c8d-4a34-bd73-19a8fb6b8d4e
--     (egyetlen core.competition sor, 1651 meccs).
--   - `World Cup U17 - I/J/K/L|INT` refek a 4 profil nélküli csoport-entitásra
--     mutattak; a kanonikus World Cup U17 entitás 01a1fa03-eb7c-7319-bffa-
--     a154250779a3 (348 meccs, az A–H refek már oda mutatnak).
--
-- HATÓKÖR
--   1. 4 placeholder meccs: canceled + duplicate_placeholder=true; a hozzájuk
--      tartozó match_result / publish_gate / editorial_hold archiválva törölve;
--   2. `espn:401934478` match-ref rejected (a valódi sor már él);
--   3. `01a21ea3-4621-7345-bff1-d571d45c50bf` away csapata Bhutan (W);
--   4. 6 placeholder csapat-ref (fm:1, fm:2, fm:1000022854, fm:1000022855,
--      espn:131554, espn:131556) rejected;
--   5. 6 placeholder aliases (a 4 placeholder entitáson) rejected;
--   6. 2 Liga II ref és 4 World Cup U17 csoport-ref a valódi entitásra állítva.
--
-- IDEMPOTENCIA: második futás 0 cél sor, 0 írás.
-- FUTTATÁS:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>             (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS:
--   scripts/archive/2026-12/rollback-2026-12-25-placeholder-match-and-ref-cleanup.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE ph_matches (match_id uuid PRIMARY KEY, note text) ON COMMIT DROP;
INSERT INTO ph_matches VALUES
  ('01a220da-a88f-7692-9f07-db06170becf4',
   'Coupe de France 8. kör: TBD Home–Stade de Reims placeholder duplikátum; valódi: Charleville–Reims 0-2 (01a220da-2dd1-7221-a7ed-d120547a3ec8)'),
  ('01a216e3-83d3-7027-8936-e70c0a3d7228',
   'Liga MX negyeddöntő: 5th/4th ranked placeholder (fm:1000022851-54 egy sorba olvadva); valódi első mérkőzések külön sorban'),
  ('01a220da-7ce9-72f4-bb38-1c478c6c6ba0',
   'Liga MX negyeddöntő: 5th/4th ranked placeholder (fm:1000022855-58 egy sorba olvadva); valódi visszavágók külön sorban'),
  ('01a21bb4-612e-7362-8714-93b532a5be6e',
   'NCAAW Soccer: TBD Home–TBD Away bracket placeholder; minden valódi 11-27-i második kör meccs külön sorban van');

CREATE TEMP TABLE ph_snapshot ON COMMIT DROP AS
SELECT m.id AS match_id,
       p.note,
       to_jsonb(m) AS old_match,
       (SELECT to_jsonb(r) FROM core.match_result r WHERE r.match_id = m.id) AS old_result,
       COALESCE((SELECT jsonb_agg(to_jsonb(g)) FROM ops.publish_gate g WHERE g.match_id = m.id), '[]'::jsonb) AS old_gates,
       (SELECT to_jsonb(h) FROM ops.editorial_hold h WHERE h.match_id = m.id) AS old_hold
  FROM core.match m
  JOIN ph_matches p ON p.match_id = m.id
 WHERE m.status <> 'canceled' OR NOT m.duplicate_placeholder;

CREATE TEMP TABLE ph_match_refs ON COMMIT DROP AS
SELECT r.id, to_jsonb(r) AS old_ref
  FROM identity.source_entity_ref r
 WHERE r.entity_kind = 'match'
   AND r.source_entity_id = 'espn:401934478'
   AND r.status = 'active';

CREATE TEMP TABLE ph_team_refs ON COMMIT DROP AS
SELECT r.id, to_jsonb(r) AS old_ref
  FROM identity.source_entity_ref r
 WHERE r.entity_kind = 'team'
   AND r.status = 'active'
   AND r.source_entity_id IN ('fm:1', 'fm:2', 'fm:1000022854', 'fm:1000022855', 'espn:131554', 'espn:131556');

CREATE TEMP TABLE ph_aliases ON COMMIT DROP AS
SELECT a.id, to_jsonb(a) AS old_alias
  FROM identity.alias a
 WHERE a.entity_id IN ('01a1fc05-0d74-74aa-84d9-735808a5e659',
                       '01a1fc05-0da2-77e2-a7ee-73db056afdfc',
                       '01a1fc05-5538-7714-b09e-1e05eb0fd4f9',
                       '01a1fc05-5568-7413-b5f2-00d4f6be402f')
   AND a.status <> 'rejected';

CREATE TEMP TABLE ph_comp_refs ON COMMIT DROP AS
SELECT r.id,
       to_jsonb(r) AS old_ref,
       CASE
         WHEN r.source_entity_id IN ('Liga II|ROM', 'Liga II|ROU')
           THEN '9cc45b64-4c8d-4a34-bd73-19a8fb6b8d4e'::uuid
         ELSE '01a1fa03-eb7c-7319-bffa-a154250779a3'::uuid
       END AS new_entity_id,
       CASE
         WHEN r.source_entity_id IN ('Liga II|ROM', 'Liga II|ROU')
           THEN 'profil nélküli Liga II entitás helyett a valódi Liga II entitás (1 core.competition sor, 1651 meccs)'
         ELSE 'profil nélküli World Cup U17 csoport-entitás helyett a kanonikus World Cup U17 entitás (348 meccs, A–H refek is oda mutatnak)'
       END AS reason
  FROM identity.source_entity_ref r
 WHERE r.entity_kind = 'competition'
   AND r.status = 'active'
   AND ((r.source_entity_id IN ('Liga II|ROM', 'Liga II|ROU')
         AND r.entity_id = '2a0b409c-74c0-409a-a09f-a8d46acd3075')
     OR (r.source_entity_id IN ('World Cup U17 - I|INT', 'World Cup U17 - J|INT',
                                'World Cup U17 - K|INT', 'World Cup U17 - L|INT')
         AND r.entity_id IN ('900961cb-e0e5-4506-855a-a836cce1e113',
                             '18b00617-a0ce-4e25-8678-57c90d0ea6b1',
                             'f7f24583-aff2-4150-87a3-1c447a545372',
                             'e0a6990b-28aa-4f88-99d1-ab570baf09a2')));

CREATE TEMP TABLE ph_indo ON COMMIT DROP AS
SELECT m.id AS match_id, to_jsonb(m) AS old_match
  FROM core.match m
 WHERE m.id = '01a21ea3-4621-7345-bff1-d571d45c50bf'
   AND m.away_team_id = '01a1fc05-5538-7714-b09e-1e05eb0fd4f9'
   AND EXISTS (SELECT 1 FROM core.team t
                WHERE t.id = '01a2260e-93ca-7434-931c-d0333b31c007'
                  AND t.active AND t.gender = 'female');

SELECT (SELECT count(*) FROM ph_snapshot) AS placeholder_matches,
       (SELECT count(*) FROM ph_match_refs) AS match_refs,
       (SELECT count(*) FROM ph_indo) AS indonesia_fix,
       (SELECT count(*) FROM ph_team_refs) AS team_refs,
       (SELECT count(*) FROM ph_aliases) AS aliases,
       (SELECT count(*) FROM ph_comp_refs) AS competition_refs;

DO $$
BEGIN
  IF (SELECT count(*) FROM ph_snapshot) NOT IN (0, 4) THEN
    RAISE EXCEPTION 'placeholder match count % (expected 0 or 4)', (SELECT count(*) FROM ph_snapshot);
  END IF;
  IF (SELECT count(*) FROM ph_indo) NOT IN (0, 1) THEN
    RAISE EXCEPTION 'indonesia fix count % (expected 0 or 1)', (SELECT count(*) FROM ph_indo);
  END IF;
  IF (SELECT count(*) FROM ph_comp_refs) NOT IN (0, 6) THEN
    RAISE EXCEPTION 'competition ref count % (expected 0 or 6)', (SELECT count(*) FROM ph_comp_refs);
  END IF;
END $$;

\if :apply
-- 1) placeholder meccsek leállítása + gyermek sorok archivált törlése
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'placeholder_match_cancel', 'match', s.match_id,
       jsonb_build_object(
         'policy', 'placeholder-match-and-ref-cleanup-2026-12-25',
         'reason', s.note,
         'old_match', s.old_match,
         'old_result', s.old_result,
         'old_gates', s.old_gates,
         'old_hold', s.old_hold
       ), now()
  FROM ph_snapshot s;

DELETE FROM core.match_result r USING ph_snapshot s WHERE r.match_id = s.match_id;
DELETE FROM ops.publish_gate g USING ph_snapshot s WHERE g.match_id = s.match_id;
DELETE FROM ops.editorial_hold h USING ph_snapshot s WHERE h.match_id = s.match_id;
UPDATE core.match m
   SET status = 'canceled', duplicate_placeholder = true, updated_at = now()
  FROM ph_snapshot s
 WHERE m.id = s.match_id;

-- 2) placeholder match-ref elutasítása
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'placeholder_match_ref_reject', 'source_entity_ref', r.id,
       jsonb_build_object(
         'policy', 'placeholder-match-and-ref-cleanup-2026-12-25',
         'reason', 'espn:401934478 placeholder névvel a TBD-sorra mutatott; a valódi mérkőzés Charleville–Reims (livescore:1918483, openfoot)',
         'old_ref', r.old_ref
       ), now()
  FROM ph_match_refs r;
UPDATE identity.source_entity_ref x
   SET status = 'rejected', reviewed_by = 'cli'
  FROM ph_match_refs r
 WHERE x.id = r.id;

-- 3) Indonesia (W) – Bhutan (W) csapatjavítás
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_correction', 'match', i.match_id,
       jsonb_build_object(
         'policy', 'placeholder-match-and-ref-cleanup-2026-12-25',
         'reason', 'női barátságos 2026-11-29 12:30 UTC: Indonesia (W) 2-0 Bhutan (W) (RRI, Global Sports Archive, Foot Mercato); away TBD Away → Bhutan (W)',
         'old_match', i.old_match,
         'new_away_team_id', '01a2260e-93ca-7434-931c-d0333b31c007'
       ), now()
  FROM ph_indo i;
UPDATE core.match m
   SET away_team_id = '01a2260e-93ca-7434-931c-d0333b31c007', updated_at = now()
  FROM ph_indo i
 WHERE m.id = i.match_id;

-- 4) placeholder csapat-refek elutasítása
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'placeholder_team_ref_reject', 'source_entity_ref', r.id,
       jsonb_build_object(
         'policy', 'placeholder-match-and-ref-cleanup-2026-12-25',
         'reason', 'inaktív placeholder csapatra mutató aktív ref (5th/4th ranked, TBD Home/TBD Away)',
         'old_ref', r.old_ref
       ), now()
  FROM ph_team_refs r;
UPDATE identity.source_entity_ref x
   SET status = 'rejected', reviewed_by = 'cli'
  FROM ph_team_refs r
 WHERE x.id = r.id;

-- 5) placeholder aliasok elutasítása
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'placeholder_alias_reject', 'alias', a.id,
       jsonb_build_object(
         'policy', 'placeholder-match-and-ref-cleanup-2026-12-25',
         'reason', 'placeholder csapat-entitás aliasa (nem valós csapatnév)',
         'old_alias', a.old_alias
       ), now()
  FROM ph_aliases a;
UPDATE identity.alias x
   SET status = 'rejected', reviewed_by = 'cli', reviewed_at = now()
  FROM ph_aliases a
 WHERE x.id = a.id;

-- 6) verseny-refek a valódi entitásra
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'competition_ref_relink', 'source_entity_ref', c.id,
       jsonb_build_object(
         'policy', 'placeholder-match-and-ref-cleanup-2026-12-25',
         'reason', c.reason,
         'old_ref', c.old_ref,
         'new_entity_id', c.new_entity_id
       ), now()
  FROM ph_comp_refs c;
UPDATE identity.source_entity_ref x
   SET entity_id = c.new_entity_id, reviewed_by = 'cli'
  FROM ph_comp_refs c
 WHERE x.id = c.id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
