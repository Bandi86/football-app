-- 2026-12-14 — P2 fázis (kicsi oldal + XX ország): csoportlista és merge-előnézet.
--
-- HÁTTÉR
-- A terv (docs/superpowers/plans/2026-12-11-youth-duplicate-merge-order.md)
-- P2 fázisa: azonos nevű + nemű youth duplikátum, ahol a kisebbik oldal
-- 20 meccs alatt van, és az országa XX.
--
-- EREDMÉNY (2026-12-14)
--   21 csoport, mind 2 tagú. Az áldozat országa XX, a túlélőé valódi.
--   A merge-őr ezért mind a 21 csoportot elutasítja: ország-pótlás kell előbb.
--   Előnézet összesen: 78 meccs, 0 lehetséges duplikált meccs, 21 ref,
--   23 alias, 121 szezon-stat, 24 asset.
--
-- OLVASÓ: a szkript nem ír (ROLLBACK).
-- FUTTATÁS: psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
--              -f scripts/archive/2026-12/check-2026-12-14-p2-preview.sql
BEGIN;
CREATE TEMP TABLE pairs (nev text, victim uuid, survivor uuid) ON COMMIT DROP;
INSERT INTO pairs VALUES
 ('Arsenal U19','01a1fc04-f882-77c3-886b-dd83cbb744fe','01a20cb8-1a74-70d9-9960-f3327b84ba09'),
 ('Aston Villa U19','01a1fc04-f8dd-7002-99ad-b731d0c51ffa','01a20cb8-1ad3-70e7-8093-a42e5298870a'),
 ('Bodø/Glimt U19','01a1fc04-f7cd-72e6-b883-bfe1cc9a9101','01a20cb8-1b71-760f-8822-87e066de71fa'),
 ('Chelsea U19','01a20cc5-8517-7189-9681-f3a3bd4f9909','01a259d5-1662-7260-81b4-f76ee7a6bfbe'),
 ('Dinamo Tbilisi U19','01a1fc05-1325-7290-a932-161980c0e432','01a25980-1815-7480-8d79-ed5c511ae635'),
 ('Ecuador U17','01a201f5-0efe-7078-be93-84c0cabc485f','01a1f398-e4a1-7580-88e7-f0ac3a04a1d4'),
 ('Galatasaray U19','01a1fc04-f995-73d1-9b06-b1eb3fe88497','01a20cb8-1e3e-7112-bd40-668f7b742ce1'),
 ('Genk U19','01a20cc9-183a-753c-bd2a-d7bca2dd8322','01a259d5-392f-7442-b998-fd5bfe7b4c8d'),
 ('Kuwait U23','01a21208-f7a0-74ca-a2be-b84d98ddee95','01a1e8a9-8877-72de-80e8-25debce863b2'),
 ('Liverpool U19','01a1fc05-16ff-73ec-bee6-b40717fc3aa7','01a25980-2d55-762d-9192-e22f3e2ce3b1'),
 ('Luxembourg U19','01a22601-d9f6-7525-ae73-8b63ed387cdc','01a1e8a9-88d6-73b6-8573-bfce6c0e7126'),
 ('Maccabi Tel Aviv U19','01a1fc05-15ba-7458-849b-5829384e7932','01a255f3-3027-73f4-a604-85de9db91c62'),
 ('Manchester City U19','01a1fc04-f8af-748a-a209-ddb6a40aaf14','01a20cb8-202f-71dc-94fd-4e0b789ed562'),
 ('Mozambique U17','01a1fa03-eb1d-74a7-b914-1581328d856c','01a26036-6512-7406-9d32-e66c590143dd'),
 ('Qatar U17','01a201f5-0d9f-7220-af1b-ae36ead5b779','01a1f398-e49e-71c2-8d1f-1c0192a26933'),
 ('Real Betis U19','01a1fc04-fa1e-77b8-b954-5c5ff6eb7e62','01a255e3-b6f3-74d6-85e3-452bbbd65479'),
 ('Salzburg U19','01a1fc05-155c-71cb-b611-dfec1452e46c','01a25980-2b7d-7683-a79d-778f8ca91a99'),
 ('Shakhtar Donetsk U19','01a1fc05-1878-7296-837e-dc25e1a8c8dd','01a255ef-7485-7272-ae0a-f77fd56a347c'),
 ('Slovan Bratislava U19','01a1fc04-f937-7239-a7b8-b050f7b0087c','01a20cb8-2205-70aa-88af-af06b6eb431d'),
 ('Valletta U19','01a20dae-b397-7322-8a31-1ad21f01df93','01a259d5-48ed-7528-abd4-7c6aa6068080'),
 ('Žilina U19','01a20cc5-88fb-7440-a767-8b96b0bf0c12','01a255fa-ae72-7658-9f78-008dfde16dd3');

SELECT p.nev,
       vdt.id AS victim_team,
       sdt.id AS survivor_team,
       (SELECT count(*) FROM core.match m WHERE m.home_team_id=vdt.id OR m.away_team_id=vdt.id) AS meccs,
       (SELECT count(*) FROM core.match d
         WHERE (d.home_team_id=vdt.id OR d.away_team_id=vdt.id)
           AND EXISTS (SELECT 1 FROM core.match s
                        WHERE s.id<>d.id AND s.competition_id=d.competition_id
                          AND s.season_id=d.season_id AND s.kickoff_at=d.kickoff_at
                          AND s.home_team_id = CASE WHEN d.home_team_id=vdt.id THEN sdt.id ELSE d.home_team_id END
                          AND s.away_team_id = CASE WHEN d.away_team_id=vdt.id THEN sdt.id ELSE d.away_team_id END)) AS dupl_meccs,
       (SELECT count(*) FROM identity.alias a WHERE a.entity_id=p.victim) AS alias,
       (SELECT count(*) FROM identity.source_entity_ref r WHERE r.entity_id=p.victim AND r.status='active') AS ref,
       (SELECT count(*) FROM core.standing st WHERE st.team_id=vdt.id) AS tabella,
       (SELECT count(*) FROM fact.season_team_stats f WHERE f.team_id=vdt.id) AS szezon_stat,
       (SELECT count(*) FROM ops.asset a2 WHERE a2.entity_kind='team' AND a2.entity_id=p.victim) AS asset
  FROM pairs p
  JOIN core.team vdt ON vdt.entity_id=p.victim
  JOIN core.team sdt ON sdt.entity_id=p.survivor
 ORDER BY p.nev;
ROLLBACK;
