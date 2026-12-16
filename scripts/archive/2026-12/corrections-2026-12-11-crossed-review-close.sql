-- 2026-12-11 — A két keresztezett review-név ellenőrzése és lezárása
--
-- MI A PROBLÉMA
-- Két soccerway csapat-rekord neve egymással ellentétesen szerepel:
--   Kt3jc6fh  -> "Germany U19"   (ref: Germany U19 entitás, 149 meccs)
--   6XL3Bqvb  -> "Lithuania U19" (ref: Lithuania U19 entitás, 85 meccs)
-- A 2026-11-17-i observation-láncban mindkét kód mindkét nevet felvette
-- (09:18 magyar, 09:26 és 09:31 angol, ellentétes sorrendben), és a
-- legfrissebb observation mindkét kódra a fordított nevet írja.
--
-- BIZONYÍTÉK (forrás-oldal, 2026-12-11)
-- A két kód ugyanannak a meccsnek a két oldala (2026-11-17 15:00 UTC).
-- A kanonikus mérkőzés-URL a neveket is megadja:
--   https://www.soccerway.com/match/x-Kt3jc6fh/y-6XL3Bqvb/
--     -> https://www.soccerway.com/match/germany-Kt3jc6fh/lithuania-6XL3Bqvb/
-- Tehát Kt3jc6fh = Germany, 6XL3Bqvb = Lithuania. A két ref MA HELYES.
-- A fordított nevek a 09:26/09:31-es observation-ökben hibásak, nem a refek.
--
-- DÖNTÉS
-- Nincs relink: a refek maradnak, a lezárás auditálva rögzíti az ellenőrzést
-- és a bizonyítékot. Így a sor nem marad nyitott kérdés a napi kapunál.
--
-- A NAPI KAPU ÁLLAPOTA
-- `integrity`: "aktív ref összevont entitásra" = 0, `identity crosswalk-check`
-- = "nincs konfliktus", nyitott issue = 0, ezekre a refekre függő review = 0.
--
-- IDEMPOTENCIA
-- Refenként egyszer ír: ha már van ilyen batchű
-- `identity_ref_review_closed` audit, nem ír újra.
--
-- FUTTATÁS
--   Dry-run (alapértelmezett):
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
--       -f scripts/archive/2026-12/corrections-2026-12-11-crossed-review-close.sql
--   Élesítés:
--     psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
--       -f scripts/archive/2026-12/corrections-2026-12-11-crossed-review-close.sql
--
-- VISSZAÁLLÁS
--   A lezárás nem ír a refre, csak auditot. Visszavonás: a két audit sor
--   törlése helyett új `identity_ref_review_closed` sor `decision=reopen`
--   értékkel (a napi kapu a refet ettől nem nézi újra).

\set ON_ERROR_STOP on
\if :{?apply}
\else
    \set apply false
\endif

BEGIN;

CREATE TEMP TABLE close (
    ref_id             uuid PRIMARY KEY,
    source_entity_id   text NOT NULL,
    approved_review_id uuid NOT NULL
) ON COMMIT DROP;

INSERT INTO close VALUES
    ('01a1e8a9-88d0-736e-90d9-3af47ee9295a', 'Kt3jc6fh', '01a1e8a8-5448-75bc-8307-4ba481c55e26'),
    ('01a1e8a9-88d3-76a9-8486-641c4135ef81', '6XL3Bqvb', '01a1e8a8-542c-7285-b942-8a401ee28599');

-- 1. Őr: a lista és a valóság egyezése.
SELECT c.source_entity_id,
       r.status,
       t.name                                            AS cel_entitas,
       coalesce(cc.code, '-')                            AS cel_orszag,
       q.status                                          AS review_status,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'identity_ref_review_closed'
           AND a.subject_id = c.ref_id
           AND a.detail->>'batch' = 'crossed-review-2026-12-11') AS mar_lezart
  FROM close c
  LEFT JOIN identity.source_entity_ref r ON r.id = c.ref_id
  LEFT JOIN core.team t ON t.entity_id = r.entity_id
  LEFT JOIN core.country cc ON cc.id = t.country_id
  LEFT JOIN identity.review_queue q ON q.id = c.approved_review_id
 ORDER BY c.source_entity_id;

-- 2. A döntés rögzítése.
\if :apply
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'identity_ref_review_closed', 'source_entity_ref', r.id,
       jsonb_build_object(
         'batch', 'crossed-review-2026-12-11',
         'decision', 'confirmed',
         'reason', 'A forrás kanonikus mérkőzés-URL-je szerint Kt3jc6fh = Germany, 6XL3Bqvb = Lithuania. A refek helyesek; a 2026-11-17 09:26/09:31-es observation-ök nevei fordítottak.',
         'evidence_url', 'https://www.soccerway.com/match/x-Kt3jc6fh/y-6XL3Bqvb/',
         'canonical_url', 'https://www.soccerway.com/match/germany-Kt3jc6fh/lithuania-6XL3Bqvb/',
         'source_entity_id', c.source_entity_id,
         'approved_review_id', c.approved_review_id,
         'entity_id', r.entity_id,
         'entity_name', t.name,
         'entity_cc', cc.code,
         'observed_names', (SELECT jsonb_agg(jsonb_build_object(
                              'name', o.normalized_payload->>'name',
                              'at', o.observed_at) ORDER BY o.observed_at)
                            FROM stage.observation o
                           WHERE o.entity_kind = 'team'
                             AND o.source_record_key = c.source_entity_id),
         'gate_state', 'integrity: 0 aktív ref összevont entitásra; crosswalk: nincs konfliktus; nyitott issue: 0'),
       now()
  FROM close c
  JOIN identity.source_entity_ref r ON r.id = c.ref_id
  JOIN core.team t ON t.entity_id = r.entity_id
  LEFT JOIN core.country cc ON cc.id = t.country_id
 WHERE r.status = 'active'
   AND NOT EXISTS (SELECT 1 FROM ops.audit_event a
                    WHERE a.action = 'identity_ref_review_closed'
                      AND a.subject_id = c.ref_id
                      AND a.detail->>'batch' = 'crossed-review-2026-12-11');
\else
\echo 'DRY-RUN: nincs írás, a tranzakció ROLLBACK-kel zárul.'
\endif

-- 3. Utóellenőrzés.
SELECT count(*) AS lezart_ref
  FROM ops.audit_event
 WHERE action = 'identity_ref_review_closed'
   AND detail->>'batch' = 'crossed-review-2026-12-11';

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
