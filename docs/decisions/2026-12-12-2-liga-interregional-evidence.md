# 2. Liga Interregional — ál-párosítás bizonyíték-jelentés (2026-12-12)

## Kötelező kiindulás
- Competition: `01a24649-466d-7190-846c-9e6525212421` (`2. Liga Interregional`, CH)
- Hiteles referencia: https://www.footstats.ch/de/leagues/la-2-liga-interregional/ (5 csoport × 14 csapat, 2026/27)
- Referencia élcsapatok: Stade-Lausanne-Ouchy SA II (25p), Champagne Sports I (30p), Zürich City SC (32p), Rotkreuz (26p), Seefeld ZH (37p)
- API/DDB tabella ezzel szemben 79 csapatot mutat, élén `Schaffhausen`, `Cham`, `Biel/Bienne` — ezek senior vagy más ligás entitások.

## Mért DB állapot
- 3 120 meccs 2012–2027; 2026-ban 388 meccs (302 v1t-refű hazai csapattal + 86 modern provider-refű hazai csapattal = 388).
- 2026 home csapatok: 62 v1t-* ref (régi Interregional) + 17 modern ref (livescore:/fm:/espn:) csapat.
- A 17 modern ref csapat: Schaffhausen (9), Cham (8), Old Boys (7), Bellinzona (6), Young Boys (5), FC Grand-Saconnex (5), Lugano (5), Luzern (5), Pully Football (5), Rotkreuz (5), Seuzach (5), Breitenrain (4), Paradiso (4), Basel (4), Bulle (3), Bavois (3), Biel/Bienne (3).
- Ezen csapatok 2026-ban MÁS svájci versenyekben is szerepelnek: Super League, Challenge League, Promotion League, 1. Liga Classic.
- **Kulcspélda:** `Stade-Lausanne-Ouchy` 10 Challenge League + 3 „2. Liga Interregional” meccset tartalmaz. A footstats szerint az Interregionalban a **Stade-Lausanne-Ouchy SA II** (tartalék) játszik — a v2 egyetlen senior entitásba olvadt a kettő. Ugyanígy `Schaffhausen` (footstats: FC Schaffhausen **2**), `Yverdon Sport` (footstats: Yverdon Sport FC **II**).

## Provenance (nem találgatás)
- Minden meccs `v1-import` forrásból származik (`ops.source 01a1e9cc-…`), a nyers observation `competition.name = "2. Liga Interregional"`, `country_code=CH`.
- A gyanús meccsek norvég forrás-azonosítója is `v1t-<id>` (pl. Rorschach–Schaffhausen 2026-08-22: `v1t-3083` vs `v1t-5961`) — tehát **a forrás maga** nevezte ki őket Interregionalnak.
- Következtetés: a hiba gyökere a **csapat-entitások összevonása** (tartalék/senior II./2. csapatok egy entitás alatt) és az **5 csoport egyetlen versenybe történő összeolvasztása**, NEM egy másik versenybe történt mechanikus át-import.

## Mechanikus átvezetés TILTOTT
- Nincs reviewed v2 partner a tartalékcsapatokhoz (pl. nincs külön `Stade-Lausanne-Ouchy II` entitás).
- A `Challenge League` (CH, `01a1f7a8-…`) senior csapatokat tartalmaz (Aarau, Wil, Xamax, Stade Nyonnais) — oda a tartalék meccseket átirányítani adatvesztés és ál-párosítás lenne.
- A `Promotion League` (CH, `01a1fa06-…`) és `1. Liga Classic` (CH, `01a2462e-…`) szintén külön entitások, de a footstats szerint a gyanús meccsek többsége valójában a 2. Liga Interregional 5 csoportjába tartozik.
- Ezért: **SKIP_AMBIGUOUS / pending review**, nem move/merge. A user kemény szabálya: bizonytalan esetben nem automatikus move/merge.

## Konkrét gyanús meccs-ID-k (első 20, 2026)
```
01a24b41-3481-7615-a55d-616f9d03507e  2026-08-22  Rorschach – Schaffhausen
01a24b41-554b-768f-847f-22a84f220ac5  2026-08-23  Cham – Red Star Zürich
01a24649-d59d-7142-b571-f176444ac7e1  2026-08-29  Rotkreuz – Cham
01a24b41-80c0-760c-b728-fd3fb722abb5  2026-09-05  Schaffhausen – FC Linth 04
01a24b41-9ed1-7331-803e-042721ff160c  2026-09-06  Cham – Höngg
01a24b41-9f31-7125-93d8-bcd7bde6d924  2026-09-06  Altstätten – Schaffhausen
01a25f3f-ade1-735f-a391-7905d2067fc2  2026-09-12  Luzern – Biel/Bienne
01a24b41-adfb-745b-93ba-c23206d7cd5a  2026-09-12  Ibach – Cham
01a25f3f-d75c-72b8-b095-5ebf758084cc  2026-09-19  Cham – Brühl
01a25f3f-c3f8-7738-8bb5-2d2136d89bf9  2026-09-19  Breitenrain – Biel/Bienne
01a24b41-f0eb-71f3-92d2-25cd6f2562b1  2026-09-20  Cham – Malcantone
01a24b41-f143-754b-9708-f3f43c579f08  2026-09-25  Emmen – Cham
01a25f40-194d-7001-b040-1a35ff915218  2026-09-26  Lugano – Cham
01a25f40-0779-73f6-9643-266915359348  2026-09-26  Young Boys – Basel
01a24b42-05f1-71ed-8958-cf03cbd761c9  2026-09-26  Dardania St. Gallen – Schaffhausen
01a24b42-25fb-7210-9fc5-05c7838db6ea  2026-10-04  Cham – Goldau
01a25f40-5fb4-703d-b709-0124bf7e6608  2026-10-10  Luzern – Schaffhausen
01a25f40-6daa-73fa-b18c-e9c385efcc50  2026-10-10  Young Boys – Cham
01a25f40-74b7-7328-b928-c553f1887175  2026-10-11  Biel/Bienne – Basel
01a25f40-2e4a-7119-96ab-c48bbfe6919e  2026-10-03  Cham – Bulle
```
(Teljes lista: a `2. Liga Interregional` 2026-os meccsei közül azok, ahol a hazai csapatnak modern provider-refje van: 86 meccs 2026-ban; 2027-ben további 206 hasonló.)

## Mi hiányzik a biztonságos javításhoz
1. Külön v2 csapat-entitások a tartalékcsapatoknak (SLO II, Schaffhausen 2, Yverdon II stb.), reviewed alias/country kontextussal — jelenleg nincsenek.
2. reviewed csoport→entitás leképezés (az 5 footstats csoport jelenleg egy v2 entitásban van).
3. A v1 forrás saját tournament-kódja a gyanús meccsekhez (a v1 dump már törölve van; a jelenlegi v2 observation csak a verseny NEVÉT és `v1t-` csapatID-kat hordoz).

**Döntés: NEM javítottam. Dokumentált SKIP_AMBIGUOUS.** V1 törlés továbbra is tiltott; a két backup érintetlen.
