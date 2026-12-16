-- 2026-12-12 — „Csak ország” team-refek: pontos besorolási szabály (csak olvasás).
--
-- A 2026-12-11-i lista a `mq > 3 × me` arányt használta a csapat-ország
-- eldöntésére. Ez önkényes: nincs adat-alapja, és a csak nemzetközi
-- (kontinentális) tornákon játszó válogatottakat is félreoszthatja, mert ott a
-- verseny országa nem a csapat országa. Ez a script a helyébe lépő szabályt
-- méri. Adatot nem ír.
--
-- FOGALMAK
--   hazai verseny       core.competition.country_id kódja valós országkód
--                       (nem `XX`, `NULL`, `EUR`, `INT`, `UNK`, `ZZ`)
--   nemzetközi verseny  a fenti kód `XX` vagy `NULL` (BL, Libertadores,
--                       válogatott mérkőzések stb.)
--   cross-border liga   a `domain::identity::cross_border_member_countries`
--                       listája szerint: MLS / MLS Next Pro / Major League
--                       Soccer → US + CA. A kód ugyanazt a feltételt használja.
--   D                   a csapat nem lezárt (`status <> 'canceled'`) meccseinek
--                       hazai verseny-országkód-halmaza
--
-- SZABÁLY (sorrendben, az első találat dönt; szám- és arányküszöb nincs)
--   R1  a csapat országa `XX` vagy NULL → a forrás kontextus kódja pótolja
--       (név-egyezés + nincs névazonos iker). Ez a S310 batch.
--   R2  a forrás kontextus kódja hiányzik (`XX`/NULL) → nincs írás.
--   R3  cross-border liga, és a csapat mostani országa a liga tagországa →
--       nincs írás (a klub országa jó, a liga országa más).
--   R4  |D| = 0 → nincs hazai verseny, a meccs nem ad országot → nincs írás.
--       Ide tartoznak a kontinentális tornákon játszó válogatottak.
--   R5  |D| ≥ 2 → a meccsadat ellentmond → nincs írás, kézi döntés.
--   R6  |D| = 1, X = mostani ország → nincs írás, a ref rendben.
--   R7  |D| = 1, X ≠ mostani ország, és a forrás kódja = X → javítás X-re:
--       két független bizonyíték (meccs-verseny + forrás) egyezik.
--   R8  |D| = 1, X ≠ mostani ország, de a forrás kódja ≠ X → a két forrás
--       ellentmond → nincs írás, kézi döntés.
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/check-2026-12-12-country-only-rule.sql

\set ON_ERROR_STOP on

CREATE OR REPLACE FUNCTION pg_temp.plain(n text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT translate(lower(coalesce(n,'')),'áàâäãåāăąéèêëēėęěíìîïīįóòôöõøōőúùûüūűůýÿñńçčćžšśğışţțđðłæ','aaaaaaaaaeeeeeeeiiiiiooooooouuuuuuuuyncccczgisttddla') $$;
CREATE OR REPLACE FUNCTION pg_temp.toks(n text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(array_agg(DISTINCT t ORDER BY t), '{}') FROM unnest(regexp_split_to_array(pg_temp.plain(n), '[^a-z0-9]+')) t
   WHERE length(t) > 1 AND t NOT IN ('fc','cf','sc','afc','fk','cd','ac','ca','club','de','of','the','sv','sk','bk','if','ff','bc','nk','hk','us','as','ss','ssc','kf','mfk','pfc','pfk','gks','lks','mks','ok') $$;

CREATE TEMP TABLE cls AS
WITH base AS (
    SELECT r.id AS ref_id, q.id AS queue_id, q.proposed_name AS sname,
           e.canonical_name AS ename, e.id AS entity_id,
           upper(btrim(coalesce(q.context->>'country_code',''))) AS q_cc,
           coalesce(upper(c.code),'') AS e_cc,
           t.id AS team_id, s.code AS source,
           pg_temp.toks(q.proposed_name) = pg_temp.toks(e.canonical_name) AS name_ok
      FROM identity.source_entity_ref r
      JOIN identity.review_queue q ON q.source_id = r.source_id
                                  AND q.entity_kind = 'team'
                                  AND q.source_entity_id = r.source_entity_id
      JOIN core.entity e ON e.id = r.entity_id AND e.kind = 'team' AND e.merged_into_id IS NULL
      JOIN core.team t ON t.entity_id = e.id
      LEFT JOIN core.country c ON c.id = t.country_id
      LEFT JOIN ops.source s ON s.id = r.source_id
     WHERE r.entity_kind = 'team' AND r.status = 'active'
       -- a név-egyezés és a forrás-kód őr már itt szűr, hogy a
       -- ref-enkénti egy sor a jó review-sorból jöjjön
       AND pg_temp.toks(q.proposed_name) = pg_temp.toks(e.canonical_name)
       AND cardinality(pg_temp.toks(q.proposed_name)) > 0
       AND upper(btrim(coalesce(q.context->>'country_code',''))) ~ '^[A-Z]{2}$'
), refs AS (
    -- a „csak ország” osztály: a két kód ismert, eltér (GB home nation = GB);
    -- egy refhez több review-sor is tartozhat, ezért ref-enként egy sor
    SELECT DISTINCT ON (ref_id) * FROM base
     WHERE name_ok AND e_cc <> ''
       AND replace(replace(replace(q_cc,'GB-WLS','GB'),'GB-SCT','GB'),'GB-ENG','GB')
        <> replace(replace(replace(e_cc,'GB-WLS','GB'),'GB-SCT','GB'),'GB-ENG','GB')
     ORDER BY ref_id, queue_id
), ref_teams AS (
    SELECT DISTINCT team_id FROM refs
), sides AS (
    SELECT m.home_team_id AS team_id, m.id, m.status, co.name AS comp_name, cc.code AS comp_cc
      FROM core.match m
      JOIN core.competition co ON co.id = m.competition_id
      LEFT JOIN core.country cc ON cc.id = co.country_id
     WHERE m.home_team_id IN (SELECT team_id FROM ref_teams)
    UNION ALL
    SELECT m.away_team_id, m.id, m.status, co.name, cc.code
      FROM core.match m
      JOIN core.competition co ON co.id = m.competition_id
      LEFT JOIN core.country cc ON cc.id = co.country_id
     WHERE m.away_team_id IN (SELECT team_id FROM ref_teams)
), mfeat AS (
    SELECT team_id,
           count(id) FILTER (WHERE status <> 'canceled') AS open_matches,
           count(id) AS all_matches,
           coalesce(array_agg(DISTINCT comp_cc)
                      FILTER (WHERE status <> 'canceled'
                                AND comp_cc IS NOT NULL
                                AND comp_cc NOT IN ('XX','EUR','INT','UNK','ZZ')), '{}') AS d_codes,
           coalesce(bool_or(status <> 'canceled'
                            AND (lower(identity.fold_name(comp_name)) LIKE 'mls%'
                                 OR lower(identity.fold_name(comp_name)) LIKE '%majorleaguesoccer%')), false) AS cross_border
      FROM sides
     GROUP BY team_id
), feat AS (
    SELECT r.*,
           coalesce(f.open_matches, 0) AS open_matches,
           coalesce(f.all_matches, 0) AS all_matches,
           coalesce(f.d_codes, '{}') AS d_codes,
           coalesce(f.cross_border, false) AS cross_border
      FROM refs r
      LEFT JOIN mfeat f ON f.team_id = r.team_id
), numbered AS (
    SELECT f.*, cardinality(d_codes) AS d_n FROM feat f
), cls AS (
    SELECT n.*,
           CASE
             WHEN q_cc IN ('', 'XX', 'NULL')           THEN 'R2 forrás hiányos — nincs írás'
             WHEN e_cc IN ('XX', 'NULL')               THEN 'R1 XX-pótlás — S310 batch'
             WHEN cross_border AND e_cc IN ('US','CA') THEN 'R3 cross-border liga — nincs írás'
             WHEN d_n = 0                              THEN 'R4 nincs hazai verseny — nincs írás'
             WHEN d_n >= 2                             THEN 'R5 több hazai ország — kézi'
             WHEN d_codes[1] = e_cc                    THEN 'R6 a ref rendben — nincs írás'
             WHEN d_codes[1] = q_cc                    THEN 'R7 javítás → ' || d_codes[1]
             ELSE 'R8 forrás és meccs ellentmond — kézi'
           END AS status
      FROM numbered n
)
SELECT * FROM cls;

-- Összegzés osztályonként.
SELECT status, count(*) AS refs, sum(all_matches) AS matches
  FROM cls
 GROUP BY 1 ORDER BY 1;

-- Soronkénti kép (a javítandók elöl).
SELECT CASE WHEN status LIKE 'R7%' THEN 0 ELSE 1 END AS sort,
       status, q_cc AS src_cc, e_cc AS now_cc,
       array_to_string(d_codes, ',') AS d_codes, open_matches, all_matches,
       source, ename, sname, ref_id, team_id
  FROM cls
 ORDER BY 1, status, ename;
