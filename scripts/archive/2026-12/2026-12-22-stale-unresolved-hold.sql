-- 2026-12-22 — 11 régi (48h-nél idősebb), lejárt, scheduled, eredmény nélküli sor
-- S317_unresolved_result editorial holdja (a napok lezárásához szükséges konvenció).
--
-- HÁTTÉR
--   A napi JSON-ok 2026-12-22-i újragenerálása után maradt 11 olyan sor, ami
--   48 óránál régebbi, scheduled, és nincs hitelesített eredménye egyik forrásban
--   sem (a forebet napi feed `unknown`-ot ad rájuk, a LiveScore napi feedben
--   nincsenek benne). Ezek apró ligák / barátságos / utánpótlás meccsek:
--     * Dzsibuti Division 1 (4), Mauritius Super League (2), Görög Gamma Ethniki (1),
--       Mauritánia Ligue 1 (2), Anglia PL2 U21 (1), Anglia PL2-ből Norwich U21 (1).
--   A konvenció (S317b, 2026-12-12): nem állítunk hamis postponed-ot és nem
--   találunk ki eredményt; a sornak S317_unresolved_result editorial hold +
--   withheld publish gate jár, és az integritás-riport külön sorban mutatja.
--   A hold nélkül a "lejárt, scheduled, eredmény nélkül" és a nap open_past
--   mutatója őket örökre nyitottként számolná.
--
-- HATÓKÖR
--   ops.editorial_hold (11 sor, reason='S317_unresolved_result')
--   ops.audit_event (11 sor, match_editorial_hold, detail.batch)
--   A core.match sorok nem változnak (status, kickoff, result).
--
-- IDEMPOTENCIA
--   ON CONFLICT (match_id) DO NOTHING; ismételt futás 0 INSERT, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>             (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-22-stale-unresolved-hold.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT m.id AS match_id,
       format('%s–%s (%s, %s, %s): 48 óránál régebbi scheduled, egyik forrás sem közöl hitelesített eredményt (forebet unknown, LiveScore napi feedből hiányzik). S317 unresolved result hold.',
              he.canonical_name, ae.canonical_name, c.name,
              to_char(m.kickoff_at AT TIME ZONE 'Europe/Budapest','YYYY-MM-DD HH24:MI'),
              coalesce(co.code,'?')) AS note,
       to_jsonb(m) AS old_row
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id JOIN core.entity he ON he.id = ht.entity_id
  JOIN core.team at ON at.id = m.away_team_id JOIN core.entity ae ON ae.id = at.entity_id
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country co ON co.id = c.country_id
 WHERE m.id IN (
   '01a298cc-2a00-70ef-9dcb-628614fa9f90','01a298ca-b653-71bd-a1fe-388ea915cc0b',
   '01a298cc-2a6b-746e-b0f3-9fb03edd2640','01a298cc-2af9-71ec-ba6f-22678acfae45',
   '01a298d5-9d2a-778d-bd68-02b2bdcd5298','01a298d5-9d82-73a8-88da-50a2890d326f',
   '01a298d7-6bea-7320-9979-a65830dbb956','01a298de-df96-76fb-a79c-14db8aac1c6e',
   '01a298de-dfec-7023-bd1f-429c22d296b7','01a298e2-a916-73b2-996d-b4d2a533d80b',
   '01a298e2-a984-76d7-b42d-462e3ea9bc93'
 )
   AND m.status = 'scheduled'
   AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
   AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id);

\echo '== CÉL =='
SELECT count(*) AS cel_sor FROM target;

\if :apply
WITH ins AS (
    INSERT INTO ops.editorial_hold (match_id, reason, note, created_at)
    SELECT match_id, 'S317_unresolved_result', note, now() FROM target
    ON CONFLICT (match_id) DO NOTHING
    RETURNING match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_editorial_hold', 'match', i.match_id,
       jsonb_build_object(
           'policy', 'stale-unresolved-hold-2026-12-22',
           'batch', 'stale-unresolved-hold-2026-12-22',
           'reason', 'S317_unresolved_result',
           'old_row', t.old_row),
       now()
  FROM ins i JOIN target t ON t.match_id = i.match_id;
\else
SELECT 'DRY-RUN: nincs írás (hold és audit kimarad), ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
         WHERE h.match_id IN (SELECT match_id FROM target)
           AND h.reason = 'S317_unresolved_result') AS hold_sor,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_editorial_hold'
           AND a.detail->>'batch' = 'stale-unresolved-hold-2026-12-22') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
