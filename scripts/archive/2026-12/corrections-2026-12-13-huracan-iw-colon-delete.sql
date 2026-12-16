-- 2026-12-13 — A 2026-07-11-i Huracán Ingeniero White – Colón sor törlése
-- (import-artefaktum, nem valódi Primera Nacional fixture).
--
-- TERV / BIZONYÍTÉK
--   docs/superpowers/plans/2026-12-13-laliga2-huracan-iw-colon-decision.md
--   - A Primera Nacional 2026 36 csapata között nincs Huracán Ingeniero White.
--   - A 20. fordulóban Colón a Central Norte ellen játszott (2026-07-12, 4:0).
--   - A sor a v1-importból jött (fixture-1.0), a LaLiga 2-es párja 2026-12-12-én
--     már archiváltan törölve; mindkettő ugyanazt a 0:2-t hordozta.
--
-- HATÓKÖR
--   1 meccssor + a gyerekei: core.match_result (CASCADE), ops.publish_gate,
--   fact.provenance, identity.source_entity_ref (lezáras: 'rejected').
--   Nem nyúl csapathoz, versenyhez, szezonhoz, archívumhoz, kapu-állapothoz.
--
-- ŐRÖK (a törlés előtt; eltérés = hiba, nincs írás)
--   status = 'finished', kickoff 2026-07-11, precision 'date_only',
--   home = Huracán Ingeniero White, away = Colón,
--   verseny = Primera Nacional, eredmény 0:2,
--   nincs statisztika, odds, insight, link, jegyzet, predikció.
--
-- IDEMPOTENCIA
--   Ha a sor már nincs meg, a script nem ír semmit (a guard visszatér).
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-13-huracan-iw-colon-delete.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-13-huracan-iw-colon-delete.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/rollback-2026-12-13-huracan-iw-colon-delete.sql
--   (a teljes sor a ops.audit_event.detail JSON-jéből áll vissza)

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Őrök
-- ---------------------------------------------------------------------------
DO $guard$
DECLARE
    m record;
    r record;
    v_comp text;
BEGIN
    SELECT status, kickoff_at, kickoff_precision, home_team_id, away_team_id, competition_id
      INTO m
      FROM core.match
     WHERE id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';
    IF NOT FOUND THEN
        RAISE NOTICE 'a sor már nincs meg — nincs teendő';
        RETURN;
    END IF;

    IF m.status <> 'finished' THEN
        RAISE EXCEPTION 'őr: a status finished kell, de %', m.status;
    END IF;
    IF m.kickoff_precision <> 'date_only' THEN
        RAISE EXCEPTION 'őr: a kickoff_precision date_only kell, de %', m.kickoff_precision;
    END IF;
    IF m.kickoff_at::date <> DATE '2026-07-11' THEN
        RAISE EXCEPTION 'őr: a kickoff nap 2026-07-11 kell, de %', m.kickoff_at;
    END IF;

    SELECT c.name INTO v_comp FROM core.competition c WHERE c.id = m.competition_id;
    IF v_comp <> 'Primera Nacional' THEN
        RAISE EXCEPTION 'őr: a verseny Primera Nacional kell, de %', v_comp;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM core.team h, core.team a
         WHERE h.id = m.home_team_id AND a.id = m.away_team_id
           AND h.name = 'Huracán Ingeniero White' AND a.name = 'Colón'
    ) THEN
        RAISE EXCEPTION 'őr: a csapatpár Huracán Ingeniero White – Colón kell';
    END IF;

    SELECT home_ft, away_ft INTO r FROM core.match_result
     WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';
    IF NOT FOUND OR r.home_ft <> 0 OR r.away_ft <> 2 THEN
        RAISE EXCEPTION 'őr: az eredmény 0:2 kell';
    END IF;

    IF EXISTS (SELECT 1 FROM fact.match_stats WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2')
       OR EXISTS (SELECT 1 FROM fact.odds_snapshot WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2')
       OR EXISTS (SELECT 1 FROM fact.match_insight WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2')
       OR EXISTS (SELECT 1 FROM fact.match_link WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2')
       OR EXISTS (SELECT 1 FROM analytics.prediction WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2')
       OR EXISTS (SELECT 1 FROM ops.match_note WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2')
    THEN
        RAISE EXCEPTION 'őr: a sornak van statisztikája/oddsa/insightja/linkje/jegyzete — kézi döntés kell';
    END IF;
END
$guard$;

-- ---------------------------------------------------------------------------
-- 1. Archívum + audit: a teljes sor JSON-ben (ez a visszaállítás alapja)
-- ---------------------------------------------------------------------------
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), 'cli', 'match_delete_artifact', 'match', m.id,
       jsonb_build_object(
           'policy', 'laliga2-huracan-iw-colon-delete-2026-12-13',
           'reason', 'nincs ilyen Primera Nacional fixture: a 20. fordulóban Colón–Central Norte 4:0 volt (2026-07-12)',
           'evidence', jsonb_build_array(
               'ESPN/AFA fecha 20: Colón 4-0 Central Norte (2026-07-12)',
               'Primera Nacional 2026 Zona A: 18 csapat, Huracán Ingeniero White nincs köztük',
               'a LaLiga 2-es pár 2026-12-12-én archiváltan törölve, ugyanezzel a 0:2-vel'),
           'source_entity_refs', (SELECT COALESCE(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
                                    FROM identity.source_entity_ref r
                                   WHERE r.entity_kind = 'match' AND r.entity_id = m.id),
           'match', to_jsonb(m),
           'result', (SELECT to_jsonb(x) FROM core.match_result x WHERE x.match_id = m.id),
           'gate', (SELECT COALESCE(jsonb_agg(to_jsonb(g)), '[]'::jsonb)
                      FROM ops.publish_gate g WHERE g.match_id = m.id),
           'provenance', (SELECT COALESCE(jsonb_agg(to_jsonb(p)), '[]'::jsonb)
                            FROM fact.provenance p
                           WHERE p.subject_kind = 'match' AND p.subject_id = m.id)
       )
  FROM core.match m
 WHERE m.id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
   AND NOT EXISTS (
       SELECT 1 FROM ops.audit_event a
        WHERE a.subject_kind = 'match'
          AND a.subject_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
          AND a.action = 'match_delete_artifact'
   );

-- ---------------------------------------------------------------------------
-- 2. Forrás-hidak lezárása (aktív híd nem mutathat törölt meccsre)
-- ---------------------------------------------------------------------------
UPDATE identity.source_entity_ref
   SET status = 'rejected'
 WHERE entity_kind = 'match'
   AND entity_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
   AND status = 'active';

-- ---------------------------------------------------------------------------
-- 3. Gyereksorok törlése (a publish_gate NEM kaszkádol)
-- ---------------------------------------------------------------------------
DELETE FROM ops.publish_gate
 WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';

DELETE FROM fact.provenance
 WHERE subject_kind = 'match'
   AND subject_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';

-- ---------------------------------------------------------------------------
-- 4. A sor törlése (a match_result CASCADE)
-- ---------------------------------------------------------------------------
DELETE FROM core.match
 WHERE id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';

-- ---------------------------------------------------------------------------
-- 5. Utóellenőrzés
-- ---------------------------------------------------------------------------
\echo '--- 5.1 a sor már nem létezik (0 kell) ---'
SELECT count(*) AS sor FROM core.match
 WHERE id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2';

\echo '--- 5.2 nincs maradék gyerek (mind 0 kell) ---'
SELECT 'match_result' AS tabla, count(*) FROM core.match_result
        WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
UNION ALL SELECT 'publish_gate', count(*) FROM ops.publish_gate
        WHERE match_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
UNION ALL SELECT 'provenance', count(*) FROM fact.provenance
        WHERE subject_kind = 'match' AND subject_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
UNION ALL SELECT 'active_ref', count(*) FROM identity.source_entity_ref
        WHERE entity_kind = 'match' AND entity_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
          AND status = 'active';

\echo '--- 5.3 audit-esemény megvan (1 kell) ---'
SELECT count(*) AS audit FROM ops.audit_event
 WHERE subject_kind = 'match'
   AND subject_id = '01a1e9e9-2d4f-76da-ad8a-e438cde112f2'
   AND action = 'match_delete_artifact';

\echo '--- 5.4 Huracán Ingeniero White Primera Nacional sorai (0 kell) ---'
SELECT count(*) AS pn_sorok
  FROM core.match m
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
  JOIN core.competition c ON c.id = m.competition_id
 WHERE c.name = 'Primera Nacional'
   AND (h.name = 'Huracán Ingeniero White' OR a.name = 'Huracán Ingeniero White');

\echo '--- 5.5 összes meccs (változás: -1 a törlés előtti értékhez képest) ---'
SELECT count(*) AS meccsek FROM core.match;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
