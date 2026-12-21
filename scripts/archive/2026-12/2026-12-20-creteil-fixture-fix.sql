-- 2026-12-20 — Créteil-Lusitanos körüli téves forrás-refek és összevont sorok javítása.
-- Policy: creteil-fixture-fix-2026-12-20
--
-- HÁTTÉR
--   A 2026-11-21-i hibás S26e merge a „Thionville Lusitanos" entitást a
--   Créteil-Lusitanos entitásba olvasztotta, és reviewed „Thionville Lusitanos"
--   alias(oka)t tett Créteile. Emellett a research fixture_seed refek
--   livescore:195896 (valójában Thionville Lusitanos) és livescore:3280
--   (valójában St Maur Lusitanos) is Créteilre mutattak. Emiatt a következő
--   valódi meccsek csapatai Créteilre oldódtak:
--     * 11-15 Tefana–Thionville (Coupe de France) 0-4
--     * 11-21 Dieppe–St Maur Lusitanos 0-0
--     * 12-05 Thionville Lusitanos–Quevilly 1-0 (v1+LiveScore)
--     * 12-05 St Maur Lusitanos–FC Montlouis 1-0
--     * 12-12 Villefranche–Thionville Lusitanos 3-1 (v1+LiveScore), amelybe
--       tévesen beolvadt a 12-12 13:30-i Chantilly US–St Maur Lusitanos 0-0
--       megfigyelés (livescore:1844663) is; ezért külön kanonikus sort kap.
--   A 12-12-i sor core.match_result-ja 0-0 volt, holott a kiválasztott
--   forrás (livescore:1817162) 3-1-et mond; a javítás 3-1-re állítja.
--
-- HATÓKÖR
--   * 2 hibás reviewed alias eltávolítása Créteiről, a korábbi téves
--     entity.merged_into_id visszaállítása NULL-ra (utána CLI merge-team
--     Thionville Lusitanos -> Thionville);
--   * 2 meglévő research team-ref átkötése (195896->Thionville, 3280->St Maur),
--     2 új v1-import team-ref (v1t-22004->Thionville, v1t-10629->Villefranche);
--   * 5 meccs csapat-oldalának javítása + 1 match_result javítás;
--   * 1 új match (Chantilly US–St Maur Lusitanos 0-0, 2026-12-12 13:30 UTC),
--     95 provenance sor átmozgatása (livescore:1844663), 1 publish_gate sor;
--   * ops.audit_event sorok old_row másolattal.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
--   majd: footballctl identity merge-team --from 01a1fb4c-eb7c-75d9-8be0-5bb218fc3e88
--         --to 01a1fc05-6c9b-72b9-84fe-3d04dcb87121 --via-alias ... --apply
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-creteil-fixture-fix.sql
--   (a CLI merge után előbb a merge visszabontása az ops.entity_merge_archive-ból).

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE old_alias ON COMMIT DROP AS
SELECT a.* FROM identity.alias a
 WHERE a.entity_id = '01a1e9e6-e83e-7098-aa54-a772724ebe7a'::uuid
   AND a.alias = 'Thionville Lusitanos';

CREATE TEMP TABLE ref_move (source_entity_id text PRIMARY KEY, old_entity_id uuid, new_entity_id uuid, note text) ON COMMIT DROP;
INSERT INTO ref_move VALUES
 ('livescore:195896','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1fc05-6c9b-72b9-84fe-3d04dcb87121','livescore:195896 nyers neve Thionville Lusitanos, nem Creteil-Lusitanos'),
 ('livescore:3280','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1fa06-47b1-7181-8201-cae07907e53f','livescore:3280 nyers neve St Maur Lusitanos, nem Creteil-Lusitanos');

CREATE TEMP TABLE new_ref (source_entity_id text PRIMARY KEY, entity_id uuid, evidence_observation_id uuid, note text) ON COMMIT DROP;
INSERT INTO new_ref VALUES
 ('v1t-22004','01a1fc05-6c9b-72b9-84fe-3d04dcb87121','01a2466a-4fa2-750b-a99a-869ca1456fb0','v1-import csapatnev Thionville Lusitanos -> Thionville'),
 ('v1t-10629','01a1fa06-4649-7029-8b2d-e70f3415b06a','01a24bab-f003-771e-8379-2de8289f232a','v1-import csapatnev Villefranche -> Villefranche Beaujolais');

CREATE TEMP TABLE relink (match_id uuid PRIMARY KEY, old_home uuid, old_away uuid, new_home uuid, new_away uuid, note text) ON COMMIT DROP;
INSERT INTO relink VALUES
 ('01a1fb4c-f143-7708-a79f-75fab0a969c9','01a1fb4c-eb55-76ed-972a-959e73c4146e','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1fb4c-eb55-76ed-972a-959e73c4146e','01a1fc05-6c9b-72b9-84fe-3d04dcb87121','2026-11-15 Coupe de France Tefana–Thionville 0-4: a Creteilre oldott idegen csapat Thionville'),
 ('01a1fa06-4828-777f-a60d-cf50b57f1f51','01a1fa06-4825-712c-a2f8-c906b285f8e5','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1fa06-4825-712c-a2f8-c906b285f8e5','01a1fa06-47b1-7181-8201-cae07907e53f','2026-11-21 Dieppe–St Maur Lusitanos 0-0: a Creteilre oldott idegen csapat St Maur Lusitanos'),
 ('01a244e7-c9e2-71b0-9fe5-d4eb98f614e3','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1fa06-4666-7025-8d96-2031dd8f12d0','01a1fc05-6c9b-72b9-84fe-3d04dcb87121','01a1fa06-4666-7025-8d96-2031dd8f12d0','2026-12-05 Thionville Lusitanos–Quevilly 1-0 (v1t-22004+livescore:195896): a hazai csapat Thionville'),
 ('01a244e7-ca75-71c6-847c-3e134550cfdd','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1f9ee-3681-7726-8c90-b532da87ebcc','01a1fa06-47b1-7181-8201-cae07907e53f','01a1f9ee-3681-7726-8c90-b532da87ebcc','2026-12-05 St Maur Lusitanos–FC Montlouis 1-0: a hazai csapat St Maur Lusitanos'),
 ('01a268f5-5729-7693-9d75-6080eb06eaf4','01a1fa06-4649-7029-8b2d-e70f3415b06a','01a1e9e6-e83e-7098-aa54-a772724ebe7a','01a1fa06-4649-7029-8b2d-e70f3415b06a','01a1fc05-6c9b-72b9-84fe-3d04dcb87121','2026-12-12 Villefranche Beaujolais–Thionville Lusitanos 3-1 (v1t-22004+livescore:1817162): az idegen csapat Thionville');

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM old_alias; IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: 2 hibas Thionville alias helyett %', n; END IF;
  SELECT count(*) INTO n FROM core.entity e JOIN ref_move r ON e.id=r.old_entity_id WHERE e.merged_into_id IS NULL;
  IF (SELECT merged_into_id FROM core.entity WHERE id='01a1fb4c-eb7c-75d9-8be0-5bb218fc3e88') IS DISTINCT FROM '01a1e9e6-e83e-7098-aa54-a772724ebe7a'::uuid THEN
    RAISE EXCEPTION 'elofeltetel: Thionville Lusitanos merged_into_id nem Creteil';
  END IF;
  SELECT count(*) INTO n FROM identity.source_entity_ref x JOIN ref_move r ON x.source_entity_id=r.source_entity_id AND x.entity_id=r.old_entity_id
   WHERE x.entity_kind='team' AND x.source_id=(SELECT id FROM ops.source WHERE code='research');
  IF n <> 2 THEN RAISE EXCEPTION 'elofeltetel: 2 hibas research ref helyett %', n; END IF;
  SELECT count(*) INTO n FROM identity.source_entity_ref x WHERE x.entity_kind='team' AND x.source_entity_id IN ('v1t-22004','v1t-10629');
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: v1t-22004/v1t-10629 ref mar letezik'; END IF;
  SELECT count(*) INTO n FROM relink r JOIN core.match m ON m.id=r.match_id WHERE m.home_team_id=r.old_home AND m.away_team_id=r.old_away;
  IF n <> 5 THEN RAISE EXCEPTION 'elofeltetel: 5 relink cel helyett %', n; END IF;
  IF (SELECT count(*) FROM fact.provenance p JOIN stage.observation o ON o.id=p.observation_id JOIN ops.source s ON s.id=o.source_id
       WHERE p.subject_kind='match' AND p.subject_id='01a268f5-5729-7693-9d75-6080eb06eaf4'
         AND s.code='research' AND o.source_record_key='livescore:1844663') <> 95 THEN
    RAISE EXCEPTION 'elofeltetel: Chantilly provenance sorok szama nem 95';
  END IF;
  IF EXISTS (SELECT 1 FROM core.match WHERE id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid) THEN RAISE EXCEPTION 'elofeltetel: uj match id mar letezik'; END IF;
END $$;

\if :apply
-- 1) hibas aliasok es merged_into_id tisztitas
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_alias_remove', 'entity', '01a1e9e6-e83e-7098-aa54-a772724ebe7a',
       jsonb_build_object('policy','creteil-fixture-fix-2026-12-20','note','hibas 2026-11-21-i Thionville Lusitanos -> Creteil alias(ok) eltavolitasa','old_rows',(SELECT jsonb_agg(to_jsonb(x)) FROM old_alias x)), now();
DELETE FROM identity.alias a USING old_alias o WHERE a.id=o.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'entity_unmerge_cleanup', 'entity', '01a1fb4c-eb7c-75d9-8be0-5bb218fc3e88',
       jsonb_build_object('policy','creteil-fixture-fix-2026-12-20','note','a 2026-11-21-i teves Thionville Lusitanos -> Creteil merge visszaallitasa NULL-ra, hogy a helyes Thionville entitasba merge-ollenessen','old_row',to_jsonb(e)), now()
  FROM core.entity e WHERE e.id='01a1fb4c-eb7c-75d9-8be0-5bb218fc3e88';
UPDATE core.entity SET merged_into_id = NULL WHERE id='01a1fb4c-eb7c-75d9-8be0-5bb218fc3e88';

-- 2) refek
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_move', 'source_entity_ref', x.id,
       jsonb_build_object('policy','creteil-fixture-fix-2026-12-20','source_entity_id',r.source_entity_id,'old_entity_id',r.old_entity_id,'new_entity_id',r.new_entity_id,'note',r.note,'old_row',to_jsonb(x)), now()
  FROM identity.source_entity_ref x JOIN ref_move r ON r.source_entity_id=x.source_entity_id AND r.old_entity_id=x.entity_id
 WHERE x.entity_kind='team' AND x.source_id=(SELECT id FROM ops.source WHERE code='research');
UPDATE identity.source_entity_ref x SET entity_id=r.new_entity_id
  FROM ref_move r WHERE x.entity_kind='team' AND x.source_id=(SELECT id FROM ops.source WHERE code='research')
   AND x.source_entity_id=r.source_entity_id AND x.entity_id=r.old_entity_id;

INSERT INTO identity.source_entity_ref
 (id, source_id, entity_kind, source_entity_id, entity_id, method, confidence, status, reviewed_by, evidence_observation_id, created_at)
SELECT gen_random_uuid(), (SELECT id FROM ops.source WHERE code='v1-import'), 'team', nr.source_entity_id, nr.entity_id,
       'manual_review', 1.0, 'active', 'cli:2026-12-20-creteil', nr.evidence_observation_id, now()
  FROM new_ref nr;
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_link', 'source_entity_ref', x.id,
       jsonb_build_object('policy','creteil-fixture-fix-2026-12-20','source_entity_id',x.source_entity_id,'entity_id',x.entity_id,'note',nr.note), now()
  FROM identity.source_entity_ref x JOIN new_ref nr ON nr.source_entity_id=x.source_entity_id
 WHERE x.reviewed_by='cli:2026-12-20-creteil';

-- 3) meccs relinkek
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', r.match_id,
       jsonb_build_object('policy','creteil-fixture-fix-2026-12-20','note',r.note,
                          'old_home_team_id',r.old_home,'old_away_team_id',r.old_away,
                          'new_home_team_id',r.new_home,'new_away_team_id',r.new_away,
                          'old_row',to_jsonb(m)), now()
  FROM relink r JOIN core.match m ON m.id=r.match_id;
UPDATE core.match m SET home_team_id=r.new_home, away_team_id=r.new_away, updated_at=now()
  FROM relink r WHERE m.id=r.match_id;

-- 4) Villefranche–Thionville eredmeny 3-1 (a kivalasztott livescore:1817162 szerint)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_result_fix', 'match', '01a268f5-5729-7693-9d75-6080eb06eaf4',
       jsonb_build_object('policy','creteil-fixture-fix-2026-12-20','note','Villefranche–Thionville 3-1 a kivalasztott livescore:1817162 szerint; a korabbi 0-0 elavult volt',
                          'old_row',to_jsonb(r)), now()
  FROM core.match_result r WHERE r.match_id='01a268f5-5729-7693-9d75-6080eb06eaf4';
UPDATE core.match_result
   SET home_ft=3, away_ft=1, home_ht=2, away_ht=0
 WHERE match_id='01a268f5-5729-7693-9d75-6080eb06eaf4';

-- 5) Chantilly US–St Maur Lusitanos 0-0 kulon kanonikus sor
INSERT INTO core.match (id, competition_id, season_id, round_label, home_team_id, away_team_id,
                        kickoff_at, competition_timezone, status, created_at, updated_at,
                        kickoff_precision, duplicate_placeholder)
SELECT '138b054b-20eb-4181-8381-438ffb2589d9'::uuid, m.competition_id, m.season_id, NULL,
       '01a1fa06-471c-75ca-93e0-561eec59f258'::uuid, '01a1fa06-47b1-7181-8201-cae07907e53f'::uuid,
       '2026-12-12 13:30:00+00'::timestamptz, m.competition_timezone, 'finished', now(), now(),
       'exact', false
  FROM core.match m WHERE m.id='01a268f5-5729-7693-9d75-6080eb06eaf4';

INSERT INTO core.match_result (match_id, home_ft, away_ft, home_ht, away_ht, validity)
VALUES ('138b054b-20eb-4181-8381-438ffb2589d9'::uuid, 0, 0, 0, 0, 'valid');

INSERT INTO ops.publish_gate (id, match_id, publish_date, state, rule_set_version, blockers, evaluated_at)
SELECT gen_random_uuid(), '138b054b-20eb-4181-8381-438ffb2589d9'::uuid, g.publish_date, 'provisional_publish', g.rule_set_version, '[]'::jsonb, now()
  FROM ops.publish_gate g WHERE g.match_id='01a268f5-5729-7693-9d75-6080eb06eaf4';

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
VALUES (gen_random_uuid(), 'cli', 'match_split_create', 'match', '138b054b-20eb-4181-8381-438ffb2589d9'::uuid,
        jsonb_build_object('policy','creteil-fixture-fix-2026-12-20',
                           'note','2026-12-12 13:30 Chantilly US–St Maur Lusitanos 0-0 (livescore:1844663) leválasztása a Villefranche–Thionville sorból',
                           'old_match_id','01a268f5-5729-7693-9d75-6080eb06eaf4',
                           'home_team_id','01a1fa06-471c-75ca-93e0-561eec59f258',
                           'away_team_id','01a1fa06-47b1-7181-8201-cae07907e53f',
                           'source_record_key','livescore:1844663'), now());

UPDATE fact.provenance p
   SET subject_id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid
 WHERE p.subject_kind='match' AND p.subject_id='01a268f5-5729-7693-9d75-6080eb06eaf4'
   AND p.observation_id IN (
     SELECT o.id FROM stage.observation o JOIN ops.source s ON s.id=o.source_id
      WHERE s.code='research' AND o.source_record_key='livescore:1844663');

UPDATE fact.provenance p
   SET is_selected = true
 WHERE p.subject_kind='match' AND p.subject_id='138b054b-20eb-4181-8381-438ffb2589d9'::uuid
   AND p.observation_id = (
     SELECT o.id FROM stage.observation o JOIN ops.source s ON s.id=o.source_id
      WHERE s.code='research' AND o.source_record_key='livescore:1844663' AND o.aspect='match_core'
      ORDER BY o.observed_at DESC LIMIT 1);
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)'
\endif
COMMIT;
