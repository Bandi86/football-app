# Checkpoint — 2026-12-13

## Induló állapot

- Függő identity review: **158** (a 2026-12-12-i S314–S324 kör után).
- Understat archívum: **401 048 shot / 15 935 meccs / 6 325 játékos**.
- `failed job`: 0; integritás 2026-07…2027-02: **OK — de ADATHIÁNY**.
- Cél: a review-queue biztonságosan lezárható sorainak rendezése, találgatás nélkül.

## S325 — ország-kontextusos review-tisztítás

- [x] **8 U17-válogatott XX-duplikátuma** összevonva a valós országú entitásba
      (Argentina, Brazil, Japan, Mali, Morocco, Senegal, Spain, Venezuela),
      majd a 8 review-sor jóváhagyva.
- [x] **9 ország-ütközéses sor** a forrás-meccs versenye alapján feloldva:
      Al Ahli → SA, Aris → GR, Excelsior → NL, Independiente → AR,
      Las Palmas → ES, Mirandés → ES, Rangers → GB, River Plate → AR,
      Sol de América → PY.
- [x] **2 ázsiai klub** (Al Jazira Club, Al Wahda FC) az AE-entitásra linkelve.
- [x] Függő review: **73 → 54**.

## S326 — ugyanaz-a-klub variánsok és egyértelmű elutasítások

- [x] **12 ugyanaz-a-klub névvariáns** linkelve: K. Beerschot VAC,
      Brackley Town Saints, Cape Verde Islands, Enosis Neon Paralimni,
      FC Jazz Pori, Kyoto Sangyo, Golden Arrows, Pershore Town,
      Bragantino (női), Deportivo San Pedro, PKR Svay Rieng,
      Young Boys Bern II.
- [x] **16 egyértelműen külön korosztály/tartalék/válogatott sor** elutasítva
      (U16/U17/U18/U19/U20/U23, II, A', nemzeti válogatott vs klub).
- [x] **9 további ugyanaz-a-klub variáns**: Bohemians Praha 1905 →
      Bohemians 1905, CSKA Sofia II → PFC CSKA Sofia II, Defensores de
      Belgrano → CA Defensores de Belgrano, FC Reipas Lahti → FC Reipas
      Lahti (old), FK Rad Beograd → Rad Beograd, Shanghai Port FC →
      Shanghai Port, SV Josko Ried → Ried, Talleres de Remedios →
      Talleres Remedios, UD Las Palmas → Las Palmas (ES).
- [x] Függő review: **54 → 17**.

## S327 — az utolsó 17 sor lezárása

- [x] **4 jóváhagyás, forrás-bizonyítékkal:**
  - `Marsa FC` → `Marsa` (MT): UEFA Kupa 1971/72, Marsa 0:6 Juventus,
    1971-09-15, Málta.
  - `FC Ararat` → `Ararat` (AM, Ararat Yerevan): BEK 1974/75,
    Viking 0:2 Ararat Yerevan, 1974-09-18.
  - `Ireland (W)` → `Republic of Ireland (W)` (női válogatott).
  - `China U20 (W)` → `China PR U20 (női)` (női U20 válogatott).
- [x] **13 elutasítás**, mert a jelölt más klub / más korosztály /
      történelmi entitás: AS Bamako, China PR U23 (női), Hà Nội,
      Hong Kong, Medina United FC, Racing Club Portuense,
      Real Murcia Imperial, RFC Seraing (1904–1996), Rotor Volgograd
      (1929–2005), Sai Gon, United States U18 (női),
      Winkeln St. Gallen, Colombia U20 (W).
- [x] Függő review: **17 → 0**.

## Nyitott adathiányok (nem review-sor, külön szeletet igényelnek)

1. **2026-os U20 női világbajnokság (2026-09):** a forrásban 5 meccs
   (7 obszerváció) van, de egyik sincs a `core.match`-ben, és nincs
   `Colombia U20 (női)` entitás. A review-sor elutasítva (a jelölt a
   felnőtt Colombia (W) volt), az entitás+pótlás külön döntés.
2. **Két historikus v1-meccs** (Marsa FC–Juventus 1971-09-15,
   Viking–Ararat Yerevan 1974-09-18) a stage-ben megvan, de a kanonikus
   meccs a korábbi ref-hiány miatt nem jött létre; célzott replay kell.
3. **Ararat-duplikátum gyanú:** `Ararat` (AM, 557 meccs) vs
   `Ararat Yerevan` (AM, 4 meccs, 2026), eltérő 2026-os
   fixture-dátumokkal (11-06 vs 11-07; 12-04 vs 12-06). Nem vontam össze.
4. **`Marsa` (TN) entitás 0 meccsel** — tisztázandó, valós klub-e.

## Ellenőrzések (mért)

- [x] `footballctl integrity --from 2026-07-01 --to 2027-02-01`:
      függő review **0**, failed job **0**, nyitott breaker **0**,
      feloldatlan cross-source **0**, árva provenance **0**,
      aktív ref összevont entitásra **0**;
      verdict: **OK — de ADATHIÁNY** (130 lejárt scheduled, 3 572
      eredményhiány, 3 332 withheld gate, 742 azonos napi csapatpár =
      1 canceled placeholder + 1 valós sor, nem duplikátum).
- [x] Understat shot: **401 048**.
- [x] Review-export: **0 sor** (minden sor lezárva).

## Visszaállítás

- Review-döntések: `ops.audit_event` (`identity_approve` /
  `identity_reject`), `identity.source_entity_ref`.
- Entitás-összevonások: `ops.entity_merge_archive`.

## Következő döntési pont

- A fenti 4 nyitott adathiány közül melyik legyen a következő szelet
  (U20 női VB pótlás, historikus replay, Ararat-merge, Marsa TN).
- A napi ESPN player-import (08:00) és az integritás figyelése változatlan.
- Commit/push nem történt.