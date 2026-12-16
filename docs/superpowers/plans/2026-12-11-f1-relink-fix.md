# F1 relink: keresztezett refek javítása (2026-12-11)

**Státusz: VÉGREHAJTVA (2026-12-11) — 58 ref javítva, 58 audit sor.**

## 1. Kiindulás

A 2026-12-11-i F1 újrafuttatás 126 refet mozgatott a review-név országának
youth entitására. Keresztezett refeknél a review-név az **ellenfél** csapata
(pl. `buJd1Au7` = Palestine U17, a review-sor mégis „India U17”). Az audit
sorok elvesztek, ezért a hiba SQL-ből nem látszik. Részletek:
`docs/decisions/2026-12-11-f1-relink-incident.md`.

Felhasználói döntés: **A opció** — forrás-oldali egyeztetés, majd pontos relink.

## 2. Bizonyíték-módszer

A soccerway mérkőzés-URL a csapat kódját és a csapat nevét tartalmazza:

```
https://www.soccerway.com/match/x-<saját kód>/y-<ellenfél kód>
  → 301 → /match/<saját név>-<saját kód>/<ellenfél>-<ellenfél kód>/
```

A slug a forrás saját neve. Robots: a `/match/` engedélyezett, a lekérés
1 kérés/másodperc. Mérés: 126 forráskódból 165 kód neve lett feloldva,
0 hiba, 0 kihagyás.

## 3. Eredmény

| Mutató | Érték |
|---|---|
| F1 batchben átírt ref (xmin 48971630) | 126 |
| Forrás neve = mostani cél neve (helyes) | 67 |
| Keresztezett (forrás neve ≠ mostani cél) | **59** |
| Ebből egyértelműen javítható | **58** |
| Kézi döntés | 1 (`Kuwait U23`: két entitás, KW és XX) |

A keresztezett esetek szimmetrikusak: ha A ref a B ország youth csapatára
mutat, akkor B refje A ország youth csapatára mutat. Ez megerősíti, hogy a
forrás-név a helyes oldal.

## 4. A 58 javítás

| Mostani cél | Ország | Helyes cél | Forrás neve | Forrás kód | Ref |
|---|---|---|---|---|---|
| AE | United Arab Emirates U17 | Syria U17 | `syria` | `fBHy2Vg6` | `01a1e8a9-88ea-7554-a02f-241729264be2` |
| AM | Armenia U17 | Luxembourg U17 | `luxembourg` | `GzgSiqlI` | `01a1e8a9-88bc-7610-a72d-fe9ec669970a` |
| AZ | Azerbaijan U19 | Faroe Islands U19 | `faroe-islands` | `6ed4wPvO` | `01a1e8a9-88e0-76e2-8e9a-59a71e2fd38a` |
| BA | Bosnia and Herzegovina U19 | Denmark U19 | `denmark` | `xC8VvRf5` | `01a1e8a9-88d5-7577-93e1-a01404b2c930` |
| BE | Belgium U19 | Scotland U19 | `scotland` | `t6WICvNS` | `01a1e8a9-88c6-7056-9b2f-3b5cfb32a691` |
| BG | Bulgaria U19 | Moldova U19 | `moldova` | `IPWl91wN` | `01a1e8a9-88dd-74f2-84bf-1c54620a195a` |
| BN | Brunei U17 | Kuwait U17 | `kuwait` | `6BKx518d` | `01a1e8a9-88f3-7177-9893-92fe6e9388bb` |
| BW | Botswana U23 | Guinea U23 | `guinea` | `pbQka0rj` | `01a1e8a9-88fe-7743-8bc5-9349a5762e38` |
| CD | DR Congo U23 | Nigeria U23 | `nigeria` | `QuI9CJ0K` | `01a1e8a9-8903-76a0-9bb0-71362a5dd373` |
| CN | China U19 | South Korea U19 | `south-korea` | `8IZY3UEB` | `01a1e8a9-888a-7328-bc6c-b0b4ea374180` |
| CZ | Czech Republic U17 | Switzerland U17 | `switzerland` | `tb4msrzS` | `01a1e8a9-8860-7310-a8ea-d16cd0b3a808` |
| CZ | Czech Republic U19 | Hungary U19 | `hungary` | `tdiaepP4` | `01a1e8a9-88c5-70d7-97e5-836695d9a59a` |
| DK | Denmark U17 | Iran U17 | `iran` | `6D9LE8D0` | `01a1e8a9-88f3-7177-9893-92fb4a105c4c` |
| DK | Denmark U21 | Netherlands U21 | `netherlands` | `MqzMJLpm` | `01a1e8a9-88e4-7167-93bd-6eeb134f72b0` |
| EE | Estonia U19 | Slovakia U19 | `slovakia` | `Qw8k7Ipj` | `01a1e8a9-88db-7714-8eea-3aed21b7e3e2` |
| ET | Ethiopia U23 | Morocco U23 | `morocco` | `dlZ0smvl` | `01a1e8a9-8900-7222-bf81-aee9515583a6` |
| FI | Finland U21 | Ireland U21 | `ireland` | `bVxE8OhQ` | `01a1e8a9-88e3-717a-860f-0254c8ddcb70` |
| FR | France U19 | Greece U19 | `greece` | `bX1fdQ9b` | `01a1e8a9-88cc-7419-ba05-a82755535d44` |
| GN | Guinea U23 | Botswana U23 | `botswana` | `b5SnV16L` | `01a1e8a9-8900-7222-bf81-aeec76fd9a07` |
| GQ | Equatorial Guinea U23 | Niger U23 | `niger` | `4OAOHo9M` | `01a1e8a9-8907-7576-84c6-3c1ac52f40e2` |
| GU | Guam U17 | Malaysia U17 | `malaysia` | `tvZfTvYb` | `01a1e8a9-88e8-7493-bafc-1fcdcfcc2c8d` |
| IE | Ireland U19 | Norway U19 | `norway` | `p0OyTrgi` | `01a1e8a9-88c7-76df-bc98-67e694503e59` |
| IN | India U17 | Palestine U17 | `palestine` | `buJd1Au7` | `01a1e8a9-88ec-77be-87c2-84260df3e8e4` |
| KG | Kyrgyzstan U17 | Yemen U17 | `yemen` | `6PFfwY17` | `01a1e8a9-88f2-76b4-8f5b-7176b506fdb0` |
| KR | South Korea U19 | China U19 | `china` | `xn5Ikgom` | `01a1e8a9-885a-74d7-b6df-f4ac28738f23` |
| KW | Kuwait U17 | Brunei U17 | `brunei` | `pCunV03n` | `01a1e8a9-88e9-74d8-8183-ea5a897fb9ef` |
| KW | Kuwait U23 | Saudi Arabia U23 | `saudi-arabia` | `ULvtOuns` | `01a1e8a9-8877-72de-80e8-25df8424395c` |
| KZ | Kazakhstan U19 | Kosovo U19 | `kosovo` | `OMrrV4b0` | `01a1e8a9-88d0-736e-90d9-3af152b96257` |
| MA | Morocco U23 | Ethiopia U23 | `ethiopia` | `v3WQ1ebe` | `01a1e8a9-88fd-75ef-ad6e-61d91ac591bc` |
| MD | Moldova U19 | Bulgaria U19 | `bulgaria` | `4Eh6r9et` | `01a1e8a9-88e1-7520-959e-cd221d6ebc2d` |
| MK | North Macedonia U19 | Malta U19 | `malta` | `z1spAsOG` | `01a1e8a9-88d4-772c-910e-eeb0473f89da` |
| MT | Malta U17 | Netherlands U17 | `netherlands` | `rBpFBQ3n` | `01a1e8a9-88b0-7552-8ecb-7891875c0870` |
| MT | Malta U19 | North Macedonia U19 | `north-macedonia` | `hhKXAN8A` | `01a1e8a9-88d7-70f7-8aa1-afea27f67b2c` |
| NE | Niger U23 | Equatorial Guinea U23 | `equatorial-guinea` | `lvO1rpfl` | `01a1e8a9-88ff-75d4-bb29-79248c71c1e3` |
| NL | Netherlands U17 | Malta U17 | `malta` | `C6rgh33O` | `01a1e8a9-88bf-708f-8f0d-efbf2a582ba7` |
| NL | Netherlands U18 | Sweden U18 | `sweden` | `tj6mRuo6` | `01a1e8a9-885f-763e-82ce-5a5cfa0f0fff` |
| NL | Netherlands U21 | Denmark U21 | `denmark` | `IFJp32Gm` | `01a1e8a9-88e4-7167-93bd-6eeef76539c0` |
| NO | Norway U19 | Ireland U19 | `ireland` | `hvJFgOgH` | `01a1e8a9-88c9-75ba-84d0-0819a7501900` |
| NO | Norway U21 | Portugal U21 | `portugal` | `WKQ6YIqa` | `01a1e8a9-8875-723f-a28d-bc00e993bbbf` |
| PL | Poland U20 | Romania U20 | `romania` | `Io8dfmf7` | `01a1e8a9-88ad-7306-8d0f-be2b98921174` |
| PS | Palestine U17 | India U17 | `india` | `2DTCnZUk` | `01a1e8a9-88f5-7581-a120-44dda9a09a9d` |
| PT | Portugal U17 | Serbia U17 | `serbia` | `U9kKo6Ld` | `01a1e8a9-88b8-758e-ab92-c6d3afec2c7b` |
| PT | Portugal U19 | Sweden U19 | `sweden` | `zgNmUuh3` | `01a1e8a9-88c4-70a1-bfd5-d90d0303c73c` |
| PT | Portugal U21 | Norway U21 | `norway` | `G6ZPIu0g` | `01a1e8a9-8883-775b-8f35-de26c726558e` |
| RO | Romania U20 | Poland U20 | `poland` | `tbWeQksH` | `01a1e8a9-88ad-7306-8d0f-be281f107eed` |
| RS | Serbia U17 | Portugal U17 | `portugal` | `f3e09r3B` | `01a1e8a9-88b4-7088-91af-b00ec018c646` |
| SE | Sweden U18 | Netherlands U18 | `netherlands` | `WxOkfWy6` | `01a1e8a9-8874-7179-b962-dcba51865f61` |
| SE | Sweden U19 | Portugal U19 | `portugal` | `IDMqRMN3` | `01a1e8a9-88d2-70a8-9b0d-96685ea7bcbd` |
| SK | Slovakia U19 | Estonia U19 | `estonia` | `CYd0v5PH` | `01a1e8a9-88dd-74f2-84bf-1c577a2d199a` |
| SM | San Marino U17 | Hungary U17 | `hungary` | `dhiCxQJI` | `01a1e8a9-88b4-7088-91af-b0118f1f191c` |
| SM | San Marino U19 | Georgia U19 | `georgia` | `CC3Qdnun` | `01a1e8a9-88de-76c1-81fe-73a1f13a8523` |
| SN | Senegal U23 | South Sudan U23 | `south-sudan` | `EJ17qshG` | `01a1e8a9-8906-76d4-8a2b-055211224e1f` |
| SS | South Sudan U23 | Senegal U23 | `senegal` | `vcdDt7gf` | `01a1e8a9-88fc-7058-bc5f-6bad5a093096` |
| SY | Syria U17 | United Arab Emirates U17 | `united-arab-emirates` | `KGDPDSS6` | `01a1e8a9-88f0-769d-bd4a-adc9c09ed68c` |
| TR | Turkey U18 | Germany U18 | `germany` | `rsjjwfvJ` | `01a1e8a9-8861-7125-a1f8-9918838bea10` |
| US | United States U20 | Paraguay U20 | `paraguay` | `z7rsRnw9` | `01a1e8a9-8857-75a7-a25a-c1ce44fe9cc7` |
| XK | Kosovo U19 | Kazakhstan U19 | `kazakhstan` | `hpG4lMWp` | `01a1e8a9-88c9-75ba-84d0-081cad72f017` |
| YE | Yemen U17 | Kyrgyzstan U17 | `kyrgyzstan` | `zcpyiG9t` | `01a1e8a9-88e7-766e-b6c0-72d9cdd9ee07` |

## 5. Script

`scripts/archive/2026-12/corrections-2026-12-11-f1-relink-fix.sql` — alapból dry-run,
íráshoz `-v apply=true`. Az audit batch: `f1-relink-fix-2026-12-11`,
`rule=source_page_slug`, `evidence_url` és `source_name` mezővel.

```bash
# dry-run
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 \
  -f scripts/archive/2026-12/corrections-2026-12-11-f1-relink-fix.sql
# élesítés
psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -v apply=true \
  -f scripts/archive/2026-12/corrections-2026-12-11-f1-relink-fix.sql
```

## 6. Dry-run eredmény (futtatva, exit 0)

| Ellenőrzés | Érték |
|---|---|
| `fix` sorok | 58 |
| hiányzó ref / nem aktív / időközben mozdult | 0 / 0 / 0 |
| hiányzó új entitás / merge-ölt / nem youth | 0 / 0 / 0 |
| már jó helyen | 0 |
| visszaállítás (dry-run után) | ROLLBACK |

## 7. Idempotencia és visszaállítás

- Az UPDATE csak akkor ír, ha a ref mostani entitása a régi. Második futás:
  0 UPDATE, 0 audit (bizonyítva, lásd 8. pont).
- Visszaállítás: a script végén kommentelt blokk az audit
  `old_entity_id` mezőjéből állítja vissza, saját rollback-audittal.

## 8. Élesítés és ellenőrzés (2026-12-11)

| Ellenőrzés | Érték |
|---|---|
| `INSERT` (UPDATE + audit) | 58 + 58 |
| Audit sor a batchre | 58 (58 különböző ref) |
| Javítás után keresztezett ref | 1 (a kézi eset) |
| Aktív ref merge-ölt entitásra | 0 |
| Batchben maradt ref (xmin 48971630) | 68 (= 126 − 58) |
| Második apply ugyanabban a tranzakcióban | `INSERT 0 0` (idempotens) |

### Nem ellenőrzött

- Az 1 kézi eset (`Saudi Arabia U23` ref `YPYOUEU6`, forrás `kuwait`) nincs a
  batchben; két `Kuwait U23` entitás él (KW és XX), ezért külön döntés kell.
- A 67 helyes ref forrás-nevét nem néztem át egyenként; a szabály szerint
  egyeznek.
- A relink nem érinti a meccs-hivatkozásokat; azok külön halmaz.
