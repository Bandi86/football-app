# F1 126 ref — forrás-oldali ellenőrzés és pontos relink (A út)

Dátum: 2026-12-11. DB: `football_v2_dev`.

## Cél

A 2026-12-11-i F1 újrafuttatás 126 refet írt át a review-név országára. A review-név keresztezett (crossed) esetben az **ellenfél** csapata, ezért a 126 refet a forrás saját csapata szerint kellett ellenőrizni és szükség esetén újraírni.

## Módszer (bizonyíték)

Minden forráskódról a legfrissebb soccerway mérkőzés-observation adott egy ellenfél kódot. Lekérés:

```
https://www.soccerway.com/match/x-<saját kód>/y-<ellenfél kód>/
  -> 307 -> /match/<saját név>-<saját kód>/<ellenfél>-<ellenfél kód>/
```

A kanonikus URL saját neve a forrás igazsága. 126 kódból 126 név lett feloldva, 0 hiba. Lekérés: 1 kérés/másodperc, robots a `/match/`-et engedi. A `/team/<kód>/` 307-tel a főoldalra irányít, ezért nem használható bizonyítéknak.

## Audit-mentés (írás előtt)

`/tmp/f1-126-audit-backup.json` — 311 audit sor, a forrás-oldali ellenőrzés előtt mentve. További nyers adatok: `/tmp/f1-126-plan.json`, `/tmp/f1-126-plan2.json`, `/tmp/f1-126-map.json`.

## Eredmény

| Döntés | Darab | Leírás |
|---|---|---|
| ok | 124 | már a forrás saját csapatán (helyes) |
| relink | 1 | YPyoUEU6: Saudi Arabia U23 (XX) → Kuwait U23 (KW) |
| manual | 1 | 8SuP11Tg: South Korea U21 (XX), korosztály nem igazolható |

A relink forrása: soccerway kanonikus URL slug = `kuwait`. A cél: Kuwait U23 (KW, 20 meccs). A jelenlegi cél XX országú Saudi Arabia U23 (78 meccs) volt.

A kézi eset: forrás = South Korea (slug `south-korea`), jelenlegi cél South Korea U21 (XX, 1 meccs). Lehetséges U23 entitás 0 meccses, XX országú; a korosztály a forrás-oldalról nem igazolható. Nem írtuk át.

## Többjelölt (multi-candidate) feloldás

| Ref | Forrás | Jelenlegi | Feloldás |
|---|---|---|---|
| 01a1e8a9-8873-763d-9400-3edbfd46f759 | kuwait | Saudi Arabia U23 XX | Kuwait U23 KW (20 meccs) — relink |
| 01a1e8a9-888e-73aa-a6dd-8d26e90c1291 | serbia | Serbia U21 RS | már helyes (RS, 56 meccs) |
| 01a1e8a9-88d6-73b6-8573-bfcf439c5683 | luxembourg | Luxembourg U19 LU | már helyes (LU, 59 meccs) |

## Végrehajtás

- Script: `scripts/archive/2026-12/corrections-2026-12-11-f1-126-source-relink.sql` (dry-run alapértelmezett, `-v apply=true` íráshoz).
- Rollback lista (írás előtt mentve): `scripts/archive/2026-12/corrections-2026-12-11-f1-126-rollback.sql` + `/tmp/f1-126-rollback.json` (126 ref eredeti cél-entitása).
- Apply eredmény: 1 relink (`identity_ref_relink`), 126 verify audit (`identity_ref_verify`), batch `f1-126-source-verified-2026-12-11`.
- Idempotens: ismételt apply 0 új sor.

## Utóellenőrzés

- 125 nem-kézi ref a forrás szerinti célon (0 eltérés).
- 1 kézi ref (South Korea U21) változatlanul maradt.
- `footballctl integrity`: aktív ref összevont entitásra = 0, aktív match-ref meccs nélkül = 0.
- `identity crosswalk-check`: nincs konfliktus.
- `db-check.sh`: OK (dev + test DB).

## Fájlok

- `scripts/archive/2026-12/corrections-2026-12-11-f1-126-source-relink.sql`
- `scripts/archive/2026-12/corrections-2026-12-11-f1-126-rollback.sql`
- `scripts/archive/2026-12/audit-2026-12-11-f1-126-source-check.py`
- `/tmp/f1-126-audit-backup.json`, `/tmp/f1-126-rollback.json` (lokális mentés)