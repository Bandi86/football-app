-- 2026-12-01 — LaLiga 2-ra sorolt külföldi párok átkategorizálása (52 sor).
--
-- PROBLÉMA
-- A `v1-import` forrás 64 olyan `finished` meccset írt a LaLiga 2 (ES) 2026/27
-- szezonba, amelyben legalább az egyik csapat nem spanyol. A payload maga is
-- `{"name":"La Liga 2","country_code":"ES","tier":1}` címkét hordoz, tehát a
-- hibás besorolás a forrásban keletkezett, nem a betöltőben.
--
-- A 64 sorból 12 chilei pár (CL ↔ ES/Linares) tartozik a chilei másodosztályba;
-- ezek NEM részei ennek a scriptnek (külön szelet).
--
-- A maradék 52 sor országkombinációi (mért, 2026-12-01):
--     AR↔UY  32   |   UY↔PT  17   |   AR↔PT  3
-- Mindhárom csoportban szerepel uruguayi csapat, illetve a három „külföldi”
-- identitás (Colón AR, Huracán Ingeniero White AR, Oriental Lisboa PT) a korábbi
-- read-only vizsgálat szerint rosszul feloldott uruguayi klub (Colón UY,
-- Huracán FC UY, Oriental UY). Ezért a helyes verseny mind az 52 sorra a
-- **Segunda División (UY) 2026/27** — nem kétfelé bontás.
--
-- ELTÉRÉS A KÉRÉSTŐL (jóváhagyandó)
-- A kérés „UY → Segunda División, AR → Primera Nacional” bontást kért. A mért
-- adat ezt nem támasztja alá: nincs egyetlen UY–UY vagy AR–AR pár sem, mind a
-- 52 sor határon átnyúló, és a 3 AR–PT sorban sincs uruguayi csapat — viszont
-- mindhárom érintett identitás uruguayi. Az AR címkével szereplő Primera
-- Nacional-ba sorolás 35 sort tenne argentin ligába uruguayi csapatokkal.
-- Ezért a script az egységes Segunda División (UY) leképezést tartalmazza.
--
-- HATÓKÖR
--   core.match.competition_id, core.match.season_id, core.match.updated_at
-- Nem nyúl: kickoff_at, kickoff_precision, status, competition_timezone,
-- core.match_result, fact.*, ops.publish_gate. A `competition_timezone`
-- szándékosan marad (UTC): a cél-verseny saját sorai 'Europe/Budapest'
-- értéket hordoznak, ami önálló adatminőségi hiba — nem ebben a szeletben.
--
-- IDEMPOTENCIA
-- Minden írás a „még a LaLiga 2 2026/27 szezonban van” állapotra illeszkedik,
-- ezért ismételt futás 0 sort ír. A cél natural key (competition_id, season_id,
-- round_label, home_team_id, away_team_id, kickoff_at) egyedi indexe védi a
-- duplikátumot; a futás előtti ellenőrzés 52 vagy 0 sorszámot fogad el.
--
-- NYITOTT DÖNTÉSI PONT (a jóváhagyás előtt tisztázandó)
-- A 52 sorból 23 a 2026-03-22 … 2026-07-25 közötti időszakra esik, a cél-szezon
-- (Segunda División UY 2026/27) első meccse viszont 2026-08-01. A script a
-- szezon-címkét egységesen 2026/27-re állítja; ha a 23 korai sor külön (2026-os)
-- szezonba tartozik, ahhoz előbb létre kell hozni azt a szezont, és a scriptet
-- két cél-szezonra bontani. Ez nem blokkolja a futást, de tudni kell róla.
--
-- FUTTATÁS (jóváhagyás után)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f scripts/archive/2026-12/corrections-2026-12-01-laliga2-foreign-pairs.sql
-- Utána kötelező: footballctl reverify a 2026-03-22 … 2026-10-12 tartományra.
--
-- VISSZAÁLLÁS
-- A fájl végén kommentelt rollback blokk az auditban tárolt `old_row`-ból
-- állítja vissza a competition_id/season_id párost; maga is idempotens.

\set ON_ERROR_STOP on

BEGIN;

-- 0) Előellenőrzés: a lista 52 sora vagy még mind a LaLiga 2 2026/27-ben van
--    (alkalmazandó), vagy már mind a Segunda División UY 2026/27-ben (kész).
DO $$
DECLARE
    still_in_laliga int;
    already_moved  int;
BEGIN
    WITH targets(id) AS (
        VALUES
        ('01a1e9e9-2d42-75a4-b9d2-2d86373f97e2'::uuid),
        ('01a1e9e9-2d43-712b-befb-6c18f0f96f19'::uuid),
        ('01a1e9e9-2d43-712b-befb-6c174999f057'::uuid),
        ('01a1e9e9-2d44-7403-be2d-0af330adbcf9'::uuid),
        ('01a1e9e9-2d45-721a-99d1-5c4741a0f4bb'::uuid),
        ('01a1e9e9-2d45-721a-99d1-5c4825985aeb'::uuid),
        ('01a1e9e9-2d46-7683-af16-12c7adbce51b'::uuid),
        ('01a1e9e9-2d47-7648-b5ab-416d4dabfd0e'::uuid),
        ('01a1e9e9-2d47-7648-b5ab-416e5ba0e7e6'::uuid),
        ('01a1e9e9-2d49-7384-a91c-5efc02952308'::uuid),
        ('01a1e9e9-2d48-757e-a3b9-ea22749a9161'::uuid),
        ('01a1e9e9-2d49-7384-a91c-5efbe297c813'::uuid),
        ('01a1e9e9-2d4a-73bb-89bc-2e3d241ed273'::uuid),
        ('01a1e9e9-2d4a-73bb-89bc-2e3ee6a46ec1'::uuid),
        ('01a1e9e9-2d4b-77af-a8be-c64e22139ea6'::uuid),
        ('01a1e9e9-2d4c-7447-b573-58384a814fb7'::uuid),
        ('01a1e9e9-2d4c-7447-b573-583935835b03'::uuid),
        ('01a1e9e9-2d4d-73c7-a687-443140237514'::uuid),
        ('01a1e9e9-2d4e-77b6-a63c-609d02a1ec1b'::uuid),
        ('01a1e9e9-2d4e-77b6-a63c-609e0012f910'::uuid),
        ('01a1e9e9-2d50-7547-b4f5-95d7b71fdbf6'::uuid),
        ('01a1e9e9-2d50-7547-b4f5-95d95326807c'::uuid),
        ('01a1e9e9-2d51-7247-a0b1-75c98e9bd895'::uuid),
        ('01a1e9e9-2d52-7444-aff5-aa48205141e5'::uuid),
        ('01a1e9e9-2d52-7444-aff5-aa49fc52e723'::uuid),
        ('01a1e9e9-2d53-77de-9ab4-45c66c074ad2'::uuid),
        ('01a1e9e9-2d53-77de-9ab4-45c7dc92140a'::uuid),
        ('01a1e9e9-2d54-759b-a14b-f2f8affb146a'::uuid),
        ('01a1e9e9-2d54-759b-a14b-f2f9e2f4e43c'::uuid),
        ('01a1e9e9-2d55-7582-9bd6-bc43875a9346'::uuid),
        ('01a1e9e9-2d59-7539-a2f2-244bd5dd0a56'::uuid),
        ('01a1e9e9-2d61-77a6-9af6-7f7ba543b6bb'::uuid),
        ('01a1e9e9-2d6a-7460-b242-59c8fccd0b0b'::uuid),
        ('01a1e9e9-2d73-757e-8614-de10a68dfffd'::uuid),
        ('01a1e9e9-2d74-7269-b79d-e93487a860c1'::uuid),
        ('01a1e9e9-2d7f-76a9-859f-820b4d7d9e93'::uuid),
        ('01a1e9e9-2d7e-77e0-8848-e2a03e53d332'::uuid),
        ('01a1e9e9-2d85-77db-a81c-d84a724152bf'::uuid),
        ('01a1e9e9-2d90-736c-a39f-2b951bee806a'::uuid),
        ('01a1e9e9-2d93-7630-a6f3-f8749dbecec1'::uuid),
        ('01a1e9e9-2d9b-72b0-b5ac-9fd67884ba80'::uuid),
        ('01a1e9e9-2da5-75cb-9bc8-5bcd6e782d5e'::uuid),
        ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a'::uuid),
        ('01a1e9e9-2dae-75e9-8aef-a4796b3d9aa0'::uuid),
        ('01a1e9e9-2dc2-70a5-ab33-d8cbecbbe8ae'::uuid),
        ('01a1e9e9-2dc4-764b-b6a5-3a254553282a'::uuid),
        ('01a1e9e9-2dcd-7408-80e3-9ee17f0f0712'::uuid),
        ('01a1e9e9-2dd6-74f3-bddc-0e778b1d4498'::uuid),
        ('01a1e9e9-2de6-765d-9cd9-93a19c5eab0b'::uuid),
        ('01a1e9e9-2de6-765d-9cd9-93a27b5a4627'::uuid),
        ('01a1e9e9-2df2-762c-95e9-74380ce6bf12'::uuid),
        ('01a1e9e9-2e01-7045-83e6-cebbdb5b3e89'::uuid)
    )
    SELECT
        count(*) FILTER (WHERE m.competition_id = '01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
                           AND m.season_id     = '01a1e933-6b8a-771b-ad14-028c852c8904'),
        count(*) FILTER (WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
                           AND m.season_id     = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab')
      INTO still_in_laliga, already_moved
      FROM targets t
      LEFT JOIN core.match m ON m.id = t.id;

    IF still_in_laliga = 0 AND already_moved = 52 THEN
        RAISE NOTICE 'már alkalmazva: 52/52 sor a Segunda División (UY) 2026/27 szezonban';
    ELSIF still_in_laliga = 52 AND already_moved = 0 THEN
        RAISE NOTICE 'alkalmazandó: 52/52 sor a LaLiga 2 2026/27 szezonban';
    ELSE
        RAISE EXCEPTION
            'előellenőrzés bukott: % sor LaLiga 2-ben, % sor már átmozgatva (52/52 vagy 0/52 várt)',
            still_in_laliga, already_moved;
    END IF;
END $$;

-- 1) Átkategorizálás + audit. Az `old_row` teljes előtte-állapot, a rollback
--    forrása. Az UPDATE csak a LaLiga 2 2026/27 sorokra illeszkedik.
WITH targets(id) AS (
    VALUES
    ('01a1e9e9-2d42-75a4-b9d2-2d86373f97e2'::uuid),
    ('01a1e9e9-2d43-712b-befb-6c18f0f96f19'::uuid),
    ('01a1e9e9-2d43-712b-befb-6c174999f057'::uuid),
    ('01a1e9e9-2d44-7403-be2d-0af330adbcf9'::uuid),
    ('01a1e9e9-2d45-721a-99d1-5c4741a0f4bb'::uuid),
    ('01a1e9e9-2d45-721a-99d1-5c4825985aeb'::uuid),
    ('01a1e9e9-2d46-7683-af16-12c7adbce51b'::uuid),
    ('01a1e9e9-2d47-7648-b5ab-416d4dabfd0e'::uuid),
    ('01a1e9e9-2d47-7648-b5ab-416e5ba0e7e6'::uuid),
    ('01a1e9e9-2d49-7384-a91c-5efc02952308'::uuid),
    ('01a1e9e9-2d48-757e-a3b9-ea22749a9161'::uuid),
    ('01a1e9e9-2d49-7384-a91c-5efbe297c813'::uuid),
    ('01a1e9e9-2d4a-73bb-89bc-2e3d241ed273'::uuid),
    ('01a1e9e9-2d4a-73bb-89bc-2e3ee6a46ec1'::uuid),
    ('01a1e9e9-2d4b-77af-a8be-c64e22139ea6'::uuid),
    ('01a1e9e9-2d4c-7447-b573-58384a814fb7'::uuid),
    ('01a1e9e9-2d4c-7447-b573-583935835b03'::uuid),
    ('01a1e9e9-2d4d-73c7-a687-443140237514'::uuid),
    ('01a1e9e9-2d4e-77b6-a63c-609d02a1ec1b'::uuid),
    ('01a1e9e9-2d4e-77b6-a63c-609e0012f910'::uuid),
    ('01a1e9e9-2d50-7547-b4f5-95d7b71fdbf6'::uuid),
    ('01a1e9e9-2d50-7547-b4f5-95d95326807c'::uuid),
    ('01a1e9e9-2d51-7247-a0b1-75c98e9bd895'::uuid),
    ('01a1e9e9-2d52-7444-aff5-aa48205141e5'::uuid),
    ('01a1e9e9-2d52-7444-aff5-aa49fc52e723'::uuid),
    ('01a1e9e9-2d53-77de-9ab4-45c66c074ad2'::uuid),
    ('01a1e9e9-2d53-77de-9ab4-45c7dc92140a'::uuid),
    ('01a1e9e9-2d54-759b-a14b-f2f8affb146a'::uuid),
    ('01a1e9e9-2d54-759b-a14b-f2f9e2f4e43c'::uuid),
    ('01a1e9e9-2d55-7582-9bd6-bc43875a9346'::uuid),
    ('01a1e9e9-2d59-7539-a2f2-244bd5dd0a56'::uuid),
    ('01a1e9e9-2d61-77a6-9af6-7f7ba543b6bb'::uuid),
    ('01a1e9e9-2d6a-7460-b242-59c8fccd0b0b'::uuid),
    ('01a1e9e9-2d73-757e-8614-de10a68dfffd'::uuid),
    ('01a1e9e9-2d74-7269-b79d-e93487a860c1'::uuid),
    ('01a1e9e9-2d7f-76a9-859f-820b4d7d9e93'::uuid),
    ('01a1e9e9-2d7e-77e0-8848-e2a03e53d332'::uuid),
    ('01a1e9e9-2d85-77db-a81c-d84a724152bf'::uuid),
    ('01a1e9e9-2d90-736c-a39f-2b951bee806a'::uuid),
    ('01a1e9e9-2d93-7630-a6f3-f8749dbecec1'::uuid),
    ('01a1e9e9-2d9b-72b0-b5ac-9fd67884ba80'::uuid),
    ('01a1e9e9-2da5-75cb-9bc8-5bcd6e782d5e'::uuid),
    ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a'::uuid),
    ('01a1e9e9-2dae-75e9-8aef-a4796b3d9aa0'::uuid),
    ('01a1e9e9-2dc2-70a5-ab33-d8cbecbbe8ae'::uuid),
    ('01a1e9e9-2dc4-764b-b6a5-3a254553282a'::uuid),
    ('01a1e9e9-2dcd-7408-80e3-9ee17f0f0712'::uuid),
    ('01a1e9e9-2dd6-74f3-bddc-0e778b1d4498'::uuid),
    ('01a1e9e9-2de6-765d-9cd9-93a19c5eab0b'::uuid),
    ('01a1e9e9-2de6-765d-9cd9-93a27b5a4627'::uuid),
    ('01a1e9e9-2df2-762c-95e9-74380ce6bf12'::uuid),
    ('01a1e9e9-2e01-7045-83e6-cebbdb5b3e89'::uuid)
),
before AS (
    SELECT m.id, to_jsonb(m) AS old_row
      FROM core.match m
      JOIN targets t ON t.id = m.id
     WHERE m.competition_id = '01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
       AND m.season_id     = '01a1e933-6b8a-771b-ad14-028c852c8904'
       FOR UPDATE
),
moved AS (
    UPDATE core.match m
       SET competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a',
           season_id      = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab',
           updated_at     = now()
      FROM before b
     WHERE m.id = b.id
    RETURNING m.id
)
INSERT INTO ops.audit_event
    (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(),
       'cli',
       'competition_recategorization',
       'match',
       mv.id,
       jsonb_build_object(
           'reason', 'v1-import „La Liga 2” (ES) címke alatt uruguayi másodosztályú párok; a forrás címkéje hibás',
           'policy', 'laliga2-foreign-pairs-1.0',
           'from_competition_id', b.old_row->>'competition_id',
           'from_season_id', b.old_row->>'season_id',
           'to_competition_id', '01a1fb4c-cce7-714b-bfb7-a969244b438a',
           'to_season_id', '01a1fb4c-cce7-714b-bfb7-a96af8e56bab',
           'old_row', b.old_row
       ),
       now()
  FROM moved mv
  JOIN before b ON b.id = mv.id;

-- 2) Utóellenőrzés: nincs több nem-spanyol pár a LaLiga 2-ben a 12 chilei
--    soron kívül, és a 52 sor a cél-versenyben van, változatlan kickoffal.
DO $$
DECLARE
    foreign_left int;
    moved_ok     int;
    kickoff_drift int;
BEGIN
    SELECT count(*) INTO foreign_left
      FROM core.match m
      JOIN core.team ht ON ht.id = m.home_team_id
      JOIN core.team at ON at.id = m.away_team_id
      LEFT JOIN core.country hc ON hc.id = ht.country_id
      LEFT JOIN core.country ac ON ac.id = at.country_id
     WHERE m.competition_id = '01a1e933-6b89-75a4-8b82-66a3ab63cbbf'
       AND m.season_id      = '01a1e933-6b8a-771b-ad14-028c852c8904'
       AND (hc.code IS DISTINCT FROM 'ES' OR ac.code IS DISTINCT FROM 'ES');
    IF foreign_left <> 12 THEN
        RAISE EXCEPTION 'utóellenőrzés: % nem-spanyol pár maradt a LaLiga 2-ben (12 chilei várt)', foreign_left;
    END IF;

    SELECT count(*) INTO moved_ok
      FROM core.match m
     WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
       AND m.season_id      = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'
       AND m.updated_at     >= now() - interval '5 minutes';
    IF moved_ok <> 52 THEN
        RAISE EXCEPTION 'utóellenőrzés: % sor mozdult (52 várt)', moved_ok;
    END IF;

    SELECT count(*) INTO kickoff_drift
      FROM core.match m
      JOIN ops.audit_event a
        ON a.subject_id = m.id
       AND a.action = 'competition_recategorization'
       AND a.detail->>'policy' = 'laliga2-foreign-pairs-1.0'
     WHERE m.kickoff_at IS DISTINCT FROM (a.detail->'old_row'->>'kickoff_at')::timestamptz;
    IF kickoff_drift <> 0 THEN
        RAISE EXCEPTION 'utóellenőrzés: % sor kickoffja megváltozott', kickoff_drift;
    END IF;
END $$;

-- 3) Jelentés (nem ír).
SELECT c.name AS competition, s.label AS season, count(*) AS matches
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  JOIN core.season s ON s.id = m.season_id
 WHERE m.id IN (
        SELECT a.subject_id FROM ops.audit_event a
         WHERE a.action = 'competition_recategorization'
           AND a.detail->>'policy' = 'laliga2-foreign-pairs-1.0')
 GROUP BY 1, 2
 ORDER BY 3 DESC;

COMMIT;

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS id, a.detail->'old_row' AS old_row
--       FROM ops.audit_event a
--      WHERE a.action = 'competition_recategorization'
--        AND a.detail->>'policy' = 'laliga2-foreign-pairs-1.0'
--        AND NOT EXISTS (
--            SELECT 1 FROM ops.audit_event r
--             WHERE r.action = 'competition_recategorization_rollback'
--               AND r.subject_id = a.subject_id
--               AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m
--        SET competition_id = (b.old_row->>'competition_id')::uuid,
--            season_id      = (b.old_row->>'season_id')::uuid,
--            updated_at     = now()
--       FROM applied b
--      WHERE m.id = b.id
--        AND m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
--        AND m.season_id      = '01a1fb4c-cce7-714b-bfb7-a96af8e56bab'
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event
--     (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'competition_recategorization_rollback', 'match', r.id,
--        jsonb_build_object('policy', 'laliga2-foreign-pairs-1.0',
--                           'reason', 'rollback: vissza a LaLiga 2 2026/27 szezonba'),
--        now()
--   FROM restored r;
-- COMMIT;
