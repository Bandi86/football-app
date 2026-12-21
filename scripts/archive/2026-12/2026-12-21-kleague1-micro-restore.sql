-- 2026-12-21 — A téves dedupe miatt kaszkádolt környezet/bíró/esemény sorok
-- visszaállítása a stage.observation fm:6503843 megfigyelésekből.
-- Policy: kleague1-micro-restore-2026-12-21
--
-- HÁTTÉR
--   A 2026-12-21-i téves dedupe pair (01a21ea3… áldozat) a core.match
--   törlésével kaszkádolta a fact.match_environment, fact.match_official és
--   fact.match_incidents sorokat is; ezek nem voltak a dedupe_archive
--   payloadjában. A research match_environment / match_referee / match_events
--   megfigyelések megvannak, ezért azokból visszaállíthatók.
--   (A fact.match_lineups / fact.match_player_stats / fact.match_shots /
--   fact.match_team_stats sorok a kaszkádban elvesztek, nem voltak
--   megfigyelésben és nem voltak az archívumban — ez dokumentált hiány.)
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl>

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

\if :apply
-- Környezet (a legfrissebb fm:6503843 match_environment megfigyelésből).
INSERT INTO fact.match_environment
  (match_id, source_id, captured_at, venue_name, venue_city, venue_country,
   venue_capacity, venue_surface, venue_lat, venue_lon, temperature_c,
   weather_description, wind_speed, wind_direction, humidity_pct,
   precipitation, cloud_cover_pct, weather_observed_at)
SELECT '01a21ea3-4bd8-722b-883c-bf240b06951b', o.source_id, o.observed_at,
       o.normalized_payload->>'venue_name', o.normalized_payload->>'venue_city',
       o.normalized_payload->>'venue_country',
       (o.normalized_payload->>'venue_capacity')::integer,
       o.normalized_payload->>'venue_surface',
       (o.normalized_payload->>'venue_lat')::double precision,
       (o.normalized_payload->>'venue_lon')::double precision,
       (o.normalized_payload->>'temperature_c')::double precision,
       o.normalized_payload->>'weather_description',
       (o.normalized_payload->>'wind_speed')::double precision,
       o.normalized_payload->>'wind_direction',
       (o.normalized_payload->>'humidity_pct')::double precision,
       (o.normalized_payload->>'precipitation')::double precision,
       (o.normalized_payload->>'cloud_cover_pct')::double precision,
       (o.normalized_payload->>'weather_observed_at')::timestamptz
  FROM stage.observation o
 WHERE o.source_record_key = 'fm:6503843'
   AND o.aspect = 'match_environment'
 ORDER BY o.observed_at DESC
 LIMIT 1
ON CONFLICT (match_id, source_id) DO NOTHING;

-- Bíró (match_referee megfigyelésből).
INSERT INTO fact.match_official
  (match_id, source_id, role, name, captured_at, country_code)
SELECT '01a21ea3-4bd8-722b-883c-bf240b06951b', o.source_id, 'referee',
       o.normalized_payload->>'name', o.observed_at,
       o.normalized_payload->>'country'
  FROM stage.observation o
 WHERE o.source_record_key = 'fm:6503843'
   AND o.aspect = 'match_referee'
 ORDER BY o.observed_at DESC
 LIMIT 1
ON CONFLICT (match_id, source_id, role) DO NOTHING;

-- Események (match_events megfigyelésből).
INSERT INTO fact.match_incidents
  (match_id, source_id, captured_at, incident_no, side, incident_type,
   player_source_id, player_entity_id, related_player_source_id,
   related_player_entity_id, minute, detail, player_name,
   related_player_name, score_after_home, score_after_away)
SELECT '01a21ea3-4bd8-722b-883c-bf240b06951b', o.source_id, o.observed_at,
       (e.ordinality)::integer,
       e.value->>'side', e.value->>'incident_type',
       e.value->>'player_source_id', NULL,
       e.value->>'related_player_source_id', NULL,
       (e.value->>'minute')::integer, e.value->>'detail',
       e.value->>'player_name', e.value->>'related_player_name',
       (e.value->>'score_after_home')::integer,
       (e.value->>'score_after_away')::integer
  FROM stage.observation o,
       LATERAL jsonb_array_elements(o.normalized_payload->'incidents') WITH ORDINALITY AS e(value, ordinality)
 WHERE o.source_record_key = 'fm:6503843'
   AND o.aspect = 'match_events'
 ORDER BY o.observed_at DESC
ON CONFLICT (match_id, source_id, incident_no) DO NOTHING;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif

COMMIT;
