-- 2026-12-11 — „Csak ország" team-refek: mérés (csak olvasás).
--
-- Szabály: aktív team-ref, ahol a forrás országkódja és a cél team országkódja
-- ismert, eltér (GB / GB-SCT / GB-WLS egy ország), és a két név normalizált
-- token-halmaza egyezik. Részletek és a lista:
-- docs/superpowers/plans/2026-12-11-country-only-refs.md
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/audit-2026-12-11-country-only-refs.sql

\set ON_ERROR_STOP on

CREATE OR REPLACE FUNCTION pg_temp.plain(n text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
  SELECT translate(lower(coalesce(n,'')),'áàâäãåāăąéèêëēėęěíìîïīįóòôöõøōőúùûüūűůýÿñńçčćžšśğışţțđðłæ','aaaaaaaaaeeeeeeeiiiiiooooooouuuuuuuuyncccczgisttddla') $$;
CREATE OR REPLACE FUNCTION pg_temp.toks(n text) RETURNS text[] LANGUAGE sql IMMUTABLE AS $$
  SELECT coalesce(array_agg(DISTINCT t ORDER BY t), '{}') FROM unnest(regexp_split_to_array(pg_temp.plain(n), '[^a-z0-9]+')) t
   WHERE length(t) > 1 AND t NOT IN ('fc','cf','sc','afc','fk','cd','ac','ca','club','de','of','the','sv','sk','bk','if','ff','bc','nk','hk','us','as','ss','ssc','kf','mfk','pfc','pfk','gks','lks','mks','ok') $$;
WITH base AS (
  SELECT r.id AS ref_id, q.proposed_name AS sname, e.canonical_name AS ename, e.id AS ent,
         pg_temp.toks(q.proposed_name) AS st, pg_temp.toks(e.canonical_name) AS et,
         upper(btrim(coalesce(q.context->>'country_code',''))) AS q_cc,
         coalesce(upper(c.code),'') AS e_cc, s.code AS source, t.gender, t.age_group
    FROM identity.source_entity_ref r
    JOIN identity.review_queue q ON q.source_id=r.source_id AND q.entity_kind='team' AND q.source_entity_id=r.source_entity_id
    JOIN core.entity e ON e.id=r.entity_id AND e.kind='team'
    JOIN core.team t ON t.entity_id=e.id
    LEFT JOIN core.country c ON c.id=t.country_id
    LEFT JOIN ops.source s ON s.id=r.source_id
   WHERE r.entity_kind='team' AND r.status='active'
), cls AS (
  SELECT * FROM base
   WHERE q_cc ~ '^[A-Z]{2}$' AND e_cc ~ '^[A-Z]{2}$' AND cardinality(st)>0 AND st=et
     AND replace(replace(replace(q_cc,'GB-WLS','GB'),'GB-SCT','GB'),'GB-ENG','GB')
      <> replace(replace(replace(e_cc,'GB-WLS','GB'),'GB-SCT','GB'),'GB-ENG','GB')
)
SELECT DISTINCT ON (ref_id) ref_id, source, sname, ename, q_cc, e_cc, ent, gender, age_group,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id=cls.ent OR m.away_team_id=cls.ent) AS matches,
       (SELECT count(*) FROM core.match m JOIN core.competition co ON co.id=m.competition_id JOIN core.country cc ON cc.id=co.country_id
         WHERE (m.home_team_id=cls.ent OR m.away_team_id=cls.ent) AND cc.code=cls.q_cc) AS m_q,
       (SELECT count(*) FROM core.match m JOIN core.competition co ON co.id=m.competition_id JOIN core.country cc ON cc.id=co.country_id
         WHERE (m.home_team_id=cls.ent OR m.away_team_id=cls.ent) AND cc.code=cls.e_cc) AS m_e
  FROM cls ORDER BY ref_id;
