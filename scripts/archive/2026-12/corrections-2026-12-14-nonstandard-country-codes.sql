-- 2026-12-14 — Nem szabványos országkódú csapatok és versenyek normalizálása.
--
-- HÁTTÉR
-- A `core.country` táblában a rövidített ISO-kódok mellett élnek nem szabványos
-- kódok: KSA, ROM, IND, TAI. A TAI kód ráadásul duplikátum: a `TW` sor neve is
-- "Taiwan". A GB-ENG / GB-SCT / GB-WLS / GB-NIR szándékos alországok, az INT és az
-- XX gyűjtők — ezekhez a script nem nyúl (lásd a végén a kizárt kódokat).
--
-- BIZONYÍTÉK (2026-12-14, mérés)
--   Kód | Csapat | Verseny(ek) a meccsein | Cél kód
--   KSA | Al Nassr | Saudi Pro League [SA] | SA
--   ROM | CS Dinamo Bucuresti | Liga II [RO] | RO
--   IND | Rajasthan United | I League [IN] | IN
--   TAI | 8 tajvani csapat | Premier League [TAI] | TW
-- A cél országú verseny a csapat SAJÁT versenye, tehát a kód a hiba, nem a
-- csapat-ország viszony. Az 5 tajvani és a bukaresti csapatnak él azonos nevű
-- ikercsapata a cél országban (TW/RO) — ez további bizonyíték, és külön merge-kör
-- következik utána (ez a script nem mergel).
-- A `Premier League` [TAI] verseny 20 meccse ugyanezt a kódhibát hordozza, ezért
-- a script a verseny országát is javítja (1 sor), különben a javítás után a 8
-- tajvani csapat "külföldi" versenyben állna.
--
-- HATÓKÖR
--   core.team.country_id: 11 sor
--   core.competition.country_id: 1 sor
--   ops.audit_event: 12 sor (apply esetén)
--   Meccs, entitás, név, ref, eredmény nem változik. A régi ország-sorok (KSA,
--   ROM, IND, TAI) megmaradnak, csak használaton kívül kerülnek.
--
-- ŐRÖK (futás közben újra ellenőrizve)
--   1. a sor létezik, az entitás él (nincs merge-ölve), a név a listán szereplő név;
--   2. a jelenlegi kód a kiinduló kód; ha már a cél kód → `már jó`; más kód → `ütközés`;
--   3. a cél kód létezik a `core.country`-ban;
--   4. nincs olyan írás, ahol a forrás- és a cél-kód azonos.
--
-- IDEMPOTENCIA
--   Csak `kiinduló kód → cél kód` irányban ír. Második futás: 0 UPDATE, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-14-nonstandard-country-codes.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-14-nonstandard-country-codes.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a rollback listát (kész UPDATE utasítások) az audit
--   `old_row` mezőjéből. Policy: 'team-country-code-normalize-2026-12-14'.
--   A fájl végén kommentelt rollback blokk is van, maga is idempotens.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. KÍVÁNT ÁLLAPOT
CREATE TEMP TABLE want (
    kind        text NOT NULL CHECK (kind IN ('team','competition')),
    subject_id  uuid NOT NULL,
    expect_name text NOT NULL,
    from_cc     text NOT NULL,
    to_cc       text NOT NULL,
    PRIMARY KEY (kind, subject_id)
) ON COMMIT DROP;

INSERT INTO want VALUES
    ('team','01a1fdc9-3a33-7412-a2cb-1a0449c85efc','Al Nassr','KSA','SA'),
    ('team','01a1fdc9-398c-7739-8300-10725611932b','CS Dinamo Bucuresti','ROM','RO'),
    ('team','01a1fdc9-3a1f-7218-b80f-1cf688c030e2','Rajasthan United','IND','IN'),
    ('team','01a201f5-7967-7058-975e-d36f508619a6','AC Taipei','TAI','TW'),
    ('team','01a201f5-81c7-7029-94ae-0b17b01384ca','Hang Yuan','TAI','TW'),
    ('team','01a201f5-7b86-7529-8bb9-f9a9c7a8629a','Kaohsiung Attackers','TAI','TW'),
    ('team','01a201f5-82bc-74d2-958f-437d12e8637d','Taichung Futuro','TAI','TW'),
    ('team','01a201f5-7a6f-72e4-a941-7fd2bc4bb309','Taichung Rock','TAI','TW'),
    ('team','01a201f5-80bf-7230-b074-8f2ee6fbd803','Tainan City','TAI','TW'),
    ('team','01a201f5-7ddb-728b-b671-f23de40108a5','Taipei City Tatung','TAI','TW'),
    ('team','01a201f5-7c7e-7405-b4eb-9308a0a0095b','Taipower','TAI','TW'),
    ('competition','01a201f5-7874-7396-84ae-470557f453f0','Premier League','TAI','TW');

-- 2. OSZTÁLYOZÁS
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT w.kind, w.subject_id, w.expect_name, w.from_cc, w.to_cc,
       coalesce(et.canonical_name, co.name)                       AS actual_name,
       coalesce(ct.code, cc2.code, 'NULL')                        AS current_cc,
       et.merged_into_id                                          AS entity_merged,
       et.id IS NOT NULL                                          AS entity_alive,
       CASE w.kind WHEN 'team' THEN ct.id ELSE cc2.id END         AS current_country_id,
       tgt.id                                                     AS target_country_id,
       (SELECT count(*) FROM core.match m
         WHERE w.kind='team' AND (m.home_team_id = w.subject_id OR m.away_team_id = w.subject_id)
            OR w.kind='competition' AND m.competition_id = w.subject_id) AS matches,
       'x'::text                                                  AS status
  FROM want w
  LEFT JOIN core.entity et ON et.id = w.subject_id AND w.kind='team'
  LEFT JOIN core.team t    ON t.entity_id = w.subject_id AND w.kind='team'
  LEFT JOIN core.country ct ON ct.id = t.country_id
  LEFT JOIN core.competition co ON co.id = w.subject_id AND w.kind='competition'
  LEFT JOIN core.country cc2 ON cc2.id = co.country_id
  LEFT JOIN core.country tgt ON tgt.code = w.to_cc;

UPDATE cls SET status = CASE
    WHEN kind='team' AND NOT entity_alive            THEN 'kihagyva: hiányzó entitás'
    WHEN kind='team' AND entity_merged IS NOT NULL   THEN 'kihagyva: merge-ölt'
    WHEN kind='competition' AND actual_name IS NULL  THEN 'kihagyva: hiányzó verseny'
    WHEN current_cc = to_cc                          THEN 'már jó'
    WHEN current_cc <> from_cc                       THEN 'ütközés (más kód)'
    WHEN target_country_id IS NULL                   THEN 'kihagyva: nincs cél kód'
    WHEN identity.fold_name(actual_name) <> identity.fold_name(expect_name)
                                                     THEN 'kihagyva: név eltér'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT kind,
       count(*)                                       AS sorok,
       count(*) FILTER (WHERE status='javítandó')     AS javitando,
       count(*) FILTER (WHERE status='már jó')        AS mar_jo,
       count(*) FILTER (WHERE status LIKE 'ütközés%') AS utkozes,
       count(*) FILTER (WHERE status LIKE 'kihagyva%') AS kihagyva,
       sum(matches) FILTER (WHERE status='javítandó') AS erintett_meccs
  FROM cls GROUP BY kind ORDER BY kind;

SELECT count(*) FILTER (WHERE status='javítandó')     AS javitando_osszesen,
       count(*)                                       AS sorok_osszesen,
       sum(matches) FILTER (WHERE status='javítandó') AS erintett_meccs_osszesen
  FROM cls;

\echo '== SOROK =='
SELECT kind, actual_name AS nev, subject_id, current_cc AS most, to_cc AS cel,
       matches AS meccs, status
  FROM cls ORDER BY kind, current_cc, nev;

-- 3. ROLLBACK LISTA (mindig kész UPDATE utasítások)
\echo '== ROLLBACK LISTA (javítás előtti állapot) =='
SELECT format('UPDATE core.%s SET country_id = %L WHERE id = %L;  -- %s: %s (%s -> %s)',
              CASE c.kind WHEN 'team' THEN 'team' ELSE 'competition' END,
              c.current_country_id, c.subject_id, c.kind, c.actual_name,
              c.current_cc, c.to_cc) AS rollback_utasitas
  FROM cls c
 WHERE c.status = 'javítandó'
 ORDER BY c.kind, c.actual_name;

-- 4. ÍRÁS
\if :apply
WITH before_team AS (
    SELECT t.id, t.country_id AS old_country_id, to_jsonb(t) AS old_row
      FROM core.team t JOIN cls c ON c.kind='team' AND c.subject_id = t.id
     WHERE c.status = 'javítandó'
       FOR UPDATE OF t
), fixed_team AS (
    UPDATE core.team t SET country_id = c.target_country_id
      FROM before_team b JOIN cls c ON c.subject_id = b.id AND c.kind='team'
     WHERE t.id = b.id
    RETURNING t.id, c.target_country_id
), before_comp AS (
    SELECT co.id, co.country_id AS old_country_id, to_jsonb(co) AS old_row
      FROM core.competition co JOIN cls c ON c.kind='competition' AND c.subject_id = co.id
     WHERE c.status = 'javítandó'
       FOR UPDATE OF co
), fixed_comp AS (
    UPDATE core.competition co SET country_id = c.target_country_id
      FROM before_comp b JOIN cls c ON c.subject_id = b.id AND c.kind='competition'
     WHERE co.id = b.id
    RETURNING co.id, c.target_country_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'country_code_normalize', 'team', ft.id,
       jsonb_build_object(
           'policy', 'team-country-code-normalize-2026-12-14',
           'batch', 'nonstandard-country-codes-2026-12-14',
           'reason', 'A KSA/ROM/IND/TAI rövidített vagy duplikált kód; a csapat saját versenye a cél országban van.',
           'from_cc', cl.from_cc, 'to_cc', cl.to_cc,
           'from_country_id', bt.old_country_id, 'to_country_id', ft.target_country_id,
           'matches', cl.matches,
           'old_row', bt.old_row),
       now()
  FROM fixed_team ft
  JOIN before_team bt ON bt.id = ft.id
  JOIN cls cl ON cl.subject_id = ft.id AND cl.kind='team'
UNION ALL
SELECT gen_random_uuid(), 'cli', 'country_code_normalize', 'competition', fc.id,
       jsonb_build_object(
           'policy', 'team-country-code-normalize-2026-12-14',
           'batch', 'nonstandard-country-codes-2026-12-14',
           'reason', 'A verseny országkódja TAI (duplikált kód a TW mellett); a liga tajvani.',
           'from_cc', cl.from_cc, 'to_cc', cl.to_cc,
           'from_country_id', bc.old_country_id, 'to_country_id', fc.target_country_id,
           'matches', cl.matches,
           'old_row', bc.old_row),
       now()
  FROM fixed_comp fc
  JOIN before_comp bc ON bc.id = fc.id
  JOIN cls cl ON cl.subject_id = fc.id AND cl.kind='competition';
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 5. UTÓELLENŐRZÉS (dry-runban a jelenlegi állapot)
\echo '== UTÓELLENŐRLÉS =='
SELECT (SELECT count(*) FROM core.team t JOIN core.country c ON c.id=t.country_id
         WHERE c.code IN ('KSA','ROM','IND'))                          AS maradek_csapat_ksa_rom_ind,
       (SELECT count(*) FROM core.team t JOIN core.country c ON c.id=t.country_id
         WHERE c.code='TAI')                                           AS maradek_csapat_tai,
       (SELECT count(*) FROM core.competition co JOIN core.country c ON c.id=co.country_id
         WHERE c.code='TAI')                                           AS maradek_verseny_tai,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action='country_code_normalize'
           AND a.detail->>'batch'='nonstandard-country-codes-2026-12-14') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- KIZÁRT KÓDOK (szándékos, nem javítandó)
--   GB-ENG (7 csapat), GB-SCT (127), GB-WLS (191), GB-NIR (43): szándékos alországok.
--   INT (0 csapat): nemzetközi gyűjtő, nem ország.
--   XX: ismeretlen ország jelölése, nem ország.
--   A KSA / ROM / IND / TAI ország-sorok megmaradnak, csak csapat és verseny nem
--   hivatkozik rájuk. A sorok törlése külön döntés.
--
-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id, a.subject_kind, a.detail->'old_row' AS old_row, a.created_at
--       FROM ops.audit_event a
--      WHERE a.action='country_code_normalize'
--        AND a.detail->>'policy'='team-country-code-normalize-2026-12-14'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event x
--                         WHERE x.action='country_code_normalize_rollback'
--                           AND x.subject_id=a.subject_id
--                           AND x.created_at > a.created_at)
-- ), restored_team AS (
--     UPDATE core.team t SET country_id = (b.old_row->>'country_id')::uuid
--       FROM applied b
--      WHERE b.subject_kind='team' AND t.id = b.subject_id
--        AND t.country_id IS DISTINCT FROM (b.old_row->>'country_id')::uuid
--     RETURNING t.id
-- ), restored_comp AS (
--     UPDATE core.competition co SET country_id = (b.old_row->>'country_id')::uuid
--       FROM applied b
--      WHERE b.subject_kind='competition' AND co.id = b.subject_id
--        AND co.country_id IS DISTINCT FROM (b.old_row->>'country_id')::uuid
--     RETURNING co.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'country_code_normalize_rollback', 'team', id,
--        jsonb_build_object('policy','team-country-code-normalize-2026-12-14',
--                           'reason','rollback: vissza a régi ország-sorra'), now()
--   FROM restored_team
-- UNION ALL
-- SELECT gen_random_uuid(), 'cli', 'country_code_normalize_rollback', 'competition', id,
--        jsonb_build_object('policy','team-country-code-normalize-2026-12-14',
--                           'reason','rollback: vissza a régi ország-sorra'), now()
--   FROM restored_comp;
-- COMMIT;
