-- 2026-12-18 — CONCACAF női világbajnoki selejtezők (1991–2022) férfi
-- nemzeti-válogatott entitásainak átkötése a női válogatott entitásokra.
-- Policy: wwc-concacaf-history-gender-relink-2026-12-18
--
-- PROBLÉMA
--   A `Women's World Cup Qualification CONCACAF` 1991–2022 közötti 131
--   meccse (mind v1-import) 27 CONCACAF-tagország FÉRFI nemzeti
--   válogatott entitására van linkelve, mert a v1 forrás a csapatneveket
--   nemek jelölése nélkül ("Cuba", "Aruba") hozta. A 2026-os női
--   selejtezők már helyesek.
--
-- HATÓKÖR
--   A 131 meccs home/away_team_id átkötése a megfelelő női senior
--   válogatott entitásra. 23 országnak már van női senior válogatott
--   entitása (neve "X (női)", "X (W)" vagy "X"); 4 országnak
--   (Antigua and Barbuda, Bahamas, British Virgin Islands, Guadeloupe)
--   új női entitás + csapat jön létre "X (női)" névvel (US/GB stb. ország
--   a férfi párról). Audit: `team_entity_create` (4), `match_team_relink`
--   (131, old_row másolattal).
--   A férfi válogatott entitások és a férfi meccseik érintetlenek.
--
-- FUTTATÁS: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 [-v apply=true] -f <ez>
-- VISSZAÁLLÍTÁS: scripts/archive/2026-12/rollback-2026-12-18-wwc-concacaf-history-gender.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif

BEGIN;

CREATE TEMP TABLE bad_teams ON COMMIT DROP AS
SELECT DISTINCT t.id AS male_id, t.name, t.country_id
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id AND c.name = 'Women''s World Cup Qualification CONCACAF'
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id)
 WHERE (h.gender <> 'female' OR a.gender <> 'female')
   AND t.gender <> 'female';

CREATE TEMP TABLE existing_map ON COMMIT DROP AS
SELECT bt.male_id, ft.id AS female_id
  FROM bad_teams bt
  JOIN LATERAL (
      SELECT x.id
        FROM core.team x
       WHERE x.gender = 'female' AND x.age_group = 'senior' AND x.branch = 'women'
         AND x.country_id = bt.country_id
         AND x.name IN (bt.name || ' (női)', bt.name || ' (W)', bt.name)
       ORDER BY CASE WHEN x.name = bt.name THEN 1 ELSE 0 END, x.id
       LIMIT 1
  ) ft ON true;

CREATE TEMP TABLE new_teams ON COMMIT DROP AS
SELECT bt.male_id, gen_random_uuid() AS female_id, bt.name || ' (női)' AS name, bt.country_id
  FROM bad_teams bt
 WHERE NOT EXISTS (SELECT 1 FROM existing_map em WHERE em.male_id = bt.male_id);

SELECT (SELECT count(*) FROM bad_teams) AS bad_team_count,
       (SELECT count(*) FROM existing_map) AS existing_female,
       (SELECT count(*) FROM new_teams) AS new_female_teams;

INSERT INTO core.entity (id, kind, canonical_name, country_id)
SELECT female_id, 'team', name, country_id FROM new_teams
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
SELECT female_id, female_id, country_id, name, 'female', 'senior', 'women', true FROM new_teams
ON CONFLICT (id) DO NOTHING;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create', 'team', nt.female_id,
       jsonb_build_object(
           'policy', 'wwc-concacaf-history-gender-relink-2026-12-18',
           'reason', 'hiányzó CONCACAF női senior válogatott entitás a történelmi női VB-selejtező meccsekhez',
           'team_id', nt.female_id,
           'male_team_id', nt.male_id,
           'name', nt.name,
           'gender', 'female',
           'branch', 'women',
           'country_id', nt.country_id
       ), now()
  FROM new_teams nt;

CREATE TEMP TABLE team_map ON COMMIT DROP AS
SELECT male_id, female_id FROM existing_map
UNION ALL
SELECT male_id, female_id FROM new_teams;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id,
       m.home_team_id AS old_home,
       COALESCE(hm.female_id, m.home_team_id) AS new_home,
       m.away_team_id AS old_away,
       COALESCE(am.female_id, m.away_team_id) AS new_away,
       to_jsonb(m) AS old_row
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id AND c.name = 'Women''s World Cup Qualification CONCACAF'
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  LEFT JOIN team_map hm ON hm.male_id = m.home_team_id
  LEFT JOIN team_map am ON am.male_id = m.away_team_id
 WHERE (h.gender <> 'female' OR a.gender <> 'female')
   AND (hm.male_id IS NOT NULL OR am.male_id IS NOT NULL);

SELECT count(*) AS cel FROM target;

UPDATE core.match m
   SET home_team_id = t.new_home,
       away_team_id = t.new_away,
       updated_at = now()
  FROM target t
 WHERE m.id = t.id
   AND (m.home_team_id IS DISTINCT FROM t.new_home OR m.away_team_id IS DISTINCT FROM t.new_away);

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', t.id,
       jsonb_build_object(
           'policy', 'wwc-concacaf-history-gender-relink-2026-12-18',
           'reason', 'CONCACAF női VB-selejtező 1991–2022: férfi nemzeti entitás -> női senior válogatott entitás',
           'old_home_team_id', t.old_home,
           'old_away_team_id', t.old_away,
           'new_home_team_id', t.new_home,
           'new_away_team_id', t.new_away,
           'old_row', t.old_row
       ), now()
  FROM target t
 WHERE NOT EXISTS (
     SELECT 1 FROM ops.audit_event e
      WHERE e.subject_id = t.id
        AND e.action = 'match_team_relink'
        AND e.detail->>'policy' = 'wwc-concacaf-history-gender-relink-2026-12-18'
 );

DO $$
DECLARE
    n_remaining bigint;
BEGIN
    SELECT count(*) INTO n_remaining
      FROM core.match m
      JOIN core.competition c ON c.id = m.competition_id AND c.name = 'Women''s World Cup Qualification CONCACAF'
      JOIN core.team h ON h.id = m.home_team_id
      JOIN core.team a ON a.id = m.away_team_id
     WHERE h.gender <> 'female' OR a.gender <> 'female';
    RAISE NOTICE 'POST-CHECK: WWC CONCACAF férfi entitású sor maradt = %', n_remaining;
    IF n_remaining <> 0 THEN
        RAISE EXCEPTION 'WWC CONCACAF férfi entitású sor maradt: %', n_remaining;
    END IF;
END $$;

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
