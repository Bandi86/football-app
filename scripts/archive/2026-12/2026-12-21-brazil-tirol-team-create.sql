-- 2026-12-21 — Brazil Copa do Brasil: a brazil Tirol (Centro de Formação de
-- Atletas Tirol) saját BR csapatentitást kap; az América Mineiro elleni meccs
-- átkötése a tévesen használt osztrák „Tirol U18” entitásról.
-- Policy: brazil-tirol-team-create-2026-12-21
--
-- HÁTTÉR
--   A Wikipédia 2026 Copa do Brasil oldala a 2026-03-04-i második fordulóban
--   „América Mineiro 1–1 Tirol” meccset ír le (Tirol = Centro de Formação de
--   Atletas Tirol, brazil klub, Ceará). A v1-import ezt a meccset az osztrák
--   Jugendliga U18 „Tirol U18” entitásra kötötte (v1t-20802), aminek 36 másik
--   meccs jogosan osztrák U18. Ezért NEM az entitást javítjuk át, hanem egy
--   új, BR/male/senior entitást hozunk létre, és csak az egy Copa-meccset
--   kötjük át. A v1 source-ref változatlan marad a 36 jugendligás sor miatt.
--
-- HATÓKÖR
--   * 1 core.entity + 1 core.team + 1 identity.alias (Tirol, BR);
--   * 1 core.match.away_team_id átkötés (01a2501f-9035-...);
--   * 3 ops.audit_event (team_entity_create, identity_alias_add,
--     match_team_relink; az utóbbi old_row JSONB-vel).
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-21-brazil-tirol-team-create.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

\echo '== ERINTETT MECCS =='
SELECT m.id, m.kickoff_at, c.name AS competition, h.name || ' - ' || a.name AS fixture,
       r.home_ft || '-' || r.away_ft AS result, m.updated_at
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.match_result r ON r.match_id = m.id
 WHERE m.id = '01a2501f-9035-7364-9114-110be1441f26';

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM core.team t JOIN core.country c ON c.id=t.country_id
   WHERE t.name = 'Tirol' AND c.code = 'BR';
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: mar letezik BR Tirol csapat'; END IF;
  SELECT count(*) INTO n FROM core.entity e WHERE e.id = '52c87aea-18ad-4a3d-8f4d-9a33df7ad003';
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: uj entity id mar foglalt'; END IF;
  SELECT count(*) INTO n FROM core.team t WHERE t.id = 'ba1de6d8-8f8e-479a-8b71-7446a35224ef';
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: uj team id mar foglalt'; END IF;
  SELECT count(*) INTO n FROM identity.alias a WHERE a.id = 'be832bc0-7752-4ebd-9ab2-bd4c0e23cb14';
  IF n <> 0 THEN RAISE EXCEPTION 'elofeltetel: uj alias id mar foglalt'; END IF;
  SELECT count(*) INTO n FROM core.match m
   WHERE m.id = '01a2501f-9035-7364-9114-110be1441f26'
     AND m.away_team_id = '01a2501b-5c45-757b-9886-1081f2efb37d'
     AND m.home_team_id = '01a212b2-f34a-7660-9c5d-3c7cbdf6ed6e';
  IF n <> 1 THEN RAISE EXCEPTION 'elofeltetel: a meccs nem a vart regi csapattal szerepel'; END IF;
END $$;

\if :apply
INSERT INTO core.entity (id, kind, canonical_name, country_id)
VALUES ('52c87aea-18ad-4a3d-8f4d-9a33df7ad003', 'team', 'Tirol',
        (SELECT id FROM core.country WHERE code='BR'));

INSERT INTO core.team (id, entity_id, country_id, name, gender, age_group, branch, active)
VALUES ('ba1de6d8-8f8e-479a-8b71-7446a35224ef',
        '52c87aea-18ad-4a3d-8f4d-9a33df7ad003',
        (SELECT id FROM core.country WHERE code='BR'), 'Tirol',
        'male', 'senior', 'senior', true);

INSERT INTO identity.alias
  (id, entity_id, alias, lang, country_code, gender, age_group, branch,
   status, method, reviewed_by, reviewed_at)
VALUES ('be832bc0-7752-4ebd-9ab2-bd4c0e23cb14',
        '52c87aea-18ad-4a3d-8f4d-9a33df7ad003', 'Tirol', 'pt', 'BR',
        'male', 'senior', 'senior', 'reviewed', 'manual_review',
        'cli:brazil-tirol-team-create-2026-12-21', now());

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'team_entity_create', 'team',
       'ba1de6d8-8f8e-479a-8b71-7446a35224ef',
       jsonb_build_object('policy','brazil-tirol-team-create-2026-12-21',
         'reason','Brazil Centro de Formacao de Atletas Tirol, wrongly mapped to Austrian Tirol U18',
         'name','Tirol','country','BR','gender','male','branch','senior'), now();

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
VALUES (gen_random_uuid(), 'cli', 'identity_alias_add', 'alias',
        'be832bc0-7752-4ebd-9ab2-bd4c0e23cb14',
        jsonb_build_object('policy','brazil-tirol-team-create-2026-12-21',
          'alias','Tirol','country_code','BR','status','reviewed'), now());

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_team_relink', 'match', m.id,
       jsonb_build_object('policy','brazil-tirol-team-create-2026-12-21',
         'side','away',
         'old_team_id',m.away_team_id,
         'new_team_id','ba1de6d8-8f8e-479a-8b71-7446a35224ef',
         'old_row',to_jsonb(m),
         'evidence','https://en.wikipedia.org/wiki/2026_Copa_do_Brasil (4 March 2026, America Mineiro 1-1 Tirol)'),
       now()
  FROM core.match m WHERE m.id = '01a2501f-9035-7364-9114-110be1441f26';

UPDATE core.match
   SET away_team_id = 'ba1de6d8-8f8e-479a-8b71-7446a35224ef', updated_at = now()
 WHERE id = '01a2501f-9035-7364-9114-110be1441f26';
\echo 'apply kesz'
\else
\echo 'dry-run: ellenorzesek lefutottak, iras nem tortent (add -v apply=true)';
\endif
COMMIT;
