-- 2026-12-15 — Al Najma duplikátum-párok: a 2 BH-oldali (v1-import) sor
-- archiválása és törlése; a research sorok (SA oldal) maradnak.
--
-- TERV / BIZONYÍTÉK
--   docs/superpowers/plans/2026-12-15-open-decisions-closeout.md
--   - 2026-09-01: BH sor 02:00 (v1-2641152, éjfél-placeholder 00:00Z),
--     SA sor 19:40 (fm:1000018437, 17:40Z, 3. forduló) → a SA sor a valódi.
--   - 2026-09-07: BH sor 14:00 (v1-2619523, date_only, 12:00Z),
--     SA sor 19:20 (fm:1000018443, 17:20Z, 4. forduló) → a SA sor a valódi.
--   - Mindkét párnál azonos verseny, azonos nap, azonos eredmény (1:1, 2:2).
--   - A `dedupe pair` eszköz azonos kickoffot követel, ezért kézi, auditált
--     archiválás kell (ops.dedupe_archive payload + törlés).
--
-- HATÓKÖR
--   A 2 duplikátum-sor archiválása (ops.dedupe_archive) és törlése
--   (core.match + core.match_result CASCADE, ops.publish_gate), a provenance
--   és a meccs-refek átmozgatása a túlélőre (a dedupe merge mintájára).
--   Audit: match_dedupe_merge (policy al-najma-duplicate-2026-12-15).
--   Nem nyúl csapathoz, versenyhez, szezonhoz, eredményhez, egyéb meccshez.
--
-- IDEMPOTENCIA
--   Csak akkor ír, ha mindkét duplikátum-sor létezik. Második futás:
--   0 INSERT, 0 UPDATE, 0 audit.
--
-- KÖTELEZŐ UTÓLÉPÉS (apply után)
--   A túlélő provenance-a bővül (v1-import megfigyelés is), ezért a 2 napra
--   (2026-09-01, 2026-09-07) footballctl reverify kell. A wrapper elvégzi:
--   scripts/archive/2026-12/run-2026-12-15-al-najma-hold.sh --apply
--
-- FUTTATÁS
--   Dry-run:  psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive.sql
--   Élesítés: psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--               -f scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive.sql
--
-- VISSZAÁLLÁS
--   scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive-rollback.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE pairs (
    duplicate_id uuid PRIMARY KEY,
    survivor_id  uuid NOT NULL
) ON COMMIT DROP;

INSERT INTO pairs VALUES
  ('01a26453-8021-7112-9e91-682ab6af1686', '01a21285-abc3-700a-8441-9c4049da7271'),
  ('01a26453-85ff-77da-901f-247f3a7291b5', '01a2125e-f5c7-7719-9c14-92a0328ed016');

-- 0. Őrök.
DO $$
DECLARE
    r record;
    n bigint;
BEGIN
    FOR r IN
        SELECT p.duplicate_id, p.survivor_id,
               d.id AS d_id, s.id AS s_id,
               d.competition_id AS d_comp, s.competition_id AS s_comp,
               d.kickoff_at AS d_kick, s.kickoff_at AS s_kick,
               d.status AS d_status, s.status AS s_status,
               dr.home_ft AS d_hft, dr.away_ft AS d_aft,
               sr.home_ft AS s_hft, sr.away_ft AS s_aft
          FROM pairs p
          LEFT JOIN core.match d ON d.id = p.duplicate_id
          LEFT JOIN core.match s ON s.id = p.survivor_id
          LEFT JOIN core.match_result dr ON dr.match_id = p.duplicate_id
          LEFT JOIN core.match_result sr ON sr.match_id = p.survivor_id
    LOOP
        IF r.d_id IS NULL OR r.s_id IS NULL THEN
            RAISE EXCEPTION 'MEGÁLLVA: hiányzó meccs a párban (%)', r.duplicate_id;
        END IF;
        IF r.d_comp <> r.s_comp THEN
            RAISE EXCEPTION 'MEGÁLLVA: eltérő verseny a párban (%)', r.duplicate_id;
        END IF;
        IF (r.d_kick AT TIME ZONE 'UTC')::date <> (r.s_kick AT TIME ZONE 'UTC')::date THEN
            RAISE EXCEPTION 'MEGÁLLVA: eltérő nap a párban (%)', r.duplicate_id;
        END IF;
        IF r.d_status <> 'finished' OR r.s_status <> 'finished' THEN
            RAISE EXCEPTION 'MEGÁLLVA: nem finished a párban (%)', r.duplicate_id;
        END IF;
        IF r.d_hft IS DISTINCT FROM r.s_hft OR r.d_aft IS DISTINCT FROM r.s_aft THEN
            RAISE EXCEPTION 'MEGÁLLVA: eltérő eredmény a párban (%)', r.duplicate_id;
        END IF;
    END LOOP;
    SELECT count(*) INTO n
      FROM pairs p
      JOIN core.match d ON d.id = p.duplicate_id
      JOIN core.match s ON s.id = p.survivor_id;
    IF n <> 2 THEN
        RAISE EXCEPTION 'MEGÁLLVA: a 2 duplikátum-párból % aktív (talán már archiválva)', n;
    END IF;
END $$;

\echo '--- 0. a párok (elvárt: 2; a duplikátum BH-oldali, a túlélő SA-oldali) ---'
SELECT p.duplicate_id, p.survivor_id,
       to_char(d.kickoff_at, 'YYYY-MM-DD HH24:MI') AS dup_kickoff,
       to_char(s.kickoff_at, 'YYYY-MM-DD HH24:MI') AS surv_kickoff,
       d.status AS dup_status, s.status AS surv_status
  FROM pairs p
  JOIN core.match d ON d.id = p.duplicate_id
  JOIN core.match s ON s.id = p.survivor_id
 ORDER BY d.kickoff_at;

-- 1. Archiválás (teljes sorok + gyerekek JSONB-ben).
INSERT INTO ops.dedupe_archive (id, merged_at, survivor_id, duplicate_id, note, payload)
SELECT gen_random_uuid(), now(), p.survivor_id, p.duplicate_id,
       'Al Najma duplikátum-pár: v1-import (BH) helyőrző sor archiválva, a research (SA) sor marad — policy al-najma-duplicate-2026-12-15',
       jsonb_build_object(
         'match', (SELECT to_jsonb(m) FROM core.match m WHERE m.id = p.duplicate_id),
         'gate', (SELECT coalesce(jsonb_agg(to_jsonb(g)), '[]'::jsonb)
                    FROM ops.publish_gate g WHERE g.match_id = p.duplicate_id),
         'result', (SELECT to_jsonb(rt) FROM core.match_result rt WHERE rt.match_id = p.duplicate_id),
         'provenance', (SELECT coalesce(jsonb_agg(to_jsonb(pv)), '[]'::jsonb)
                          FROM fact.provenance pv
                         WHERE pv.subject_kind = 'match' AND pv.subject_id = p.duplicate_id),
         'source_ref', (SELECT coalesce(jsonb_agg(to_jsonb(rf)), '[]'::jsonb)
                          FROM identity.source_entity_ref rf
                         WHERE rf.entity_kind = 'match' AND rf.entity_id = p.duplicate_id)
       )
  FROM pairs p;

-- 2. Provenance átmozgatás (selected csak akkor, ha a túlélőnél nincs még).
INSERT INTO fact.provenance
  (subject_kind, subject_id, field_key, observation_id, is_selected,
   policy_version, valid_from, valid_to)
SELECT pv.subject_kind, p.survivor_id, pv.field_key, pv.observation_id,
       pv.is_selected AND NOT EXISTS (
           SELECT 1 FROM fact.provenance s
            WHERE s.subject_kind = pv.subject_kind AND s.subject_id = p.survivor_id
              AND s.field_key = pv.field_key AND s.is_selected),
       pv.policy_version, pv.valid_from, pv.valid_to
  FROM pairs p
  JOIN fact.provenance pv
    ON pv.subject_kind = 'match' AND pv.subject_id = p.duplicate_id
ON CONFLICT (subject_kind, subject_id, field_key, observation_id) DO NOTHING;

-- 3. Meccs-szintű forrás-hidak átmozgatása a túlélőre.
UPDATE identity.source_entity_ref rf
   SET entity_id = p.survivor_id
  FROM pairs p
 WHERE rf.entity_kind = 'match' AND rf.entity_id = p.duplicate_id;

-- 4. Hiányzó eredmény pótlása a túlélőnél (ha nincs).
INSERT INTO core.match_result
  (match_id, home_ft, away_ft, home_ht, away_ht, home_et, away_et,
   home_pens, away_pens, decided_by)
SELECT p.survivor_id, r.home_ft, r.away_ft, r.home_ht, r.away_ht, r.home_et,
       r.away_et, r.home_pens, r.away_pens, r.decided_by
  FROM pairs p
  JOIN core.match_result r ON r.match_id = p.duplicate_id
 WHERE NOT EXISTS (SELECT 1 FROM core.match_result s WHERE s.match_id = p.survivor_id)
ON CONFLICT (match_id) DO NOTHING;

-- 5. Audit a túlélőre (a reverify napokkal).
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_dedupe_merge', 'match', p.survivor_id,
       jsonb_build_object('policy', 'al-najma-duplicate-2026-12-15',
                          'duplicate_id', p.duplicate_id,
                          'note', 'Al Najma duplikátum-pár: a v1-import (BH) helyőrző sor archiválva, a research (SA) sor marad',
                          'reverify_day', to_char((d.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD')),
       now()
  FROM pairs p
  JOIN core.match d ON d.id = p.duplicate_id;

-- 6. A duplikátum gyerekeinek és sorának törlése.
DELETE FROM ops.publish_gate g USING pairs p WHERE g.match_id = p.duplicate_id;
DELETE FROM fact.provenance pv USING pairs p
 WHERE pv.subject_kind = 'match' AND pv.subject_id = p.duplicate_id;
DELETE FROM core.match m USING pairs p WHERE m.id = p.duplicate_id;

-- 7. Utóellenőrzés.
\echo '--- 7.1 a duplikátum-sorok (elvárt: 0) ---'
SELECT count(*) AS maradt_duplikatum
  FROM core.match m
 WHERE m.id IN (SELECT duplicate_id FROM pairs);

\echo '--- 7.2 a túlélők (elvárt: 2 meccs, 2-2 ref, provenance > 5) ---'
SELECT m.id, to_char(m.kickoff_at, 'YYYY-MM-DD HH24:MI') AS kickoff,
       (SELECT count(*) FROM identity.source_entity_ref r
         WHERE r.entity_kind = 'match' AND r.entity_id = m.id) AS refek,
       (SELECT count(*) FROM fact.provenance pv
         WHERE pv.subject_kind = 'match' AND pv.subject_id = m.id) AS provenance,
       (SELECT count(*) FROM fact.provenance pv
         WHERE pv.subject_kind = 'match' AND pv.subject_id = m.id AND pv.is_selected) AS selected,
       (SELECT string_agg(DISTINCT g.state, ', ') FROM ops.publish_gate g
         WHERE g.match_id = m.id) AS gate
  FROM pairs p
  JOIN core.match m ON m.id = p.survivor_id
 ORDER BY m.kickoff_at;

\echo '--- 7.3 archivált sorok (elvárt: 2) ---'
SELECT count(*) AS archive_sor
  FROM ops.dedupe_archive
 WHERE note LIKE 'Al Najma duplikátum-pár%';

\echo '--- 7.4 audit a policy-ra ---'
SELECT action, count(*) AS sorok
  FROM ops.audit_event
 WHERE detail->>'policy' = 'al-najma-duplicate-2026-12-15'
 GROUP BY action ORDER BY 1;

\echo '--- 7.5 KÖTELEZŐ UTÓLÉPÉS: footballctl reverify a 2 napra ---'
SELECT 'footballctl reverify --from ' || day || ' --to ' || day AS parancs
  FROM (SELECT DISTINCT (m.kickoff_at AT TIME ZONE 'UTC')::date::text AS day
          FROM pairs p JOIN core.match m ON m.id = p.survivor_id) d
 ORDER BY day;

\if :apply
\echo 'APPLY: COMMIT'
COMMIT;
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
ROLLBACK;
\endif
