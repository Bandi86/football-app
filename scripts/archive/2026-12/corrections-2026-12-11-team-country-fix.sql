-- 2026-12-11 — Rossz csapat-országkód javítása a
-- FOREIGN_TEAMS_DOMESTIC_COMPETITION blokkoló T-osztályában.
--
-- PROBLÉMA
-- A `core.team.country_id` létrehozáskor áll be, és a `COALESCE` miatt egy
-- rossz, nem NULL érték később nem javul (ingest/canonicalize.rs). A hazai
-- bajnokságban ezért lett a két csapat „külföldi”, és a gate `withheld`
-- állapotba tette a meccset. A hiba nem a szabályban van.
--
-- HATÓKÖR
--   core.team.country_id (legfeljebb 37 sor) + ops.audit_event.
--   Nem nyúl meccshez, versenyhez, entitáshoz, névhez.
--
-- BIZONYÍTÉK (minden sorra)
--   1. a csapat összes meccse egyetlen országú versenyben van, és ez az
--      ország ≠ a mostani kód;
--   2. ez az ország a blokkoló verseny országa;
--   3. nincs más forrás-ref, amely más országot állítana.
--   A forrás a `core.match → core.competition.country_id` lánc, nem
--   név-hasonlóság. A részletes indoklás: docs/superpowers/plans/
--   2026-12-11-team-country-code-fix.md (4.1 A, 4.2 B).
--
-- IDEMPOTENCIA
--   Az UPDATE csak akkor ír, ha a sor mostani országa a régi kód. Második
--   futás: 0 UPDATE, 0 audit. Ha egy sor időközben más országot kapott,
--   kimarad (nem írjuk felül).
--
-- FUTTATÁS
--   Dry-run (alapértelmezett, csak SELECT, a végén ROLLBACK):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-11-team-country-fix.sql
--   Élesítés (egy tranzakció, jóváhagyás után):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-11-team-country-fix.sql
--
-- VISSZAÁLLÁS
--   A fájl végén kommentelt blokk az audit `old_row` mezőjéből állítja
--   vissza a country_id-t; maga is idempotens, és saját audit-sort ír.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Javítási lista: entitás, régi kód, új kód, csoport (A/B), bizonyító verseny.
CREATE TEMP TABLE fix (
    entity_id   uuid PRIMARY KEY,
    old_cc      text NOT NULL,
    new_cc      text NOT NULL,
    grp         text NOT NULL,
    competition text NOT NULL
) ON COMMIT DROP;

INSERT INTO fix (entity_id, old_cc, new_cc, grp, competition) VALUES
    ('01a24a53-4230-755e-9b7c-ae9a60e961fa','GT','MT','A','Challenge League [MT]'),
    ('01a24a54-282d-731e-ae5b-ee5881029c21','ES','MT','A','Challenge League [MT]'),
    ('01a24a52-bf6c-730a-8e52-8cdf17f0896a','BR','MT','A','Challenge League [MT]'),
    ('01a25602-4b51-75d3-a61c-c679cdc7a189','VE','SA','A','Division 2 [SA]'),
    ('01a25a36-8bbb-7307-8ef5-530f5e361088','GI','AW','A','Division di Honor [AW]'),
    ('01a25a36-8a14-73f9-8ce8-485c9e42c065','US','AW','A','Division di Honor [AW]'),
    ('01a25a36-86f7-73f3-af4e-6be3585f4e28','GB','AW','A','Division di Honor [AW]'),
    ('01a255ed-d9a8-7671-806c-75685c67350c','RO','MD','A','Liga 1 [MD]'),
    ('01a25a2e-7072-7629-b061-74ee9ef46fc0','ES','MD','A','Liga 1 [MD]'),
    ('01a25f4a-9608-70ac-af92-fee4dbf5d74b','RO','MD','A','Liga 2 [MD]'),
    ('01a25f4a-9216-7125-9afd-d38a954ae43e','RO','MD','A','Liga 2 [MD]'),
    ('01a25a36-372b-703d-baf9-c1e063406ae4','DZ','BH','A','Premier League [BH]'),
    ('01a259cc-9ec9-74cc-a4b1-bb095cf41693','OM','LB','A','Premier League [LB]'),
    ('01a259cc-8d6c-767c-a369-92d3d121507c','LY','LB','A','Premier League [LB]'),
    ('01a25a36-ab68-72b0-9f72-bec59831a4c9','AU','BW','A','Premier League [BW]'),
    ('01a25a36-a3b3-74d3-b925-4351690d2136','ZA','BW','A','Premier League [BW]'),
    ('01a25a38-2018-7490-b74c-4f976673ea4a','IN','BD','A','Premier League [BD]'),
    ('01a25a2e-e4ae-7068-9a59-d0d70cc99396','GB','RW','A','Premier League [RW]'),
    ('01a25a2e-e814-7789-b6b1-583a4b84f1f7','GB','RW','A','Premier League [RW]'),
    ('01a24bab-eafe-7360-85e2-754425b8e26a','DK','GF','A','Régional 1 [GF]'),
    ('01a25a24-08b5-7481-ab7a-10ba0e344ef5','GI','GF','A','Régional 1 [GF]'),
    ('01a24bab-d476-72f9-af3a-fc28e753f3fe','NL','RE','A','Regionale 1 [RE]'),
    ('01a25a22-10ea-743a-9af3-fb69c127eb49','KE','RE','A','Regionale 1 [RE]'),
    ('01a24bab-dc16-722c-8bee-28311936d082','FR','RE','A','Regionale 1 [RE]'),
    ('01a255e3-46f9-77bc-b6c0-bcdab7a13c28','SE','SD','A','Sudani Premier League [SD]'),
    ('01a255f5-4463-7251-a16f-093b8121b824','IS','AE','A','U19 League [AE]'),
    ('01a255f5-3921-753f-b6bf-2e8d417a57ac','IS','AE','A','U19 League [AE]'),
    ('01a24a52-a889-7147-912d-a8e2805a2651','NL','MT','B','Challenge League [MT]'),
    ('01a24a52-9539-7309-aab1-51be949e4b41','IE','MT','B','Challenge League [MT]'),
    ('01a25602-4e17-7313-a2d2-e7d11a2ba3fd','KW','SA','B','Division 2 [SA]'),
    ('01a25602-4a2b-73f3-a36d-2a60e64c6120','MA','SA','B','Division 2 [SA]'),
    ('01a25a36-8436-71fc-b1d4-f5dc2a0626b4','SI','AW','B','Division di Honor [AW]'),
    ('01a25a36-a4fa-7223-8a7f-347f8a47ceca','BB','BW','B','Premier League [BW]'),
    ('01a25a35-be43-7770-b395-fe04afe47617','EG','SL','B','Premier League [SL]'),
    ('01a255fe-1363-7151-b9c9-260a060039cd','AU','SL','B','Premier League [SL]'),
    ('01a25a35-cc37-750c-87db-c7a2335ea5cd','GB','SL','B','Premier League [SL]'),
    ('01a25a38-2904-75a5-8b38-8810568be92d','IT','BD','B','Premier League [BD]');

-- 2. Őr: a lista és a valóság egyezése (dry-run és apply előtt is fut).
SELECT count(*)                                   AS fix_rows,
       count(*) FILTER (WHERE t.entity_id IS NULL) AS missing_team,
       count(*) FILTER (WHERE e.merged_into_id IS NOT NULL) AS merged_entity,
       count(*) FILTER (WHERE oc.id IS NULL)       AS bad_old_cc,
       count(*) FILTER (WHERE nc.id IS NULL)       AS bad_new_cc,
       count(*) FILTER (WHERE t.country_id = oc.id)          AS to_fix,
       count(*) FILTER (WHERE t.country_id = nc.id)          AS already_fixed,
       count(*) FILTER (WHERE t.country_id IS NOT NULL
                          AND t.country_id <> oc.id
                          AND t.country_id <> nc.id)         AS conflict
  FROM fix f
  LEFT JOIN core.team t    ON t.entity_id = f.entity_id
  LEFT JOIN core.entity e  ON e.id = f.entity_id
  LEFT JOIN core.country oc ON oc.code = f.old_cc
  LEFT JOIN core.country nc ON nc.code = f.new_cc;

-- 3. Soronkénti kép: mi történik.
SELECT f.grp, f.competition, e.canonical_name AS team,
       oc.code AS now_cc, nc.code AS new_cc,
       CASE WHEN t.entity_id IS NULL          THEN 'HIÁNYZÓ CSAPAT'
            WHEN t.country_id = oc.id         THEN 'javítandó'
            WHEN t.country_id = nc.id         THEN 'már jó'
            ELSE 'ÜTKÖZÉS (kézi döntés)' END AS status
  FROM fix f
  LEFT JOIN core.team t     ON t.entity_id = f.entity_id
  LEFT JOIN core.entity e   ON e.id = f.entity_id
  LEFT JOIN core.country oc ON oc.id = t.country_id AND oc.code = f.old_cc
  LEFT JOIN core.country nc ON nc.code = f.new_cc
 ORDER BY f.grp, f.competition, team;

-- 4. Gate-hatás szimuláció (csak olvasás): a blokkolóval `withheld` sorok
--    újraértékelése a javított országokkal. Egyszerűsítés: nincs
--    member-country kivétel és nincs placeholder-szűrés; a T-osztály
--    versenyeinél ezek nem játszanak.
WITH withheld AS (
    SELECT g.match_id
      FROM ops.publish_gate g
     WHERE g.state = 'withheld'
       AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
),
sides AS (
    SELECT w.match_id, m.competition_id, m.home_team_id, m.away_team_id,
           CASE WHEN ht.code LIKE 'GB-%' OR ht.code = 'HUN' THEN CASE WHEN ht.code='HUN' THEN 'HU' ELSE 'GB' END
                ELSE coalesce(NULLIF(ht.code,''),'XX') END AS home_cc,
           CASE WHEN at.code LIKE 'GB-%' OR at.code = 'HUN' THEN CASE WHEN at.code='HUN' THEN 'HU' ELSE 'GB' END
                ELSE coalesce(NULLIF(at.code,''),'XX') END AS away_cc,
           coalesce(cc.code,'XX') AS comp_cc,
           EXISTS (SELECT 1 FROM fix f
                    WHERE f.entity_id IN (h.entity_id, a.entity_id)) AS touched,
           EXISTS (SELECT 1 FROM fix f
                    WHERE f.entity_id = h.entity_id) AS home_fix,
           EXISTS (SELECT 1 FROM fix f
                    WHERE f.entity_id = a.entity_id) AS away_fix
      FROM withheld w
      JOIN core.match m        ON m.id = w.match_id
      LEFT JOIN core.team h    ON h.id = m.home_team_id
      LEFT JOIN core.country ht ON ht.id = h.country_id
      LEFT JOIN core.team a    ON a.id = m.away_team_id
      LEFT JOIN core.country at ON at.id = a.country_id
      LEFT JOIN core.competition c ON c.id = m.competition_id
      LEFT JOIN core.country cc ON cc.id = c.country_id
),
fixed_sides AS (
    SELECT s.match_id,
           coalesce(fh.new_cc, s.home_cc) AS home_after,
           coalesce(fa.new_cc, s.away_cc) AS away_after,
           s.home_cc, s.away_cc, s.comp_cc, s.touched, s.home_fix, s.away_fix,
           s.competition_id, s.home_team_id, s.away_team_id
      FROM sides s
      LEFT JOIN core.match m  ON m.id = s.match_id
      LEFT JOIN core.team h   ON h.id = m.home_team_id
      LEFT JOIN core.team a   ON a.id = m.away_team_id
      LEFT JOIN fix fh ON fh.entity_id = h.entity_id
      LEFT JOIN fix fa ON fa.entity_id = a.entity_id
),
eval AS (
    SELECT *,
           (comp_cc NOT IN ('XX','UNK','ZZ','INT','EUR','')
            AND home_cc NOT IN ('XX','UNK','ZZ','INT','EUR','')
            AND away_cc NOT IN ('XX','UNK','ZZ','INT','EUR','')
            AND home_cc <> comp_cc AND away_cc <> comp_cc) AS blocked_before,
           (comp_cc NOT IN ('XX','UNK','ZZ','INT','EUR','')
            AND home_after NOT IN ('XX','UNK','ZZ','INT','EUR','')
            AND away_after NOT IN ('XX','UNK','ZZ','INT','EUR','')
            AND home_after <> comp_cc AND away_after <> comp_cc) AS blocked_after,
           -- blokkoló oldal, amelynek csapata a javítási listán van
           ((home_cc <> comp_cc AND home_fix) OR (away_cc <> comp_cc AND away_fix)) AS fix_side
      FROM fixed_sides
)
SELECT count(*)                                                     AS withheld_foreign,
       count(*) FILTER (WHERE blocked_before)                       AS blocked_before,
       count(*) FILTER (WHERE blocked_before AND fix_side)          AS fix_side_matches,
       count(*) FILTER (WHERE blocked_before AND fix_side AND NOT blocked_after) AS resolved,
       count(*) FILTER (WHERE blocked_before AND fix_side AND blocked_after)     AS still_blocked,
       count(*) FILTER (WHERE blocked_before AND NOT fix_side)      AS out_of_scope
  FROM eval;

-- 4b. A javítás után is blokkoló meccsek (elvárt: 0, ha minden blokkoló oldal
--     a listán van). Ha nem 0, ezek kézi döntést igényelnek (C-lista).
WITH withheld AS (
    SELECT g.match_id
      FROM ops.publish_gate g
     WHERE g.state = 'withheld'
       AND g.blockers @> '[{"rule_key":"FOREIGN_TEAMS_DOMESTIC_COMPETITION"}]'::jsonb
)
SELECT c.name AS competition, count(*) AS matches
  FROM withheld w
  JOIN core.match m ON m.id = w.match_id
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  LEFT JOIN core.team hf ON hf.entity_id = h.entity_id
  LEFT JOIN core.team af ON af.entity_id = a.entity_id
 WHERE NOT (EXISTS (SELECT 1 FROM fix f WHERE f.entity_id IN (h.entity_id, a.entity_id)))
 GROUP BY 1 ORDER BY 2 DESC;

-- 5. Élesítés: csak `-v apply=true` esetén. Egy tranzakció, soronként zárolva.
\if :apply
WITH before AS (
    SELECT t.id, t.entity_id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t
      JOIN fix f ON f.entity_id = t.entity_id
      JOIN core.country oc ON oc.code = f.old_cc
     WHERE t.country_id = oc.id
       FOR UPDATE OF t
),
fixed AS (
    UPDATE core.team t
       SET country_id = nc.id
      FROM before b
      JOIN fix f       ON f.entity_id = b.entity_id
      JOIN core.country nc ON nc.code = f.new_cc
     WHERE t.id = b.id
    RETURNING t.id, t.entity_id, nc.id AS new_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_country_correction', 'team', fi.id,
       jsonb_build_object(
           'policy', 'team-country-fix-2026-12-11',
           'group', f.grp,
           'competition', f.competition,
           'from_country_id', b.old_country_id,
           'to_country_id', fi.new_country_id,
           'evidence', 'a csapat meccsei a verseny országának bajnokságában vannak; egyetlen forrás-ref, azonos országgal',
           'old_row', b.old_row),
       now()
  FROM fixed fi
  JOIN before b ON b.id = fi.id
  JOIN fix f    ON f.entity_id = fi.entity_id;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 6. Utóellenőrzés (apply után érdemi).
SELECT count(*) FILTER (WHERE t.country_id <> nc.id) AS wrong_after,
       count(*) FILTER (WHERE t.country_id = nc.id)  AS correct_after
  FROM fix f
  JOIN core.team t     ON t.entity_id = f.entity_id
  JOIN core.country nc ON nc.code = f.new_cc;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id, a.detail->'old_row' AS old_row
--       FROM ops.audit_event a
--      WHERE a.action = 'team_country_correction'
--        AND a.detail->>'policy' = 'team-country-fix-2026-12-11'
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
--        AND t.country_id IS DISTINCT FROM (b.old_row->>'country_id')::uuid
--     RETURNING t.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'team_country_correction_rollback', 'team', r.id,
--        jsonb_build_object('policy', 'team-country-fix-2026-12-11',
--                           'reason', 'rollback: vissza a javítás előtti országra'),
--        now()
--   FROM restored r;
-- COMMIT;
