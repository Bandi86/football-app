-- 2026-12-16 — AmaZulu–Milford (PSL, 2026-11-28) leállított meccs státusz- és
-- eredmény-javítása.
-- Policy: amazulu-milford-abandoned-2026-12-16
--
-- TÉNY (külső források, 2026-12-16)
--   A 2026-11-28-i, Moses Mabhida Stadion-i AmaZulu–Milford meccset félidőben
--   (Milford 2-0-s vezetésénél) a pálya használhatatlansága miatt leállították;
--   a PSL szabályai szerint a meccset teljes egészében újra kellett játszani
--   (2026-12-09, Chatsworth Stadium, AmaZulu 1-0 Milford — külön sorban).
--   Források: kickoff.com, africasoccer.com, republictimes.co.za,
--   thesouthafrican.com, sabcsport.com, milfordfc.com.
--
-- PROBLÉMA
--   A 2026-11-28-i sor (01a1fc05-...) 'finished' státusszal és 0-2-es
--   'valid' eredménnyel állt; a meccs nem ért véget, a 2-0 a leállításkori
--   állás volt, nem végeredmény. A modellben az 'abandoned' státuszhoz nem
--   tartozik érvényes eredmény-sor (a meglévő 15 abandoned meccs mind
--   eredmény nélküli).
--
-- HATÓKÖR
--   core.match.status ('finished' -> 'abandoned') + core.match_result sor
--   törlése (az old_rows az auditba kerül) + ops.audit_event.
--
-- IDEMPOTENCIA
--   A target csak a 'finished' státuszú, 0-2-es sor; ismételt futás 0 sort ír.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--     -f scripts/archive/2026-12/corrections-2026-12-16-amazulu-milford-abandoned.sql
-- Íráshoz: ugyanez -v apply=true

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id
  FROM core.match m
 WHERE m.id = '01a1fc05-84b4-7396-8157-cdf02bec26c6'
   AND m.status = 'finished';

SELECT count(*) AS cel FROM target;

CREATE TEMP TABLE old_match ON COMMIT DROP AS
SELECT m.id, to_jsonb(m) AS old_row
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target);

CREATE TEMP TABLE old_result ON COMMIT DROP AS
SELECT r.match_id AS id, to_jsonb(r) AS old_row
  FROM core.match_result r
 WHERE r.match_id IN (SELECT id FROM target);

DELETE FROM core.match_result r
 USING target t
 WHERE r.match_id = t.id;

UPDATE core.match m
   SET status = 'abandoned', updated_at = now()
  FROM target t
 WHERE m.id = t.id;

INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_status_fix', 'match', t.id,
       jsonb_build_object(
         'policy', 'amazulu-milford-abandoned-2026-12-16',
         'old_status', 'finished',
         'new_status', 'abandoned',
         'reason', 'A 2026-11-28-i AmaZulu–Milford meccset félidőben (0-2) leállították (pálya használhatatlan, eső); PSL szabály szerint 2026-12-09-én teljes egészében újrarendezték (1-0, külön sor). Források: kickoff.com, africasoccer.com, republictimes.co.za, thesouthafrican.com, sabcsport.com.',
         'old_row', (SELECT old_row FROM old_match WHERE id = t.id),
         'old_result_row', (SELECT old_row FROM old_result WHERE id = t.id)
       ),
       now()
  FROM target t;

SELECT m.id, m.status, (SELECT count(*) FROM core.match_result r WHERE r.match_id = m.id) AS result_rows
  FROM core.match m
 WHERE m.id IN (SELECT id FROM target);

\if :apply
COMMIT;
\else
SELECT 'DRY-RUN: nincs írás, ROLLBACK' AS uzenet;
ROLLBACK;
\endif
