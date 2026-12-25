-- 2026-12-25 — research csapat-kulcs névtér javításának adattisztítása
-- Policy: research-team-key-namespace-fix-2026-12-25
--
-- HÁTTÉR
--   A research napi dokumentum egyesített meccsén a csapat-ID-k annak a
--   forrásnak a névteréből jönnek, amelyik az alaprekordot adta; ez nem
--   mindig az `uid` prefixe. Mérve (2026-12-21..24): a `forebet:` uid-ú, más
--   forrással is egyesített 14 meccsből 13 a livescore, 1 az espn névteret
--   használta (pl. forebet:2520669 → livescore:6096 = Avenir de La Marsa,
--   míg a valódi forebet:6096 = Buqa'a Amman). A régi adapter ezért a
--   csapatokat rossz `forebet:<más forrás ID>` kulccsal rögzítette.
--   Ebből 26 hibás team_identity observation keletkezett (a forebet:6096 és
--   forebet:3578 kísérletet a névváltozás-őr eldobta), és a forebet:6096
--   folyamatban lévő review-ja is ebből származik.
--   A kód javítása: `rust/crates/ingest/src/research.rs` `team_source_prefix`.
--
-- HATÓKÖR
--   stage.observation: 26 hibás team_identity sor (archiválva az
--   ops.audit_event.detail.old_observation mezőben);
--   identity.review_queue: 1 pending sor (forebet:6096,
--   foreign_entity_in_domestic_context) → rejected.
--   identity.source_entity_ref, fact.provenance, identity.alias, fact.conflict,
--   ops.validation_finding: 0 hivatkozás ezekre a sorokra (ellenőrizve).
--
-- IDEMPOTENCIA
--   Második futás: 0 cél sor, 0 írás.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>             (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-25-research-team-key-namespace-fix.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE wrong_keys (k text, nm text) ON COMMIT DROP;
INSERT INTO wrong_keys VALUES
  ('forebet:11539', 'Selangor'),
  ('forebet:141637', 'Cong An Ha Noi'),
  ('forebet:189', 'Galatasaray'),
  ('forebet:225140', 'Lozo'),
  ('forebet:225854', 'Mus Spor'),
  ('forebet:227175', 'Otelul Galati'),
  ('forebet:268924', 'Mes Sungun'),
  ('forebet:274012', 'Dynamo de Douala'),
  ('forebet:2849', 'Antalyaspor'),
  ('forebet:350223', 'Team FC'),
  ('forebet:3699', 'Malatya Yesilyurt Belediyespor'),
  ('forebet:391842', 'Aigle Moungo'),
  ('forebet:4039', 'Coton Sport'),
  ('forebet:4040', 'APEJES FC'),
  ('forebet:415348', 'Foolad Novin'),
  ('forebet:4244', 'Waterhouse FC'),
  ('forebet:4309', 'Humble Lions'),
  ('forebet:4348', 'Ismaily SC'),
  ('forebet:4457', 'Kasımpaşa'),
  ('forebet:4556', 'Club Africain'),
  ('forebet:5269', 'CS Universitatea Craiova'),
  ('forebet:7085', 'Orlando Pirates'),
  ('forebet:7099', 'Polokwane City FC'),
  ('forebet:7913', 'Johor Darul Ta''zim FC'),
  ('forebet:8349', 'Da Nang'),
  ('forebet:84729', 'Cercle Mberi Sportif');

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT o.id, to_jsonb(o) AS old_observation
  FROM stage.observation o
  JOIN wrong_keys w
    ON w.k = o.source_record_key
   AND w.nm = o.normalized_payload ->> 'name'
 WHERE o.aspect = 'team_identity';

CREATE TEMP TABLE target_review ON COMMIT DROP AS
SELECT q.id, to_jsonb(q) AS old_review
  FROM identity.review_queue q
 WHERE q.id = '01a2a772-2cd3-770a-b77e-d144434fca47'
   AND q.status = 'pending'
   AND q.source_entity_id = 'forebet:6096'
   AND q.reason = 'foreign_entity_in_domestic_context';

SELECT (SELECT count(*) FROM target) AS cel_observation,
       (SELECT count(*) FROM target_review) AS cel_review;

DO $$
BEGIN
  IF (SELECT count(*) FROM target) NOT IN (0, 26) THEN
    RAISE EXCEPTION 'target observation count % (expected 0 or 26)', (SELECT count(*) FROM target);
  END IF;
END $$;

\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'observation_cleanup', 'observation', t.id,
       jsonb_build_object(
         'policy', 'research-team-key-namespace-fix-2026-12-25',
         'reason', 'egyesített research napi meccs csapat-ID-je más forrás névteréből jött; a forebet:<más forrás ID> kulcs ütközik a valódi forebet csapat-ID-val',
         'old_observation', t.old_observation
       ),
       now()
  FROM target t;

DELETE FROM stage.observation o USING target t WHERE o.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'review_reject', 'review_queue', r.id,
       jsonb_build_object(
         'policy', 'research-team-key-namespace-fix-2026-12-25',
         'reason', 'hibás forebet:6096 kulcs a livescore:6096 ID-ból; a valódi forebet:6096 = Buqa''a Amman (JO)',
         'old_review', r.old_review
       ),
       now()
  FROM target_review r;

UPDATE identity.review_queue q
   SET status = 'rejected',
       decided_by = 'cli',
       decided_at = now(),
       decision_note = 'elutasítva: hibás névtér-kulcs (livescore:6096 = Avenir de La Marsa; a forebet:6096 valójában Buqa''a Amman). A research adapter javítva (team_source_prefix), 2026-12-25.'
  FROM target_review r
 WHERE q.id = r.id;
\else
\echo 'dry-run: nem tortent iras (add -v apply=true)';
\endif
COMMIT;
