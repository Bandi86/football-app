# Gólablakok (Goal Windows) — design

Dátum: 2026-12-23
Állapot: jóváhagyott irány (a felhasználó fotója a FootyLab „Best Goal Windows” sávjáról)

## Cél

A következő órákban kezdődő meccseknél megmutatni, melyik 15 perces játékidő-ablakban
a legvalószínűbb a gól — a két csapat korábbi, kanonikus gólidőzítéséből becsülve.
A FootyLab-fotó „BEST GOAL WINDOWS · NEXT 24H” sávjának helyi, visszakövethető megfelelője.

## Nem cél

- Fogadási tanács, élő szimuláció, új adatforrás.
- Modell-kalibráció vagy ellenőrzött predikció jelző (ez becslés, nem ellenőrzött előrejelzés).
- Hosszabbításos meccsek és hiányzó esemény-adatú meccsek kitalálása.

## Döntések

- **Végpont:** `GET /v1/goal-windows?at=<RFC3339>&hours=24&limit=14`, `read` scope,
  OpenAPI-dokumentált. `at` elhagyva a mostani idő; tesztek/backtest determinisztikus `at`-tal.
- **Forrás:** `fact.match_incidents` `Goal` eseményei perccel, meccsenként **egy preferált
  forrás** (`research` előbb, különben a legfrissebb), hogy a kettős forrású meccsek ne
  duplázzák a gólokat. Csak `finished`, `valid`, nem null FT eredményű, hosszabbítás nélküli
  meccsek (`home_et`/`away_et` null).
- **Minta:** csapatonként az utolsó 20 esemény-adattal rendelkező lezárt meccs; minimum 5
  meccs mindkét csapatnál, különben a meccs kimarad (`skipped_matches`).
- **Becslés:** csapatonként a 6 ablak (0–15, 16–30, 31–45, 46–60, 61–75, 76–90+) gól/meccs
  rátája; a meccs ablak-rátája a hazai + vendég ráta összege. Csúcs = legnagyobb ablak
  (holtversenynél a korábbi), `lift_pct` = a csúcs a meccs saját 6 ablakos átlagához mérve.
- **Rendezés:** `lift_pct` csökkenő, majd `peak_expected_goals`, kickoff, match_id; `limit` 1–50.
- **Válasz:** `as_of`, `hours`, `sample_matches`, `min_matches`, `eligible_matches`,
  `skipped_matches`, `windows[]` (csapatok, verseny, kickoff, ablak-index/címke, lift,
  várható gólok, hat ablak várható góljai).
- **Kliens:** a Trendek oldal tetején „Legjobb gólablakok · következő 24 óra” kártya a top 3
  meccsel (páros, ablak, lift, visszaszámlálás, verseny); AX-címke magyarul olvassa fel.
- **Nem ellenőrzött modell:** nincs ellenfél-erősség/venue korrekció; a felület ezt
  „becslés” jellegű szöveggel és a minta méretével jelzi, nem állítja ellenőrzöttnek.

## Visszaállítás

Csak új fájlok + route/OpenAPI/UI bekötés; `git revert` a szelet commitjára. Adatbázis-séma
nem változik.
