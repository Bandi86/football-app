# Trend-tábla (streak board) — design

Dátum: 2026-12-23
Állapot: jóváhagyott irány (a felhasználó: „kezdj el dolgozni amin csak akarsz”)

## Cél

A FootyLab „Trends → Streaks” oldalának megfelelő, helyi adatból számolt,
read-only trend-tábla: csapatok aktuális sorozatai (eredmény, gólpiacok,
félidő, HT/FT) a következő napokban játszó csapatokra szűkítve. A cél nem
fogadási tanács, hanem mérhető, visszakövethető minta a kanonikus
`core.match` + `core.match_result` adatból.

## Nem cél

- Új adatforrás, scrape, migráció vagy írás.
- Predikció/edge számítás (az a `/v1/model/*` dolga).
- Watchlist, értesítés, mentett nézet (külön szelet).
- Játékos-/csapattarget táblák (későbbi szeletek).

## Döntések

- **Egy végpont:** `GET /v1/trends`, `read` scope, OpenAPI-dokumentált.
- **Query:** `date` (YYYY-MM-DD, alap: mai Budapest), `window` (5–30, alap 20),
  `days` (1–14, alap 7), `limit` (1–100, alap 30, táblánként), `competition_id`
  (opcionális; csak a következő meccs versenyére szűr, a történet marad
  minden verseny).
- **As-of időhatár:** a `date` nap vége Europe/Budapest szerint; csak
  `status='finished'`, `validity='valid'`, nem null FT eredményű meccs kerül a
  mintába. Az `awarded` és a hiányos eredmény kimarad.
- **Csapatkör:** akiknek a `[date 00:00, date + days 00:00)` ablakban
  `scheduled`/`confirmed` meccsük van; a „következő meccs” a legkorábbi ilyen.
- **Táblák (fix sorrend):** `result`, `over25`, `under25`, `btts`,
  `clean_sheet`, `first_half_goal`, `ht_lead`, `ht_ft`.
  A félidős táblák csak a HT-adattal rendelkező meccseket értékelik
  (`known` ≤ `sample`), a sorozat nem törik meg a hiányzó félidő miatt.
- **Sorrend táblánként:** aktuális sorozat hossza csökkenő, majd `known`
  csökkenő, majd csapatnév. Csak `length > 0` sor kerül be; `limit` levágás.
- **Sor mezői:** csapat, következő meccs (ellenfél, időpont, hazai/vendég,
  verseny), aktuális érték + magyar címke, sorozat hossza, `sample`, `known`,
  `hits`, legutóbbi értékek sorozata (legfrissebb elöl).
- **Számítás:** a storage réteg betölti a csapatonkénti utolsó `window` meccset,
  a tiszta sorozat-számítás a `trends` repóban tesztelt függvény; a végpont
  csak lekérdez és formáz. Hungarian címkék a storage-ban, ahogy a
  `team_metrics` is teszi.

## API-alak

```json
{
  "as_of": "2026-12-23",
  "window": 20,
  "days": 7,
  "boards": [
    {
      "key": "result",
      "title": "Eredmény-sorozat",
      "description": "…",
      "rows": [
        {
          "team_id": "…", "team_name": "…",
          "competition_id": "…", "competition_name": "…",
          "next_kickoff_at": "2026-12-27T17:00:00Z",
          "next_opponent": "…", "next_is_home": true,
          "value": "W", "label": "Győzelem",
          "length": 5, "known": 20, "sample": 20, "hits": 12,
          "sequence": ["W","W","W","D","W"]
        }
      ]
    }
  ]
}
```

## Ellenőrzés

- Storage-teszt: seedelt meccsek (4 csapat, hazai/vendég, hiányzó HT,
  döntetlen, gólpiacok, as-of cutoff, ablakon kívüli meccs, jövőbeli
  scheduled) → sorozatok, `known`/`sample`, rendezés, limit, verseny-szűrő.
- API-teszt: 401 token nélkül, 400 hibás paraméter, 200 helyes alak és
  kulcsok; OpenAPI-ban 49 útvonal, a `/v1/trends` benne van.
- Kapu: fmt, clippy, `cargo test -p football-storage -p football-api`,
  majd workspace; élő mérés a dev DB-n (hőmérsékelt válaszidő).

## Visszaállítás

Csak új fájlok + két meglévő modulba egy sor; `git revert` a szelet
commitjára. Adatbázis-séma nem változik.
