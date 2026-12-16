-- 2026-12-15 — Segunda División [UY]: hiányzó forduló és forráslink pótlása
-- két mérkőzésen.
--
-- Sorok:
--   01a1e9e9-2dac-77a0-8ccf-aa8db227594a  Huracan FC – Plaza Colonia, 2026-09-12 20:00,
--       finished 1-2, round_label NULL  ->  "18"
--   01a1e9e9-2de6-765d-9cd9-93a19c5eab0b  Rentistas – Huracan FC, 2026-10-03 21:00,
--       finished 2-1, round_label NULL  ->  "21"
--
-- Bizonyíték (webes források, 2026-12-15):
--   Fecha 18 / Round 18 / Matchday 18 / GW18: Huracán 1-2 Plaza Colonia, 2026-09-12
--     https://www.fotmob.com/matches/plaza-colonia-vs-huracan-fc/b58k59m
--     https://forzafootball.com/tournament/segunda-division-1260/results   (Saturday, 12 September 2026 - Matchday 18)
--     https://www.transfermarkt.us/spielbericht/index/spielbericht/5050091 (18. Matchday)
--     https://www.apwin.com/match/plaza-colonia-huracan/fjbqms             (game week 18)
--     https://www.365scores.com/football/match/segunda-division-5523/huracan-fc-plaza-colonia-12659-12774-5523 (Round 18)
--     https://es.wikipedia.org/wiki/Campeonato_Uruguayo_de_Segunda_Divisi%C3%B3n_2026 (Fecha 18)
--   Fecha 21 / Round 21 / Matchday 21: Rentistas 2-1 Huracán, 2026-10-03
--     https://www.fotmob.com/matches/rentistas-vs-huracan-fc/awdahrm
--     https://forzafootball.com/tournament/segunda-division-1260/results   (Saturday, 3 October 2026 - Matchday 21)
--     https://tribuna.com/en/match/huracan-fc-vs-rentistas                  (Matchday 21)
--     https://www.apwin.com/match/rentistas-huracan/gfSoSY                 (game week 21)
--     https://www.thesportsdb.com/season/5072-uruguayan-segunda-divisi%c3%b3n/2026&r=21 (r21)
--     https://es.wikipedia.org/wiki/Campeonato_Uruguayo_de_Segunda_Divisi%C3%B3n_2026 (Fecha 21)
--
-- HATÓKÖR
--   core.match.round_label (2 sor) + fact.match_link (2 új sor, kind='source',
--   label='Meccs forrása', source='research', url=fotmob meccsoldal) +
--   ops.audit_event (4 sor: 2 round + 2 link). Az eredményhez (core.match_result)
--   nem nyúl.
--
-- IDEMPOTENCIA
--   Csak akkor ír, ha a round_label még NULL (különben 0 UPDATE), és a link
--   beszúrása ON CONFLICT DO NOTHING (a (match_id, kind, url, source_id)
--   egyedi kulcs miatt). Második futás: 0 UPDATE, 0 link, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-uy-round-label-fill.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-uy-round-label-fill.sql
--
-- VISSZAÁLLÁS
--   A script kiírja a 2 rollback UPDATE-et (round_label = NULL) és a 2
--   DELETE-et (a link sorokra), a fájl végén kommentelt, idempotens blokk
--   van. Policy: `uy-round-label-fill-2026-12-15`.

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- 1. Javítandó sorok.
CREATE TEMP TABLE fix ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a'::uuid, '18', 'Huracan FC', 'Plaza Colonia', '2026-09-12',
     'https://www.fotmob.com/matches/plaza-colonia-vs-huracan-fc/b58k59m', 'forzafootball + transfermarkt + apwin + 365scores + wikipedia Fecha 18'),
    ('01a1e9e9-2de6-765d-9cd9-93a19c5eab0b'::uuid, '21', 'Rentistas', 'Huracan FC', '2026-10-03',
     'https://www.fotmob.com/matches/rentistas-vs-huracan-fc/awdahrm', 'forzafootball + tribuna + apwin + thesportsdb r21 + wikipedia Fecha 21')
) v(match_id, uj_fordulo, haza, vendeg, nap, url, egyeb_forrasok);

-- 2. Ellenőrzés és ítélet.
CREATE TEMP TABLE cls ON COMMIT DROP AS
SELECT f.match_id, f.uj_fordulo, f.url, f.nap::date AS nap, f.haza AS fix_haza, f.vendeg AS fix_vendeg,
       m.id IS NOT NULL                                        AS match_van,
       m.status                                                 AS mostani_status,
       m.round_label                                            AS mostani_fordulo,
       m.kickoff_precision,
       to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest','YYYY-MM-DD HH24:MI') AS bp,
       (m.kickoff_at AT TIME ZONE 'Europe/Budapest')::date     AS bp_nap,
       m.competition_id,
       m.season_id,
       eh.canonical_name                                       AS haza,
       ea.canonical_name                                       AS vendeg,
       (m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a') AS verseny_ok,
       (SELECT count(*) FROM core.match m2
         WHERE m2.competition_id = m.competition_id AND m2.season_id = m.season_id
           AND m2.round_label = f.uj_fordulo
           AND m2.home_team_id = m.home_team_id AND m2.away_team_id = m.away_team_id
           AND m2.kickoff_at = m.kickoff_at)                   AS kulcs_utkozes,
       'x'::text                                                AS verdict
  FROM fix f LEFT JOIN core.match m ON m.id = f.match_id
  LEFT JOIN core.team th ON th.id = m.home_team_id LEFT JOIN core.entity eh ON eh.id = th.entity_id
  LEFT JOIN core.team ta ON ta.id = m.away_team_id LEFT JOIN core.entity ea ON ea.id = ta.entity_id;

UPDATE cls SET verdict = CASE
    WHEN NOT match_van                    THEN 'hiba: nincs ilyen meccs'
    WHEN mostani_fordulo = uj_fordulo     THEN 'már jó'
    WHEN mostani_fordulo IS NOT NULL      THEN 'ütközés: más forduló van beírva'
    WHEN mostani_status <> 'finished'     THEN 'ütközés: nem finished'
    WHEN NOT verseny_ok                   THEN 'ütközés: más verseny'
    WHEN bp_nap <> nap                    THEN 'ütközés: dátum eltér'
    WHEN haza IS DISTINCT FROM fix_haza   THEN 'ütközés: hazai név eltér'
    WHEN vendeg IS DISTINCT FROM fix_vendeg THEN 'ütközés: vendég név eltér'
    WHEN kulcs_utkozes > 0                THEN 'ütközés: természetes kulcs ütközés'
    ELSE 'javítandó' END;

\echo '== ÖSSZESÍTŐ =='
SELECT count(*) AS sorok,
       count(*) FILTER (WHERE verdict = 'javítandó') AS javitando,
       count(*) FILTER (WHERE verdict = 'már jó')    AS mar_jo,
       count(*) FILTER (WHERE verdict LIKE 'ütközés%' OR verdict LIKE 'hiba%') AS blokkolt
  FROM cls;

\echo '== SOROK =='
SELECT match_id, haza, vendeg, bp, mostani_fordulo AS mostani, uj_fordulo AS cel,
       mostani_status, kickoff_precision AS prec, verdict
  FROM cls ORDER BY nap, match_id;

\echo '== A LINK SOROK (fact.match_link) =='
SELECT c.match_id, 'source' AS kind, 'Meccs forrása' AS label, f.url, s.code AS source_code, s.display_name
  FROM cls c JOIN fix f ON f.match_id = c.match_id
  CROSS JOIN (SELECT id, code, display_name FROM ops.source WHERE code = 'research') s
 WHERE c.verdict = 'javítandó';

\echo '== ROLLBACK LISTA =='
SELECT rollback_utasitas FROM (
  SELECT format('UPDATE core.match SET round_label = NULL WHERE id = %L;  -- %s -> %s (%s)', match_id, coalesce(mostani_fordulo,'NULL'), uj_fordulo, haza||' - '||vendeg) AS rollback_utasitas, 1 AS sorszam
    FROM cls WHERE verdict = 'javítandó'
  UNION ALL
  SELECT format('DELETE FROM fact.match_link WHERE match_id = %L AND kind = ''source'' AND url = %L;  -- %s', c.match_id, f.url, c.haza||' - '||c.vendeg), 2
    FROM cls c JOIN fix f ON f.match_id = c.match_id
   WHERE c.verdict = 'javítandó'
) z ORDER BY sorszam, rollback_utasitas;

-- 3. ÍRÁS
\if :apply
-- 3/a forduló
WITH before AS (
    SELECT m.id, m.round_label AS old_round, to_jsonb(m) AS old_row
      FROM core.match m JOIN cls k ON k.match_id = m.id
     WHERE k.verdict = 'javítandó' AND m.round_label IS NULL
       FOR UPDATE OF m
), upd AS (
    UPDATE core.match m SET round_label = k.uj_fordulo
      FROM before b JOIN cls k ON k.match_id = b.id
     WHERE m.id = b.id AND m.round_label IS NULL
    RETURNING m.id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_round_label_fill', 'match', u.id,
       jsonb_build_object(
           'policy', 'uy-round-label-fill-2026-12-15',
           'batch', 'uy-round-label-fill-2026-12-15',
           'reason', 'A forduló a forrásoldalon Fecha 18 / 21; a DB-ben NULL volt.',
           'from_round', b.old_round,
           'to_round', k.uj_fordulo,
           'evidence_url', k.url,
           'other_sources', f.egyeb_forrasok,
           'old_row', b.old_row),
       now()
  FROM upd u JOIN before b ON b.id = u.id JOIN cls k ON k.match_id = u.id JOIN fix f ON f.match_id = u.id;

-- 3/b forráslink
WITH ins AS (
    INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
    SELECT gen_random_uuid(), k.match_id, 'source', 'Meccs forrása', k.url, s.id, now()
      FROM cls k CROSS JOIN ops.source s
     WHERE k.verdict = 'javítandó' AND s.code = 'research'
    ON CONFLICT (match_id, kind, url, source_id) DO NOTHING
    RETURNING id, match_id, url
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_source_link_add', 'match', i.match_id,
       jsonb_build_object(
           'policy', 'uy-round-label-fill-2026-12-15',
           'batch', 'uy-round-label-fill-2026-12-15',
           'kind', 'source',
           'label', 'Meccs forrása',
           'url', i.url,
           'source_code', 'research',
           'link_id', i.id,
           'evidence', 'FotMob meccsoldal (Round 18 / Round 21), más forrásokkal egyezik'),
       now()
  FROM ins i;
\else
\echo 'DRY-RUN: nincs írás (UPDATE és audit kimarad), a tranzakció ROLLBACK-kel zárul.'
\endif

-- 4. Utóellenőrzés (dry-runban a jelenlegi állapot)
\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM core.match m
         WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
           AND m.round_label IS NULL
           AND m.status <> 'canceled')                              AS fordulo_nelkul_aktiv,
       (SELECT count(*) FROM core.match m
         WHERE m.competition_id = '01a1fb4c-cce7-714b-bfb7-a969244b438a'
           AND m.status <> 'canceled'
           AND m.round_label IS NULL
           AND m.id IN ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a','01a1e9e9-2de6-765d-9cd9-93a19c5eab0b')) AS a_ket_sor_fordulo_nelkul,
       (SELECT count(*) FROM fact.match_link l
         WHERE l.match_id IN ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a','01a1e9e9-2de6-765d-9cd9-93a19c5eab0b')) AS a_ket_sor_linkje,
       (SELECT count(*) FROM core.match_result r
         WHERE r.match_id IN ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a','01a1e9e9-2de6-765d-9cd9-93a19c5eab0b')) AS eredmeny_sor,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.detail->>'batch' = 'uy-round-label-fill-2026-12-15') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif

-- Visszaállítás (kommentből futtatható, maga is idempotens):
--
-- BEGIN;
-- WITH applied AS (
--     SELECT a.subject_id AS match_id,
--            (a.detail->>'from_round') AS old_round,
--            a.created_at
--       FROM ops.audit_event a
--      WHERE a.action = 'match_round_label_fill'
--        AND a.detail->>'policy' = 'uy-round-label-fill-2026-12-15'
--        AND NOT EXISTS (SELECT 1 FROM ops.audit_event r
--                         WHERE r.action = 'match_round_label_fill_rollback'
--                           AND r.subject_id = a.subject_id
--                           AND r.created_at > a.created_at)
-- ), restored AS (
--     UPDATE core.match m SET round_label = b.old_round   -- NULL
--       FROM applied b
--      WHERE m.id = b.match_id AND m.round_label IS DISTINCT FROM b.old_round
--     RETURNING m.id
-- )
-- INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
-- SELECT gen_random_uuid(), 'cli', 'match_round_label_fill_rollback', 'match', r.id,
--        jsonb_build_object('policy', 'uy-round-label-fill-2026-12-15',
--                           'reason', 'rollback: forduló vissza NULL-ra'), now()
--   FROM restored r;
--
-- DELETE FROM fact.match_link
--  WHERE kind = 'source' AND label = 'Meccs forrása'
--    AND match_id IN ('01a1e9e9-2dac-77a0-8ccf-aa8db227594a','01a1e9e9-2de6-765d-9cd9-93a19c5eab0b')
--    AND url IN ('https://www.fotmob.com/matches/plaza-colonia-vs-huracan-fc/b58k59m',
--                'https://www.fotmob.com/matches/rentistas-vs-huracan-fc/awdahrm');
-- COMMIT;
