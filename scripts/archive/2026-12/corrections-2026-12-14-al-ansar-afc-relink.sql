-- 2026-12-14 — Al Ansar: 3 AFC Challenge League meccs átkötése a libanoni klubra.
--
-- HÁTTÉR
-- A szaúdi `Al Ansar` entitás (`01a1fdc9-30f8-7029-8e76-263a538d9501`, SA, 320 meccs)
-- alatt 3 meccs van az `AFC Challenge League Grp. A` [XX] versenyben 2026-10-17 és
-- 2026-10-23 között. A szaúdi klub valódi (Saudi First Division, 244 meccs), tehát
-- nem rossz országkód: a 3 meccs rossz csapathoz került. A helyes cél a libanoni
-- `Al Ansar` (`01a259cc-98a2-7777-9a89-bd7ea517d830`, LB, 168 meccs).
--
-- BIZONYÍTÉK (forrás + adatbázis, 2026-12-14)
--  1. Forrás: mind a 3 meccs a `research` forrásból jött, forrás-kód
--     fm:6070988 / fm:6070990 / fm:6070991. Mindhárom `match_core` observation
--     ugyanazt a forrás-csapatot adja az Al Ansar oldalán: `fm:101732`.
--     A forrás `team_identity` payloadja: name "Al-Ansar", country_code "INT"
--     (nemzetközi), tehát a forrás országot nem ad — a döntés más bizonyítékon áll.
--  2. Ellenfél: `Al Ittihad` (`fm:102070`), a meccs-keretben 19 játékos SY
--     állampolgárságú → szír klub. Az AFC Challenge League nyugati csoportja:
--     Ahal [TM], Paro FC [BT], Al-Ittihad [SY], Al-Ansar [LB].
--  3. Al Ansar oldal: a 3 meccs keretében 17 LB játékos van (a kapus DZ,
--     néhány légiós TN/NG/SN/CM). Nader Matar, Majed Osman, Khalil Bader,
--     Mohammad Bou Saleh libanoni válogatottak → a libanoni Al-Ansar (Beirut).
--  4. Szaúdi klub nem indul AFC Challenge League-ben; a szaúdi Al Ansar
--     (Medina) meccsei a First Division League / Saudi League / King's Cup alatt vannak.
--  5. Nincs duplikáció: a libanoni entitásnak 2026 októberében 0 meccse van.
--
-- HATÓKÖR
--   core.match.home_team_id / away_team_id (3 sor, meccsenként 1 oldal)
--   + ops.audit_event. Eredmény, verseny, dátum, keret, játékos, név, ref nem változik.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. a meccs létezik, a verseny `AFC Challenge League%`, a dátum a kiinduló intervallumban;
--   2. a meccs adott oldalán most a szaúdi csapat áll; ha már a libanoni → `már jó`;
--      ha egy harmadik csapat → `ütközés`;
--   3. a forrás-observation szerint a meccs adott oldalán `fm:101732` áll (a 3 meccsre);
--   4. a libanoni cél él (nincs merge-ölve), van team-sora, senior férfi, LB;
--   5. nincs duplikáció: a cél csapatnak nincs ugyanakkor kezdődő meccse.
--
-- IDEMPOTENCIA
--   Csak `szaúdi → libanoni` irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-al-ansar-afc-relink.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-al-ansar-afc-relink.sql
--
-- VISSZAÁLLÁS
--   A lenti (kommentelt) blokk az audit `old_row` mezőjéből állít vissza,
--   policy: 'al-ansar-afc-relink-2026-12-14'. Maga is idempotens.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE want (
    match_id       uuid NOT NULL PRIMARY KEY,
    side           text NOT NULL CHECK (side IN ('home','away')),
    source_match   text NOT NULL,
    source_team    text NOT NULL,
    expect_kickoff timestamptz NOT NULL
) ON COMMIT DROP;

INSERT INTO want VALUES
    ('01a20da3-a3b9-73ed-90aa-41b83747a50c','home','fm:6070988','fm:101732','2026-10-17 15:00:00+00'),
    ('01a20d5c-d99d-7456-8beb-fcd7707705ca','away','fm:6070990','fm:101732','2026-10-20 12:00:00+00'),
    ('01a20d4f-3a0f-714a-ab0f-e83409018738','away','fm:6070991','fm:101732','2026-10-23 12:00:00+00');

-- A két entitás (a script nem keres nevet: fix azonosító).
CREATE TEMP TABLE sides ON COMMIT DROP AS
SELECT 'from' AS role, '01a1fdc9-30f8-7029-8e76-263a538d9501'::uuid AS entity_id, 'SA' AS cc
UNION ALL
SELECT 'to', '01a259cc-98a2-7777-9a89-bd7ea517d830'::uuid, 'LB';

CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.match_id, w.side, w.source_match, w.source_team,
       m.id IS NOT NULL                       AS match_exists,
       m.competition_id,
       m.kickoff_at,
       co.name                                AS competition_name,
       coalesce(cur.id, '00000000-0000-0000-0000-000000000000'::uuid) AS current_team_id,
       cur_e.canonical_name                   AS current_team_name,
       coalesce(cur_c.code,'-')               AS current_cc,
       to_t.id                                AS target_team_id,
       to_e.merged_into_id                    AS target_merged_into,
       coalesce(to_c.code,'-')                AS target_cc,
       to_t.gender                            AS target_gender,
       to_t.age_group                         AS target_age_group,
       (SELECT count(*) FROM stage.observation o
         WHERE o.entity_kind='match' AND o.aspect='match_core' AND o.natural_key = w.source_match
           AND jsonb_extract_path_text(o.normalized_payload,
                 CASE WHEN w.side='home' THEN 'source_home_id' ELSE 'source_away_id' END) = w.source_team)
                                              AS source_ok,
       (SELECT count(*) FROM stage.observation o
         WHERE o.entity_kind='match' AND o.aspect='match_core' AND o.natural_key = w.source_match)
                                              AS source_rows,
       (SELECT count(*) FROM core.match m2
          JOIN core.team t2 ON t2.id IN (m2.home_team_id, m2.away_team_id)
         WHERE m2.id <> w.match_id AND t2.id = to_t.id
           AND m2.kickoff_at = m.kickoff_at)
                                              AS dup_at_kickoff,
       'x'::text                              AS status
  FROM want w
  LEFT JOIN core.match m ON m.id = w.match_id
  LEFT JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.team cur ON cur.id = CASE WHEN w.side='home' THEN m.home_team_id ELSE m.away_team_id END
  LEFT JOIN core.entity cur_e ON cur_e.id = cur.entity_id
  LEFT JOIN core.country cur_c ON cur_c.id = cur.country_id
  LEFT JOIN core.team to_t ON to_t.entity_id = (SELECT entity_id FROM sides WHERE role='to')
  LEFT JOIN core.entity to_e ON to_e.id = to_t.entity_id
  LEFT JOIN core.country to_c ON to_c.id = to_t.country_id;

UPDATE cls SET status = CASE
    WHEN NOT match_exists                              THEN 'kihagyva: hiányzó meccs'
    WHEN competition_name NOT LIKE 'AFC Challenge League%' THEN 'kihagyva: más verseny'
    WHEN current_team_id = target_team_id              THEN 'már jó'
    WHEN current_team_id <> (SELECT entity_id FROM sides WHERE role='from') THEN 'ütközés (harmadik csapat)'
    WHEN source_rows <> 1 OR source_ok <> 1            THEN 'kihagyva: forrás-egyezés nincs'
    WHEN target_team_id IS NULL                        THEN 'kihagyva: hiányzó cél'
    WHEN target_merged_into IS NOT NULL                THEN 'kihagyva: cél merge-ölve'
    WHEN target_cc <> 'LB' OR target_gender <> 'male' OR target_age_group <> 'senior'
                                                       THEN 'kihagyva: cél kontextus eltér'
    WHEN dup_at_kickoff > 0                            THEN 'ütközés (duplikált kezdés)'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*)                                          AS sorok,
       count(*) FILTER (WHERE status='javítandó')        AS javitando,
       count(*) FILTER (WHERE status='már jó')           AS mar_jo,
       count(*) FILTER (WHERE status LIKE 'ütközés%')    AS utkozes,
       count(*) FILTER (WHERE status LIKE 'kihagyva%')   AS kihagyva
  FROM cls;

\echo '== SOROK =='
SELECT w.match_id, w.side, m.kickoff_at, co.name AS verseny,
       cur_e.canonical_name AS mostani_csapat, coalesce(cur_c.code,'-') AS mostani_cc,
       to_e.canonical_name  AS cel_csapat,     coalesce(to_c.code,'-')    AS cel_cc,
       w.source_match, w.source_team, w.source_ok, w.dup_at_kickoff, w.status
  FROM cls w
  LEFT JOIN core.match m ON m.id = w.match_id
  LEFT JOIN core.competition co ON co.id = m.competition_id
  LEFT JOIN core.team cur ON cur.id = w.current_team_id
  LEFT JOIN core.entity cur_e ON cur_e.id = cur.entity_id
  LEFT JOIN core.country cur_c ON cur_c.id = cur.country_id
  LEFT JOIN core.team to_t ON to_t.id = w.target_team_id
  LEFT JOIN core.entity to_e ON to_e.id = to_t.entity_id
  LEFT JOIN core.country to_c ON to_c.id = to_t.country_id
 ORDER BY w.kickoff_at, w.match_id;

\if :apply
WITH before AS (
    SELECT m.id, m.home_team_id, m.away_team_id, to_jsonb(m) AS old_row
      FROM core.match m JOIN cls ON cls.match_id = m.id
     WHERE cls.status = 'javítandó'
       FOR UPDATE OF m
), moved AS (
    UPDATE core.match m
       SET home_team_id = CASE WHEN c.side='home' THEN c.target_team_id ELSE b.home_team_id END,
           away_team_id = CASE WHEN c.side='away' THEN c.target_team_id ELSE b.away_team_id END,
           updated_at   = now()
      FROM before b JOIN cls c ON c.match_id = b.id
     WHERE m.id = b.id
    RETURNING m.id, c.side, c.target_team_id, b.old_row
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', mv.id,
       jsonb_build_object(
           'policy', 'al-ansar-afc-relink-2026-12-14',
           'batch', 'al-ansar-afc-2026-12-14',
           'reason', 'Az AFC Challenge League Grp. A 3 meccsén a forrás Al-Ansar oldala (fm:101732) a libanoni klub; a keret 17 LB játékost tartalmaz, az ellenfél Al-Ittihad szír (19 SY). A szaúdi Al Ansar nem indult a sorozatban.',
           'rule', 'source_team_id',
           'side', mv.side,
           'source_match_id', (SELECT w.source_match FROM cls w WHERE w.match_id = mv.id),
           'source_team_id', (SELECT w.source_team FROM cls w WHERE w.match_id = mv.id),
           'from_team_id', (SELECT entity_id FROM sides WHERE role='from'),
           'to_team_id', mv.target_team_id,
           'evidence', jsonb_build_array(
               'stage.observation match_core source_home_id/source_away_id = fm:101732',
               'fact.match_lineups: 17 LB játékos az Al-Ansar oldalon',
               'ellenfél Al-Ittihad keret: 19 SY játékos',
               'a libanoni entitásnak 2026 októberében nincs más meccse (nincs duplikáció)'),
           'old_row', mv.old_row),
       now()
  FROM moved mv;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

\echo '== UTÓELLENŐRZÉS (dry-runban a jelenlegi állapot) =='
SELECT (SELECT count(*) FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id,m.away_team_id)
         WHERE t.entity_id='01a259cc-98a2-7777-9a89-bd7ea517d830')            AS lb_meccs,
       (SELECT count(*) FROM core.match m JOIN core.team t ON t.id IN (m.home_team_id,m.away_team_id)
         WHERE t.entity_id='01a1fdc9-30f8-7029-8e76-263a538d9501')            AS sa_meccs,
       (SELECT count(*) FROM cls WHERE status='javítandó')                    AS meg_javitando,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action='match_team_relink'
           AND a.detail->>'batch'='al-ansar-afc-2026-12-14')                  AS relink_audit;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS match_id, to_jsonb(a.detail->'old_row') AS old_row,
--            a.created_at
--       FROM ops.audit_event a
--      WHERE a.action='match_team_relink'
--        AND a.detail->>'policy'='al-ansar-afc-relink-2026-12-14'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event x
--                         WHERE x.action='match_team_relink_rollback'
--                           AND x.subject_id=a.subject_id
--                           AND x.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m
--        SET home_team_id = (b.old_row->>'home_team_id')::uuid,
--            away_team_id = (b.old_row->>'away_team_id')::uuid,
--            updated_at   = now()
--       FROM applied b
--      WHERE m.id = b.match_id
--        AND (m.home_team_id IS DISTINCT FROM (b.old_row->>'home_team_id')::uuid
--          OR m.away_team_id IS DISTINCT FROM (b.old_row->>'away_team_id')::uuid)
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_team_relink_rollback', 'match', r.id,
--        jsonb_build_object('policy','al-ansar-afc-relink-2026-12-14',
--                           'reason','rollback: vissza a relink előtti csapatra'),
--        now()
--   FROM restored r;
-- COMMIT;
