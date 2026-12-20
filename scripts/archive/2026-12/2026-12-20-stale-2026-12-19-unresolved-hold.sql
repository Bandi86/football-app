-- 2026-12-20 — 2026-12-19-i két Club Friendly S317 unresolved result hold.
-- Policy: stale-2026-12-19-unresolved-hold-2026-12-20
--
-- HÁTTÉR
--   A 2026-12-19-re ütemezett két klubbarátsági meccs lejárt, de sem
--   hitelesített eredmény, sem halasztás nem igazolható:
--   * Botafogo-PB–Atlético Pernambucano (2026-12-19 18:30Z exact):
--     ge.globo 2026-12-19-i előzetes cikke szerint 15:30 helyi időben
--     (18:30Z) jogo-treino a CT Maravilha do Contorno-ban; több portál
--     (footballinfo, zerozero, ogol, tribuna, jogodehoje) hirdeti a meccset,
--     de a végeredményt egyik forrás sem közli. A meccs lejátszódhatott
--     zárt kapus edzőmeccsen, de hitelesített eredmény nincs.
--   * Democrata SL–América Mineiro (2026-12-19 20:00Z exact):
--     FlashScore/Ogol/ZeroZero/Tribuna/Fichajes/VI és más portálok
--     hirdetik (19 Dec, 20:00-21:00 helyi), de egyik sem közöl eredményt;
--     a mérkőzés eredménye nem hozzáférhető. Nem találunk hitelesített
--     végeredményt.
--   Eredményt nem találunk ki; mindkét meccs S317 (unresolved result)
--   editorial hold alá kerül, a publish gate a withheld állapotot a
--   reverify számolja újra.
--
-- HATÓKÖR
--   ops.editorial_hold (2 sor, reason = 'S317_unresolved_result')
--   ops.audit_event (2 sor, match_editorial_hold, old_row másolattal)
--   A core.match sorok nem változnak (scheduled, exact kickoff).
--
-- IDEMPOTENCIA
--   ON CONFLICT (match_id) DO NOTHING; második futás 0 INSERT, 0 audit.
--
-- FUTTATÁS
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f <ez a fájl>            (dry-run)
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true -f <ez a fájl> (ír)
-- VISSZAÁLLÍTÁS
--   scripts/archive/2026-12/rollback-2026-12-20-stale-2026-12-19-unresolved-hold.sql

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply false
\endif
BEGIN;

CREATE TEMP TABLE target ON COMMIT DROP AS
SELECT v.id AS match_id, v.note, to_jsonb(m) AS old_row
  FROM (VALUES
    ('01a28d24-873e-750e-906a-7dfce1d96b76'::uuid,
     'Botafogo-PB–Atlético Pernambucano Club Friendly (2026-12-19 18:30Z): ge.globo előzetes 2026-12-19, több portál hirdeti (jogo-treino a CT Maravilha do Contorno-ban), de hitelesített végeredményt egyik forrás sem közöl. S317 unresolved result hold.'),
    ('01a28d24-8c60-700e-ade5-3e5e5441f814'::uuid,
     'Democrata SL–América Mineiro Club Friendly (2026-12-19 20:00Z): FlashScore/Ogol/ZeroZero/Tribuna/Fichajes/VI hirdetik, de hitelesített végeredményt egyik forrás sem közöl. S317 unresolved result hold.')
  ) AS v(id, note)
  JOIN core.match m ON m.id = v.id
 WHERE m.status = 'scheduled'
   AND NOT EXISTS (SELECT 1 FROM core.match_result r WHERE r.match_id = m.id)
   AND NOT EXISTS (SELECT 1 FROM ops.editorial_hold h WHERE h.match_id = m.id);

\echo '== CÉL =='
SELECT match_id, old_row->>'kickoff_at' AS kickoff_at, old_row->>'status' AS status FROM target;

\if :apply
WITH ins AS (
    INSERT INTO ops.editorial_hold (match_id, reason, note, created_at)
    SELECT t.match_id, 'S317_unresolved_result', t.note, now()
      FROM target t
    ON CONFLICT (match_id) DO NOTHING
    RETURNING match_id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail, created_at)
SELECT gen_random_uuid(), 'cli', 'match_editorial_hold', 'match', i.match_id,
       jsonb_build_object(
           'policy', 'stale-2026-12-19-unresolved-hold-2026-12-20',
           'batch', 'stale-2026-12-19-unresolved-hold-2026-12-20',
           'reason', 'S317_unresolved_result',
           'evidence', jsonb_build_array(
               'https://ge.globo.com/pb/futebol/times/botafogo-pb/noticia/2026/12/19/botafogo-pb-encara-o-atletico-pe-no-primeiro-jogo-treino-da-pre-temporada.ghtml',
               'https://www.flashscore.com/match/football/america-mineiro-xUT0Bp8o/democrata-sl-0S9IBMrI/',
               'https://www.ogol.com.br/jogo/2026-12-19-democrata-sl-america-mineiro/12938351'),
           'old_row', t.old_row),
       now()
  FROM ins i JOIN target t ON t.match_id = i.match_id;
\else
SELECT 'DRY-RUN: nincs írás (hold és audit kimarad), ROLLBACK' AS uzenet;
\endif

\echo '== UTÓELLENŐRZÉS =='
SELECT (SELECT count(*) FROM ops.editorial_hold h
         WHERE h.match_id IN ('01a28d24-873e-750e-906a-7dfce1d96b76', '01a28d24-8c60-700e-ade5-3e5e5441f814')
           AND h.reason = 'S317_unresolved_result') AS hold_sor,
       (SELECT count(*) FROM ops.audit_event a
         WHERE a.action = 'match_editorial_hold'
           AND a.detail->>'batch' = 'stale-2026-12-19-unresolved-hold-2026-12-20') AS audit_sor;

\if :apply
COMMIT;
\else
ROLLBACK;
\endif
