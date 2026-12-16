-- 2026-12-12 — Dry-run ellenőrzés a LaLiga 2-es duplikátumokra.
-- CSAK OLVAS: SELECT-ek, nincs írás, nincs tranzakció-változás.
--
-- 2026-12-13: a lista 13 -> 12 sor (11 Primera B [CL] + 1 Primera Nacional [AR]).
--   Kivéve: 01a24afd-96f1-71a5-8284-ba9549028dc1 (2026-07-12 Linares - Colchagua):
--   nincs párja, a survivor id nem létezik, és nincs CL-meccs aznap.
--   A 96ef [AR] pár 2026-12-12 10:33-kor már archivalva (innen: no-op).
--
-- Futtatás:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -P pager=off \
--     -f scripts/archive/2026-12/check-2026-12-12-laliga2-cl-ar-dedupe.sql

\set ON_ERROR_STOP on

CREATE TEMP TABLE chk (
    dup_id      uuid PRIMARY KEY,
    surv_id     uuid NOT NULL,
    surv_comp   text NOT NULL
);

INSERT INTO chk (dup_id, surv_id, surv_comp) VALUES
    ('01a24afd-8d44-720d-b9f7-274099a53455','01a1e9e9-2d3f-73a7-8ad6-7d4f1af0e278','Primera B'),
    ('01a24afd-8dbb-744b-9ad2-3b25f6154e49','01a1e9e9-2d40-7337-a1dd-87572538270b','Primera B'),
    ('01a24afd-8dda-7194-904d-bd7e9846b02b','01a1e9e9-2d40-7337-a1dd-8758ebddf448','Primera B'),
    ('01a24afd-8e89-73a9-af2f-f17b66621527','01a1e9e9-2d41-72e9-bbe6-9302bcdff4bc','Primera B'),
    ('01a24afd-8eff-747a-ae15-731ba759eee6','01a1e9e9-2d42-75a4-b9d2-2d85516c7784','Primera B'),
    ('01a24afd-9045-7438-a462-30946bacd3d9','01a1e9e9-2d44-7403-be2d-0af23954a62f','Primera B'),
    ('01a24afd-9493-705b-bff4-5df5925c35ee','01a1e9e9-2d44-7403-be2d-0af4145c873c','Primera B'),
    ('01a24afd-9617-7664-9482-7d6233dcdc90','01a1e9e9-2d47-7648-b5ab-416c920f71a4','Primera B'),
    ('01a24afd-967c-763b-b153-3c720cb6e25f','01a1e9e9-2d49-7384-a91c-5efd568d5bf3','Primera B'),
    ('01a24afd-96a4-71ca-a855-e4057c76eb30','01a1e9e9-2d4b-77af-a8be-c64f65212add','Primera B'),
    ('01a24afd-96a8-736f-b88b-0d5539836b91','01a1e9e9-2d4d-73c7-a687-44304522ab01','Primera B'),
    ('01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa','01a1e9e9-2d4f-76da-ad8a-e438cde112f2','Primera Nacional');

-- 1. Páronkénti kép: létezik-e mindkét sor, egyezik-e a kickoff, a csapatpár,
--    az eredmény, és a helyes versenyben van-e a survivor.
SELECT c.dup_id, c.surv_comp,
       dm.id IS NOT NULL                                          AS dup_letezik,
       sm.id IS NOT NULL                                          AS surv_letezik,
       dc.name                                                    AS dup_comp,
       sc.name                                                    AS surv_comp_actual,
       (dm.kickoff_at = sm.kickoff_at)                            AS kickoff_egyezik,
       (dm.home_team_id = sm.home_team_id
        AND dm.away_team_id = sm.away_team_id)                    AS csapat_egyezik,
       (dr.home_ft IS NOT DISTINCT FROM sr.home_ft
        AND dr.away_ft IS NOT DISTINCT FROM sr.away_ft)           AS eredmeny_egyezik,
       dm.status                                                  AS dup_status,
       sm.status                                                  AS surv_status,
       EXISTS (SELECT 1 FROM ops.dedupe_archive a WHERE a.duplicate_id = c.dup_id) AS mar_archivalt
  FROM chk c
  LEFT JOIN core.match dm       ON dm.id = c.dup_id
  LEFT JOIN core.match sm       ON sm.id = c.surv_id
  LEFT JOIN core.competition dc ON dc.id = dm.competition_id
  LEFT JOIN core.competition sc ON sc.id = sm.competition_id
  LEFT JOIN core.match_result dr ON dr.match_id = c.dup_id
  LEFT JOIN core.match_result sr ON sr.match_id = c.surv_id
 ORDER BY c.dup_id;

-- 2. Összesítő. A már archivalt párok (a duplikátum törölve) nem számítanak
--    hibának: külön oszlopban látszanak.
SELECT count(*)                                                            AS parok,
       count(*) FILTER (WHERE (dm.id IS NULL OR sm.id IS NULL)
                          AND NOT EXISTS (SELECT 1 FROM ops.dedupe_archive a
                                           WHERE a.duplicate_id = c.dup_id)) AS hianyzo_sor,
       count(*) FILTER (WHERE dc.name <> 'LaLiga 2')                       AS dup_nem_laliga2,
       count(*) FILTER (WHERE sc.name <> c.surv_comp)                      AS surv_rossz_verseny,
       count(*) FILTER (WHERE dm.kickoff_at <> sm.kickoff_at)              AS kickoff_elteres,
       count(*) FILTER (WHERE dm.home_team_id <> sm.home_team_id
                           OR dm.away_team_id <> sm.away_team_id)          AS csapat_elteres,
       count(*) FILTER (WHERE (dr.home_ft IS DISTINCT FROM sr.home_ft
                           OR dr.away_ft IS DISTINCT FROM sr.away_ft)
                          AND NOT EXISTS (SELECT 1 FROM ops.dedupe_archive a
                                           WHERE a.duplicate_id = c.dup_id)) AS eredmeny_elteres,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM ops.dedupe_archive a
                                       WHERE a.duplicate_id = c.dup_id))   AS mar_archivalt
  FROM chk c
  LEFT JOIN core.match dm       ON dm.id = c.dup_id
  LEFT JOIN core.match sm       ON sm.id = c.surv_id
  LEFT JOIN core.competition dc ON dc.id = dm.competition_id
  LEFT JOIN core.competition sc ON sc.id = sm.competition_id
  LEFT JOIN core.match_result dr ON dr.match_id = c.dup_id
  LEFT JOIN core.match_result sr ON sr.match_id = c.surv_id;

-- 3. Lánc-ellenőrzés: egyik survivor sem duplikátum a listán.
SELECT count(*) AS survivor_is_duplicate
  FROM chk c WHERE c.surv_id IN (SELECT dup_id FROM chk);

-- 4. A kivett 96f1 sor ellenőrzése: 2026-07-12-én nincs Linares/Colchagua meccs
--    a Primera B [CL]-ben (elvárt: 0), ezért nincs párja.
SELECT count(*) AS nincs_cl_par
  FROM core.match m
  JOIN core.competition c ON c.id = m.competition_id
  LEFT JOIN core.country cc ON cc.id = c.country_id
  JOIN core.team h ON h.id = m.home_team_id
  JOIN core.team a ON a.id = m.away_team_id
 WHERE cc.code = 'CL'
   AND m.kickoff_at::date = DATE '2026-07-12'
   AND ((h.name ILIKE 'Linares%' AND a.name ILIKE 'Colchagua%')
     OR (h.name ILIKE 'Colchagua%' AND a.name ILIKE 'Linares%'));
