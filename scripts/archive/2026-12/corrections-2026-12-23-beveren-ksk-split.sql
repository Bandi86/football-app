-- 2026-12-23 — Beveren / KSK Beveren történelmi szétválasztás: 1995–2007 Pro League
-- és 5 footballdata-only Challenger sor átkötése, 2 mellékcsatolt fd megfigyelés
-- áthelyezése, 2005-01-15 szennyezett provenance javítása, v1t-4735 ref pótlása.
-- Policy: beveren-ksk-split-2026-12-23
--
-- HÁTTÉR ÉS BIZONYÍTÉK
--   A „Beveren” (01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f) a jelenlegi klub
--   (KV Red Star Waasland 2004–2010 -> Waasland-Beveren 2010–2022 -> SK Beveren
--   2022+), a „KSK Beveren” (01a24b4b-268d-7087-92d3-3fc90d684fb1) a
--   történelmi klub (stamnummer 2300, 1935–2010, 2022-től amatőr újraélesztés).
--   A footballdata `beveren` source key a történelmi KSK meccseit is a jelenlegi
--   klub entitásraoldotta 1995–2007 között: 321 Belgian Pro League sor és
--   5 olyan Challenger Pro League sor, amelyek footballdata megfigyelése
--   `Belgian Pro League` (2004-09-12, 2005-12-10, 2006-04-22, 2006-12-16,
--   2007-02-10). Ezek a KSK Beveren Pro League-meccsei; a verseny és szezon
--   helyesbítése a fd megfigyelés alapján történik.
--   A 2005-02-05-i és 2006-02-04-i Challenger sorok ezzel szemben valódi
--   Red Star Waasland (Beveren) meccsek (v1t-4735, 2:0 ill. 2:2), csak a rajtuk
--   lévő fd `Belgian Pro League` megfigyelés (3:1 ill. 1:1) tartozik a KSK
--   entitás ugyanazon napi Pro League sorához: az 5+5 provenance sor
--   subject_id-ját áthelyezzük a megfelelő KSK sorra.
--   A 2005-01-15-i Club Brugge–Beveren Pro League sor (01a1ea19-33da...) eredménye
--   0:1 volt, mert a v1 `Excelsior Virton–Beveren` Challenger 0:1 megfigyelés
--   (01a25ac1-0818-70b7-9893-27ccc8888162, v1t-11081/v1t-4735) tévesen erre a
--   sorra csatlakozott. A fd (club-brugge/beveren 3:1) és a v1 Pro League
--   (v1t-1361/v1t-4612 3:1) megfigyelés szerint a valódi eredmény 3:1; a 0:1
--   megfigyelésnek külön kanonikus Challenger sort adunk (Excelsior Virton–
--   Beveren, 2005-01-15, 2004/05, date_only).
--   A KSK entitáson lévő 7 direct meccs (2005-11-12 Cup + 6 Challenger 2007–2010)
--   és az 5 2025–2026-os amatőr kupameccs változatlanul marad; a Beveren
--   entitás 2010 utáni sorai, a 2005–2007-es Red Star Challenger sorok és a
--   2026-os core.standing / fact.season_team_stats / core.player_team_spell
--   adatok nem érintettek.
--   A v1t-4735 (`Beveren`) korábban nem szerepelt identity.source_entity_ref-ben;
--   manual_review ref pótlása a determinisztikus feloldásért.
--
-- HATÓKÖR
--   core.match: 326 sor home_team_id/away_team_id (Beveren -> KSK Beveren),
--     ebből 5 sor competition_id + season_id is (Challenger -> Belgian Pro League);
--     1 új Challenger sor (2005-01-15 Excelsior Virton–Beveren 0:1).
--   core.match_result: 1 sor 0:1 -> 3:1; 1 új sor 0:1.
--   ops.publish_gate: 1 új sor.
--   fact.provenance: 10 sor subject_id (2 fd obs + 1 v1 obs áthelyezése).
--   identity.source_entity_ref: 1 ref (v1t-4735 -> Beveren).
--   ops.audit_event: match_team_relink (326), match_result_fix (1),
--     match_split_create (1), provenance_subject_relink (3), identity_ref_link (1).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-23-beveren-ksk-split.sql
--   Íráshoz: ugyanez -v apply=true
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-23-beveren-ksk-split.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;
SET LOCAL search_path = public, core, ops, identity, fact, stage;

\echo '== 0) Előfeltételek =='
DO $$
DECLARE
  n integer;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM core.entity e JOIN core.team t ON t.entity_id = e.id
    WHERE e.id = '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid
      AND e.kind = 'team' AND e.merged_into_id IS NULL
      AND e.canonical_name = 'Beveren' AND t.gender = 'male'
      AND t.age_group = 'senior' AND t.branch = 'senior'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: Beveren entitás nem aktív BE/male/senior/senior';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM core.entity e JOIN core.team t ON t.entity_id = e.id
    WHERE e.id = '01a24b4b-268d-7087-92d3-3fc90d684fb1'::uuid
      AND e.kind = 'team' AND e.merged_into_id IS NULL
      AND e.canonical_name = 'KSK Beveren' AND t.gender = 'male'
      AND t.age_group = 'senior' AND t.branch = 'senior'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: KSK Beveren entitás nem aktív BE/male/senior/senior';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM core.entity e JOIN core.team t ON t.entity_id = e.id
    WHERE e.id = '01a254fa-9a38-739e-992a-224b3613a57b'::uuid
      AND e.kind = 'team' AND e.merged_into_id IS NULL
      AND e.canonical_name = 'Excelsior Virton'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: Excelsior Virton entitás nem aktív';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.competition WHERE id = '01a1e9e3-cb52-7741-87d3-03e3ae59dc57'::uuid AND name = 'Belgian Pro League')
     OR NOT EXISTS (SELECT 1 FROM core.competition WHERE id = '01a1f9ee-2f3d-7417-959a-45eedd700c7e'::uuid AND name = 'Challenger Pro League') THEN
    RAISE EXCEPTION 'előfeltétel: a két belga verseny ID-ja nem egyezik';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM core.season WHERE id = '01a24be4-fa5e-7649-86b2-fc4413d733c3'::uuid AND label = '2004/05')
     OR NOT EXISTS (SELECT 1 FROM core.season WHERE id = '01a1ea19-32af-76d6-827e-12c1eb0a1d7c'::uuid AND label = '2004/05') THEN
    RAISE EXCEPTION 'előfeltétel: a 2004/05 szezonok nem találhatók';
  END IF;
  IF EXISTS (SELECT 1 FROM ops.audit_event WHERE detail->>'policy' = 'beveren-ksk-split-2026-12-23') THEN
    RAISE EXCEPTION 'előfeltétel: a policy már alkalmazva van (előbb rollback)';
  END IF;
  IF EXISTS (SELECT 1 FROM core.match WHERE id = '138b054b-20eb-4181-8381-438ffb2589eb'::uuid) THEN
    RAISE EXCEPTION 'előfeltétel: az új Challenger sor ID-ja már foglalt';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM core.match_result
     WHERE match_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid
       AND home_ft = 0 AND away_ft = 1
  ) THEN
    RAISE EXCEPTION 'előfeltétel: a 2005-01-15-i sor eredménye nem 0:1';
  END IF;
  IF EXISTS (
    SELECT 1 FROM identity.source_entity_ref r JOIN ops.source s ON s.id = r.source_id
     WHERE s.code = 'v1-import' AND r.entity_kind = 'team' AND r.source_entity_id = 'v1t-4735'
  ) THEN
    RAISE EXCEPTION 'előfeltétel: a v1t-4735 ref már létezik';
  END IF;
END $$;

-- 1) A 326 átkötendő sor (321 Pro League + 5 fd-only Challenger)
CREATE TEMP TABLE relink_target ON COMMIT DROP AS
WITH scope AS (
  SELECT m.id
    FROM core.match m
    JOIN core.competition c ON c.id = m.competition_id
   WHERE (m.home_team_id = '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid
       OR m.away_team_id = '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid)
     AND (
       (c.name = 'Belgian Pro League' AND (m.kickoff_at AT TIME ZONE 'UTC')::date < '2007-07-01')
       OR m.id IN (
         '01a1ea19-334f-753f-a94b-be40b3d93f36'::uuid, -- 2004-09-12 Mouscron–Beveren 1:0
         '01a1ea19-5002-7047-acb9-6c31112b995c'::uuid, -- 2005-12-10 Mouscron–Beveren 1:3
         '01a1ea19-50af-7335-8a0a-f428dc9038d5'::uuid, -- 2006-04-22 Beveren–Beerschot VAC 0:0
         '01a1ea19-602c-778e-a37d-1a0749847f32'::uuid, -- 2006-12-16 Beveren–Sint-Truiden 1:2
         '01a1ea19-605d-7360-b51f-a91c649d2d3a'::uuid  -- 2007-02-10 Mouscron–Beveren 4:2
       )
     )
)
SELECT m.id AS match_id,
       m.home_team_id AS old_home_team_id,
       m.away_team_id AS old_away_team_id,
       m.competition_id AS old_competition_id,
       m.season_id AS old_season_id,
       CASE WHEN m.home_team_id = '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid
            THEN '01a24b4b-268d-7087-92d3-3fc90d684fb1'::uuid ELSE m.home_team_id END AS new_home_team_id,
       CASE WHEN m.away_team_id = '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid
            THEN '01a24b4b-268d-7087-92d3-3fc90d684fb1'::uuid ELSE m.away_team_id END AS new_away_team_id,
       '01a1e9e3-cb52-7741-87d3-03e3ae59dc57'::uuid AS new_competition_id,
       CASE
         WHEN (m.kickoff_at AT TIME ZONE 'UTC')::date < '2005-07-01'
           THEN '01a1ea19-32af-76d6-827e-12c1eb0a1d7c'::uuid -- Pro League 2004/05
         WHEN (m.kickoff_at AT TIME ZONE 'UTC')::date < '2006-07-01'
           THEN '01a1ea19-4ec7-7192-9ad3-0833f145d804'::uuid -- Pro League 2005/06
         ELSE '01a1ea19-5ee2-74f0-9573-940af4ab5403'::uuid    -- Pro League 2006/07
       END AS new_season_id,
       (m.competition_id <> '01a1e9e3-cb52-7741-87d3-03e3ae59dc57'::uuid) AS competition_changes,
       to_jsonb(m) AS old_row
  FROM core.match m
  JOIN scope s ON s.id = m.id;

\echo '== 1) Átkötendő sorok száma (várható: 326, ebből 5 versenyváltás) =='
SELECT count(*) AS osszes,
       count(*) FILTER (WHERE competition_changes) AS versenyvaltas,
       min((kickoff_at AT TIME ZONE 'UTC'))::date AS elso,
       max((kickoff_at AT TIME ZONE 'UTC'))::date AS utolso
  FROM core.match m JOIN relink_target t ON t.match_id = m.id;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM relink_target;
  IF n <> 326 THEN
    RAISE EXCEPTION 'előfeltétel: 326 sor helyett % található', n;
  END IF;
  IF (SELECT count(*) FROM relink_target WHERE competition_changes) <> 5 THEN
    RAISE EXCEPTION 'előfeltétel: 5 versenyváltás helyett más érték';
  END IF;
END $$;

\if :apply
WITH upd AS (
  UPDATE core.match m
     SET home_team_id = t.new_home_team_id,
         away_team_id = t.new_away_team_id,
         competition_id = t.new_competition_id,
         season_id = t.new_season_id,
         updated_at = now()
    FROM relink_target t
   WHERE m.id = t.match_id
  RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', u.id,
       jsonb_build_object(
         'policy', 'beveren-ksk-split-2026-12-23',
         'reason', CASE WHEN t.competition_changes
                        THEN 'footballdata Belgian Pro League megfigyelésű Challenger sor a történelmi KSK Beveren Pro League meccse; csapat, verseny és szezon helyesbítése'
                        ELSE 'footballdata/v1t-4735 beverage-sor 1995–2007 között a történelmi KSK Beveren (stamnummer 2300) Pro League meccse; a jelenlegi Beveren 2010-től azonos klub'
                   END,
         'evidence', 'footballdata normalized_payload competition=Belgian Pro League; v1-import v1t-4612=KSK Beveren, v1t-4735=Beveren; 34 azonos napú v1t-4612 date_only pár; Wikipedia/RSSSF KSK Beveren stamnummer 2300',
         'old_home_team_id', t.old_home_team_id,
         'new_home_team_id', t.new_home_team_id,
         'old_away_team_id', t.old_away_team_id,
         'new_away_team_id', t.new_away_team_id,
         'old_competition_id', t.old_competition_id,
         'new_competition_id', t.new_competition_id,
         'old_season_id', t.old_season_id,
         'new_season_id', t.new_season_id,
         'old_row', t.old_row),
       now()
  FROM relink_target t JOIN upd u ON u.id = t.match_id;
\else
\echo 'DRY-RUN: nincs írás, ROLLBACK';
\endif

-- 2) A 2 mellékcsatolt fd Pro League megfigyelés áthelyezése a KSK Pro League sorokra
CREATE TEMP TABLE provenance_move ON COMMIT DROP AS
SELECT '01a1ea19-33f7-7424-a317-c6523dd6a287'::uuid AS from_match_id,
       '01a24b5b-37c6-715d-a9d7-99c78ddaf6b9'::uuid AS to_match_id,
       '01a1ea19-311a-74a4-9216-21c851e1b642'::uuid AS observation_id,
       '2005-02-05'::text AS note_day
UNION ALL
SELECT '01a1ea19-5034-74ad-ab1c-5d4aabfe406c'::uuid,
       '01a24b5b-b262-76a6-81c8-fcafec71840e'::uuid,
       '01a1ea19-4d22-767a-a2a8-89212e3be5ef'::uuid,
       '2006-02-04'::text;

\echo '== 2) Mellékcsatolt fd megfigyelések (várható: 10 provenance sor) =='
SELECT mv.note_day, mv.from_match_id, mv.to_match_id, mv.observation_id, count(p.*) AS prov_rows
  FROM provenance_move mv
  JOIN fact.provenance p ON p.subject_kind = 'match'
   AND p.subject_id = mv.from_match_id AND p.observation_id = mv.observation_id
 GROUP BY 1,2,3,4 ORDER BY 1;

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n
    FROM provenance_move mv
    JOIN fact.provenance p ON p.subject_kind = 'match'
     AND p.subject_id = mv.from_match_id AND p.observation_id = mv.observation_id;
  IF n <> 10 THEN
    RAISE EXCEPTION 'előfeltétel: 10 fd provenance sor helyett % található', n;
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'provenance_subject_relink', 'match', mv.from_match_id,
       jsonb_build_object(
         'policy', 'beveren-ksk-split-2026-12-23',
         'reason', 'A footballdata Belgian Pro League megfigyelés a KSK Pro League meccsé, nem a Red Star Waasland Challenger soré',
         'from_match_id', mv.from_match_id,
         'to_match_id', mv.to_match_id,
         'observation_id', mv.observation_id,
         'old_rows', coalesce((
           SELECT jsonb_agg(to_jsonb(p) ORDER BY p.field_key)
             FROM fact.provenance p
            WHERE p.subject_kind = 'match'
              AND p.subject_id = mv.from_match_id
              AND p.observation_id = mv.observation_id
         ), '[]'::jsonb)),
       now()
  FROM provenance_move mv;

UPDATE fact.provenance p
   SET subject_id = mv.to_match_id
  FROM provenance_move mv
 WHERE p.subject_kind = 'match'
   AND p.subject_id = mv.from_match_id
   AND p.observation_id = mv.observation_id;
\else
\echo 'DRY-RUN: nincs írás';
\endif

-- 3) 2005-01-15 Club Brugge–Beveren 0:1 -> 3:1, és a v1 Challenger 0:1 obs leválasztása
\echo '== 3) 2005-01-15 szennyezett sor (várható: 5 provenance sor 0:1 obs-on) =='
SELECT count(*) AS chimeric_prov_rows
  FROM fact.provenance
 WHERE subject_kind = 'match'
   AND subject_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid
   AND observation_id = '01a25ac1-0818-70b7-9893-27ccc8888162'::uuid;

DO $$
BEGIN
  IF (SELECT count(*) FROM fact.provenance
       WHERE subject_kind = 'match'
         AND subject_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid
         AND observation_id = '01a25ac1-0818-70b7-9893-27ccc8888162'::uuid) <> 5 THEN
    RAISE EXCEPTION 'előfeltétel: a 2005-01-15-i 0:1 obs nem 5 provenance sorral szerepel';
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_result_fix', 'match', r.match_id,
       jsonb_build_object(
         'policy', 'beveren-ksk-split-2026-12-23',
         'reason', 'A 0:1 a v1 Excelsior Virton–Beveren Challenger megfigyelésből szivárgott; fd (club-brugge/beveren 3:1) és v1 Pro League (v1t-1361/v1t-4612 3:1) szerint 3:1',
         'evidence_observation_ids', jsonb_build_array(
           '01a1ea19-30d1-7273-8f3f-d845fe218a49',
           '01a24b4e-d431-7625-9163-0daf65b70830'),
         'old_row', to_jsonb(r)),
       now()
  FROM core.match_result r
 WHERE r.match_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid;

UPDATE core.match_result
   SET home_ft = 3, away_ft = 1, decided_by = 'ft'
 WHERE match_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid;

-- Új kanonikus sor a leválasztott 0:1 Challenger meccsnek
INSERT INTO core.match (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                        kickoff_at, competition_timezone, status, kickoff_precision,
                        duplicate_placeholder, created_at, updated_at)
VALUES ('138b054b-20eb-4181-8381-438ffb2589eb'::uuid,
        '01a1f9ee-2f3d-7417-959a-45eedd700c7e'::uuid, -- Challenger Pro League
        '01a24be4-fa5e-7649-86b2-fc4413d733c3'::uuid, -- 2004/05
        NULL,
        '01a254fa-9a38-739e-992a-224b3613a57b'::uuid, -- Excelsior Virton
        '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid, -- Beveren (Red Star)
        '2005-01-15 12:00:00+00'::timestamptz, 'UTC', 'finished', 'date_only', false, now(), now());

INSERT INTO core.match_result (match_id, home_ft, away_ft, validity, decided_by)
VALUES ('138b054b-20eb-4181-8381-438ffb2589eb'::uuid, 0, 1, 'valid', 'ft');

INSERT INTO ops.publish_gate (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
VALUES (gen_random_uuid(), '138b054b-20eb-4181-8381-438ffb2589eb'::uuid,
        '2005-01-15', 'verified_publish', 'verification-1.4', '[]'::jsonb, now());

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_split_create', 'match',
       '138b054b-20eb-4181-8381-438ffb2589eb'::uuid,
       jsonb_build_object(
         'policy', 'beveren-ksk-split-2026-12-23',
         'reason', 'A 2005-01-15-i Club Brugge–Beveren Pro League sorról leválasztott v1 Challenger 0:1 megfigyelés (v1t-11081/v1t-4735) külön kanonikus sor',
         'source_match_id', '01a1ea19-33da-747b-b639-6255079b7bb2',
         'observation_id', '01a25ac1-0818-70b7-9893-27ccc8888162',
         'new_row', to_jsonb(m)),
       now()
  FROM core.match m WHERE m.id = '138b054b-20eb-4181-8381-438ffb2589eb'::uuid;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'provenance_subject_relink', 'match',
       '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid,
       jsonb_build_object(
         'policy', 'beveren-ksk-split-2026-12-23',
         'reason', 'v1 Challenger 0:1 megfigyelés leválasztása a Club Brugge–Beveren Pro League sorról az új Excelsior Virton–Beveren Challenger sorra',
         'from_match_id', '01a1ea19-33da-747b-b639-6255079b7bb2',
         'to_match_id', '138b054b-20eb-4181-8381-438ffb2589eb',
         'observation_id', '01a25ac1-0818-70b7-9893-27ccc8888162',
         'old_rows', (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.field_key)
                        FROM fact.provenance p
                       WHERE p.subject_kind = 'match'
                         AND p.subject_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid
                         AND p.observation_id = '01a25ac1-0818-70b7-9893-27ccc8888162'::uuid)),
       now();

UPDATE fact.provenance p
   SET subject_id = '138b054b-20eb-4181-8381-438ffb2589eb'::uuid
 WHERE p.subject_kind = 'match'
   AND p.subject_id = '01a1ea19-33da-747b-b639-6255079b7bb2'::uuid
   AND p.observation_id = '01a25ac1-0818-70b7-9893-27ccc8888162'::uuid;
\else
\echo 'DRY-RUN: nincs írás';
\endif

-- 4) v1t-4735 -> Beveren manual_review ref
\echo '== 4) v1t-4735 ref pótlása =='
\if :apply
INSERT INTO identity.source_entity_ref
       (id, source_id, entity_kind, source_entity_id, entity_id, method,
        confidence, status, reviewed_by, evidence_observation_id)
SELECT gen_random_uuid(), s.id, 'team', 'v1t-4735',
       '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f'::uuid,
       'manual_review', 1.000, 'active', 'cli:beveren-ksk-split-2026-12-23',
       '01a25ac1-0841-7245-b1e4-ee4062cf54b4'::uuid
  FROM ops.source s WHERE s.code = 'v1-import';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_link', 'source_entity_ref', r.id,
       jsonb_build_object(
         'policy', 'beveren-ksk-split-2026-12-23',
         'reason', 'A v1t-4735 (Beveren, 2004–2010 Red Star Waasland) korábban nem szerepelt source_entity_ref-ben; a Beveren entitásra mutató manual_review ref biztosítja a determinisztikus feloldást',
         'source_entity_id', 'v1t-4735',
         'entity_id', '01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f',
         'entity', 'Beveren',
         'evidence_observation_id', '01a25ac1-0841-7245-b1e4-ee4062cf54b4'),
       now()
  FROM identity.source_entity_ref r
  JOIN ops.source s ON s.id = r.source_id
 WHERE s.code = 'v1-import' AND r.entity_kind = 'team' AND r.source_entity_id = 'v1t-4735';
\else
\echo 'DRY-RUN: nincs írás';
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT he.canonical_name AS home, ae.canonical_name AS away, c.name AS competition, count(*) AS n
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
  JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE (m.home_team_id IN ('01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f','01a24b4b-268d-7087-92d3-3fc90d684fb1')
     OR m.away_team_id IN ('01a1e9e6-e7d9-7594-ad61-0c6e6db9e46f','01a24b4b-268d-7087-92d3-3fc90d684fb1'))
   AND (m.kickoff_at AT TIME ZONE 'UTC')::date < '2007-07-01'
   AND he.canonical_name = ae.canonical_name
 GROUP BY 1,2,3;

SELECT m.id, mr.home_ft, mr.away_ft, c.name AS competition, he.canonical_name AS home, ae.canonical_name AS away
  FROM core.match m
  JOIN core.match_result mr ON mr.match_id = m.id
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
  JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
 WHERE m.id IN ('01a1ea19-33da-747b-b639-6255079b7bb2','138b054b-20eb-4181-8381-438ffb2589eb');

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
