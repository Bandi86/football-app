# 2026-12-15 — Segunda División [UY]: hiányzó forduló és forráslink pótlása

Állapot: **dry-run igazolva, élesítés jóváhagyásra vár.** Adat nem változott.

## 1. A két sor

| match_id | Mérkőzés | Dátum (bp.) | Eredmény | Mostani round_label | Cél |
|---|---|---|---|---|---|
| `01a1e9e9-2dac-77a0-8ccf-aa8db227594a` | Huracan FC – Plaza Colonia | 2026-09-12 20:00 | 1-2 | NULL | **18** |
| `01a1e9e9-2de6-765d-9cd9-93a19c5eab0b` | Rentistas – Huracan FC | 2026-10-03 21:00 | 2-1 | NULL | **21** |

Mindkettő `finished`, `kickoff_precision = exact`, verseny: Segunda División [UY]
(`01a1fb4c-cce7-714b-bfb7-a969244b438a`), season a LaLiga 2 2026/27 sora (a
season-merge még nincs alkalmazva — lásd
`docs/decisions/2026-12-15-segunda-division-uy-season-merge.md`). Forráslinkje
jelenleg nincs.

## 2. Bizonyíték (webes források, 2026-12-15)

**Huracán 1-2 Plaza Colonia, 2026-09-12 → Round 18 / Fecha 18**
- FotMob: https://www.fotmob.com/matches/plaza-colonia-vs-huracan-fc/b58k59m — „Segunda Division Round 18”, 1-2.
- Forza Football (eredmények): https://forzafootball.com/tournament/segunda-division-1260/results — „Saturday, 12 September 2026 — Matchday 18 — FT 1 2 Huracán Plaza Colonia”.
- Transfermarkt: https://www.transfermarkt.us/spielbericht/index/spielbericht/5050091 — „18. Matchday”, 1:2.
- APWin: https://www.apwin.com/match/plaza-colonia-huracan/fjbqms — „game week 18”, 1-2.
- 365Scores: https://www.365scores.com/football/match/segunda-division-5523/huracan-fc-plaza-colonia-12659-12774-5523 — „Round 18”, 1-2.
- Wikipedía (es): https://es.wikipedia.org/wiki/Campeonato_Uruguayo_de_Segunda_Divisi%C3%B3n_2026 — Fecha 18 táblázat: Huracán 1:2 Plaza Colonia, 12 de septiembre, 15:00.

**Rentistas 2-1 Huracán, 2026-10-03 → Round 21 / Fecha 21**
- FotMob: https://www.fotmob.com/matches/rentistas-vs-huracan-fc/awdahrm — „Segunda Division Round 21”, 2-1.
- Forza Football (eredmények): https://forzafootball.com/tournament/segunda-division-1260/results — „Saturday, 3 October 2026 — Matchday 21 — FT 2 1 Rentistas Huracán”.
- Tribuna: https://tribuna.com/en/match/huracan-fc-vs-rentistas — „Matchday 21”, 2:1.
- APWin: https://www.apwin.com/match/rentistas-huracan/gfSoSY — „game week 21”, 2-1.
- TheSportsDB: https://www.thesportsdb.com/season/5072-uruguayan-segunda-divisi%C3%B3n/2026&r=21 — r21, Rentistas 2-1.
- Wikipedía (es): ugyanaz a lap — Fecha 21 táblázat: Rentistas 2:1 Huracán, 3 de octubre, 16:00.

Az eredmény (1-2, 2-1) minden forrásban egyezik a DB-vel; a `core.match_result`
nem változik.

## 3. Írási terv (script)

`scripts/archive/2026-12/corrections-2026-12-15-uy-round-label-fill.sql`
- alapból dry-run (a tranzakció ROLLBACK); íráshoz `-v apply=true`;
- `core.match.round_label`: 2 sor (`18`, `21`);
- `fact.match_link`: 2 új sor, `kind = 'source'`, `label = 'Meccs forrása'`,
  `url` = a FotMob meccsoldal, `source_id` = `research`
  (`9e6c3677-155c-484c-bdf1-499f63ff2d0c`), `captured_at = now()`;
- `ops.audit_event`: 2 × `match_round_label_fill` + 2 × `match_source_link_add`,
  `detail.policy = 'uy-round-label-fill-2026-12-15'`, benne a régi/új forduló, az
  url és a többi ellenőrző forrás;
- őr: a meccs létezik, `finished`, a `round_label` még NULL, a verseny
  Segunda División [UY], a dátum és a csapatnevek egyeznek, nincs természetes
  kulcs ütközés (verseny + szezon + forduló + csapatok + kezdés).

## 4. Ellenőrzés (futtatva)

- Dry-run: 2 sor, 2 javítandó, 0 blokkolt; rollback lista 4 sor (2 UPDATE + 2 DELETE).
- Utóellenőrzés dry-runban: `fordulo_nelkul_aktiv` 630, a két sor fordulóval 0
  (még NULL), link 0, eredmény sor 2, audit 0.
- Apply-teszt tranzakcióban + ROLLBACK (a `COMMIT`-ot `ROLLBACK`-ra cserélve):
  UPDATE 2, INSERT 0 2 link, INSERT 0 2 audit; utána `fordulo_nelkul_aktiv` 628,
  a két sor forduló nélkül 0, link 2, eredmény sor 2, audit 4.
- Idempotencia: a második futás 0 UPDATE, 0 új link (ON CONFLICT DO NOTHING).

## 5. Visszaállítás

A script kiírja: `UPDATE core.match SET round_label = NULL WHERE id = …` (2 db),
`DELETE FROM fact.match_link WHERE match_id = … AND kind = 'source' AND url = …`
(2 db); a fájl végén kommentelt, idempotens rollback blokk.
