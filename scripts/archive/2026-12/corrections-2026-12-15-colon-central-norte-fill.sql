-- 2026-12-15 — A valódi 2026-07-12-i Colón – Central Norte (20. forduló,
-- 4:0) Primera Nacional sor pótlása (a 2026-12-13-i import-artefaktum törlése
-- után, ugyanaz a szelet).
--
-- TERVEZÉS / BIZONYÍTÉK
--   docs/decisions/2026-12-15-primera-nacional-colon-central-norte-fill.md
--   - 2026-07-12, Primera Nacional 2026 (Zona A), 20. forduló, Colón 4:0
--     Central Norte (Lago 2, Bonansea 2).
--   - ESPN Deportes meccsoldal (juegoId 401843961) és ESPN fixture-cikk
--     (fecha 20: „Colón 4-0 Ctral. Norte (S)"); El Litoral (15:30 helyi).
--   - Az import-artefaktum (Huracán Ingeniero White – Colón, 2026-07-11,
--     0:2) 2026-12-15-én törölve; ez a valódi 20. fordulós pár.
--
-- HATÓKÖR
--   core.match (1 új sor), core.match_result (1 új sor, 4:0),
--   fact.match_link (2 forrás-link, kind='source'), ops.audit_event (1 sor,
--   action='match_create_fill', a teljes sor + eredmény + linkek JSON-je).
--   A verseny, szezon, csapat, kapu-sor (reverify), provenance nem változik
--   ebben a scriptben.
--
-- IDEMPOTENCIA
--   Ha a természetes kulcsú sor (verseny + szezon + forduló + csapatpár +
--   kezdés) már létezik, a script NOTICE-ot ad és nem ír. Második futás:
--   0 INSERT, 0 audit.
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-colon-central-norte-fill.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-colon-central-norte-fill.sql
--   Utána (a kapu-sor miatt): footballctl reverify --from 2026-07-12 --to 2026-07-12
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-15-colon-central-norte-fill.sql (a berakott sort
--   és a gyerekeit törli; a 2026-12-13-i artefaktum törlése nem áll vissza).

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Konfiguráció
-- ---------------------------------------------------------------------------
CREATE TEMP TABLE cfg ON COMMIT DROP AS
SELECT '01a1fa06-171a-7657-b300-a5232109d2a4'::uuid AS competition_id,   -- Primera Nacional [AR]
       '01a201f3-cf36-71b0-8c39-4dbd1da6fce2'::uuid AS season_id,        -- 2026
       '01a1e9e6-e876-7381-8243-a69d93e74749'::uuid AS home_team_id,     -- Colón (AR)
       '01a20d19-5c1e-74b5-b8de-30e0b2db79b4'::uuid AS away_team_id,     -- Central Norte (AR)
       '20'::text                                     AS round_label,
       '2026-07-12 12:00:00+00'::timestamptz          AS kickoff_at,     -- date_only helyőrző
       'date_only'::text                              AS kickoff_precision,
       'UTC'::text                                    AS competition_timezone,
       4::smallint                                    AS home_ft,
       0::smallint                                    AS away_ft,
       gen_random_uuid()                              AS new_match_id;

CREATE TEMP TABLE state ON COMMIT DROP AS
SELECT EXISTS (
    SELECT 1
      FROM core.match m, cfg c
     WHERE m.competition_id = c.competition_id
       AND m.season_id = c.season_id
       AND m.round_label = c.round_label
       AND m.home_team_id = c.home_team_id
       AND m.away_team_id = c.away_team_id
       AND m.kickoff_at = c.kickoff_at
) AS mar_megvan;

-- ---------------------------------------------------------------------------
-- 1. Őrök (eltérés = hiba, nincs írás)
-- ---------------------------------------------------------------------------
DO $guard$
DECLARE
    n bigint;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM core.competition co JOIN core.country cc ON cc.id = co.country_id, cfg c
         WHERE co.id = c.competition_id AND co.name = 'Primera Nacional' AND cc.code = 'AR'
    ) THEN
        RAISE EXCEPTION 'őr: a verseny Primera Nacional [AR] kell';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM core.season s, cfg c
         WHERE s.id = c.season_id AND s.competition_id = c.competition_id AND s.label = '2026'
    ) THEN
        RAISE EXCEPTION 'őr: a szezon a Primera Nacional 2026 kell';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM core.team t JOIN core.country cc ON cc.id = t.country_id, cfg c
         WHERE t.id = c.home_team_id AND t.name = 'Colón' AND cc.code = 'AR'
    ) THEN
        RAISE EXCEPTION 'őr: a hazai csapat Colón [AR] kell';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM core.team t JOIN core.country cc ON cc.id = t.country_id, cfg c
         WHERE t.id = c.away_team_id AND t.name = 'Central Norte' AND cc.code = 'AR'
    ) THEN
        RAISE EXCEPTION 'őr: a vendég csapat Central Norte [AR] kell';
    END IF;

    -- Ha már megvan a sor: idempotens, nincs teendő.
    IF (SELECT mar_megvan FROM state) THEN
        RAISE NOTICE 'a természetes kulcsú sor már megvan — nincs teendő';
        RETURN;
    END IF;

    -- Duplikátum-védelem: ugyanez a csapatpár a versenyben ±1 hét alatt,
    -- vagy bármely versenyben azon a napon.
    SELECT count(*) INTO n
      FROM core.match m, cfg c
     WHERE m.competition_id = c.competition_id
       AND ((m.home_team_id = c.home_team_id AND m.away_team_id = c.away_team_id)
         OR (m.home_team_id = c.away_team_id AND m.away_team_id = c.home_team_id))
       AND m.kickoff_at::date BETWEEN '2026-07-05' AND '2026-07-19';
    IF n > 0 THEN
        RAISE EXCEPTION 'őr: a csapatpárnak már van meccse a versenyben 2026-07-05..19 között (%)', n;
    END IF;

    SELECT count(*) INTO n
      FROM core.match m, cfg c
     WHERE ((m.home_team_id = c.home_team_id AND m.away_team_id = c.away_team_id)
         OR (m.home_team_id = c.away_team_id AND m.away_team_id = c.home_team_id))
       AND m.kickoff_at::date = '2026-07-12';
    IF n > 0 THEN
        RAISE EXCEPTION 'őr: a csapatpárnak már van meccse 2026-07-12-én bármely versenyben (%)', n;
    END IF;
END
$guard$;

\echo '--- 2. Duplikátum-ellenőrzés (a pótlás előtt) ---'
SELECT (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id
           AND m.round_label = c.round_label AND m.home_team_id = c.home_team_id
           AND m.away_team_id = c.away_team_id AND m.kickoff_at = c.kickoff_at) AS natural_kulcs,
       (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id
           AND ((m.home_team_id = c.home_team_id AND m.away_team_id = c.away_team_id)
             OR (m.home_team_id = c.away_team_id AND m.away_team_id = c.home_team_id))
           AND m.kickoff_at::date BETWEEN '2026-07-05' AND '2026-07-19') AS par_pn_2het,
       (SELECT count(*) FROM core.match m, cfg c
         WHERE ((m.home_team_id = c.home_team_id AND m.away_team_id = c.away_team_id)
             OR (m.home_team_id = c.away_team_id AND m.away_team_id = c.home_team_id))
           AND m.kickoff_at::date = '2026-07-12') AS par_azonos_nap_bárhol,
       (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id) AS pn_2026_elotte;

\echo '--- 3. A pótlandó sor (terv) ---'
SELECT c.new_match_id, co.name AS verseny, s.label AS szezon, c.round_label AS fordulo,
       h.name AS haza, a.name AS vendeg,
       to_char(c.kickoff_at AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') AS kezdes_utc,
       c.kickoff_precision AS prec, c.home_ft || '-' || c.away_ft AS eredmeny
  FROM cfg c
  JOIN core.competition co ON co.id = c.competition_id
  JOIN core.season s ON s.id = c.season_id
  JOIN core.team h ON h.id = c.home_team_id
  JOIN core.team a ON a.id = c.away_team_id;

\echo '--- 4. Kapcsolódó sorok jelenleg (mind 0 kell) ---'
SELECT 'match_link' AS tabla, count(*) FROM fact.match_link l, cfg c WHERE l.match_id = c.new_match_id
UNION ALL SELECT 'provenance', count(*) FROM fact.provenance p, cfg c
    WHERE p.subject_kind = 'match' AND p.subject_id = c.new_match_id
UNION ALL SELECT 'audit (match_create_fill)', count(*) FROM ops.audit_event a
    WHERE a.action = 'match_create_fill'
      AND a.detail->>'policy' = 'primera-nacional-colon-central-norte-fill-2026-12-15';

-- ---------------------------------------------------------------------------
-- 5. ÍRÁS (csak apply=true)
-- ---------------------------------------------------------------------------
\if :apply
WITH cn AS (
    SELECT c.* FROM cfg c WHERE NOT (SELECT mar_megvan FROM state)
), ins AS (
    INSERT INTO core.match (id, competition_id, season_id, round_label,
                            home_team_id, away_team_id, kickoff_at,
                            competition_timezone, status, kickoff_precision,
                            duplicate_placeholder)
    SELECT c.new_match_id, c.competition_id, c.season_id, c.round_label,
           c.home_team_id, c.away_team_id, c.kickoff_at,
           c.competition_timezone, 'finished', c.kickoff_precision, false
      FROM cn c
    RETURNING id
), resc AS (
    INSERT INTO core.match_result (match_id, home_ft, away_ft, validity, decided_by)
    SELECT i.id, c.home_ft, c.away_ft, 'valid', 'ft'
      FROM ins i, cfg c
    RETURNING match_id
), links AS (
    INSERT INTO fact.match_link (id, match_id, kind, label, url, source_id, captured_at)
    SELECT gen_random_uuid(), i.id, 'source', 'Meccs forrása', v.url, src.id, now()
      FROM ins i
      CROSS JOIN (VALUES
          ('https://espndeportes.espn.com/futbol/partido/_/juegoId/401843961/central-norte-colon-santa-fe'),
          ('https://espndeportes.espn.com/futbol/argentina/nota/_/id/16309932/primera-nacional-2026-fixture-fecha-30-resultados-formato-torneo-b-nacional')
      ) v(url)
      CROSS JOIN ops.source src
     WHERE src.code = 'research'
    ON CONFLICT (match_id, kind, url, source_id) DO NOTHING
    RETURNING id, match_id, url
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_create_fill', 'match', i.id,
       jsonb_build_object(
           'policy', 'primera-nacional-colon-central-norte-fill-2026-12-15',
           'batch', 'primera-nacional-colon-central-norte-fill-2026-12-15',
           'reason', 'valódi 20. fordulós Primera Nacional 2026 meccs: Colón 4-0 Central Norte (2026-07-12); az import-artefaktum (Huracán Ingeniero White – Colón) 2026-12-15-én törölve',
           'round_label', c.round_label,
           'evidence', jsonb_build_array(
               'ESPN meccsoldal: Colón SF 4-0 Central Norte, 2026-07-12 (juegoId 401843961)',
               'ESPN fixture-cikk, fecha 20: „Domingo 12 de julio: Colón 4-0 Ctral. Norte (S)"',
               'El Litoral: 2026-07-12, 15:30 helyi, Brigadier Estanislao López'),
           'source', 'research (ESPN/AFA nyomán)',
           'match', (SELECT to_jsonb(m) FROM core.match m WHERE m.id = i.id),
           'result', (SELECT to_jsonb(r) FROM core.match_result r WHERE r.match_id = i.id),
           'links', (SELECT COALESCE(jsonb_agg(jsonb_build_object('id', l.id, 'url', l.url, 'label', l.label)), '[]'::jsonb)
                       FROM fact.match_link l WHERE l.match_id = i.id),
           'artifact_deleted_audit_id', 'f26c2339-958a-4754-8fda-a32b4d43cfca'),
       now()
  FROM ins i, cfg c;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- ---------------------------------------------------------------------------
-- 6. Utóellenőrzés (apply után; dry-runban a jelenlegi állapot)
-- ---------------------------------------------------------------------------
\echo '--- 6.1 a sor a természetes kulcson (dry-run: 0, apply: 1) ---'
SELECT count(*) AS sor
  FROM core.match m, cfg c
 WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id
   AND m.round_label = c.round_label AND m.home_team_id = c.home_team_id
   AND m.away_team_id = c.away_team_id AND m.kickoff_at = c.kickoff_at;

\echo '--- 6.2 a sor és gyerekei (dry-run: 0, apply: 1 / 1 / 2 / 1) ---'
SELECT (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id
           AND m.round_label = c.round_label AND m.home_team_id = c.home_team_id
           AND m.away_team_id = c.away_team_id AND m.kickoff_at = c.kickoff_at) AS sor,
       (SELECT count(*) FROM core.match_result r
         WHERE r.match_id IN (SELECT m.id FROM core.match m, cfg c
                               WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id
                                 AND m.round_label = c.round_label AND m.home_team_id = c.home_team_id
                                 AND m.away_team_id = c.away_team_id AND m.kickoff_at = c.kickoff_at)) AS eredmeny,
       (SELECT count(*) FROM fact.match_link l
         WHERE l.match_id IN (SELECT m.id FROM core.match m, cfg c
                               WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id
                                 AND m.round_label = c.round_label AND m.home_team_id = c.home_team_id
                                 AND m.away_team_id = c.away_team_id AND m.kickoff_at = c.kickoff_at)) AS link,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_create_fill'
           AND a.detail->>'policy' = 'primera-nacional-colon-central-norte-fill-2026-12-15') AS audit;

\echo '--- 6.3 duplikátum a pótlás után (natural 0/1, par_pn 0/1, par_nap 0/1) ---'
SELECT (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id
           AND m.round_label = c.round_label AND m.home_team_id = c.home_team_id
           AND m.away_team_id = c.away_team_id AND m.kickoff_at = c.kickoff_at) AS natural_kulcs,
       (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id
           AND ((m.home_team_id = c.home_team_id AND m.away_team_id = c.away_team_id)
             OR (m.home_team_id = c.away_team_id AND m.away_team_id = c.home_team_id))
           AND m.kickoff_at::date BETWEEN '2026-07-05' AND '2026-07-19') AS par_pn_2het,
       (SELECT count(*) FROM core.match m, cfg c
         WHERE ((m.home_team_id = c.home_team_id AND m.away_team_id = c.away_team_id)
             OR (m.home_team_id = c.away_team_id AND m.away_team_id = c.home_team_id))
           AND m.kickoff_at::date = '2026-07-12') AS par_azonos_nap_bárhol,
       (SELECT count(*) FROM core.match m, cfg c
         WHERE m.competition_id = c.competition_id AND m.season_id = c.season_id) AS pn_2026_utan;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
