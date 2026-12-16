# 2026-12-15 — Colón – Central Norte 4:0 (2026-07-12, 20. forduló) pótlása

Állapot: a pótló script dry-runja és tranzakciós próbája zöld; az élesítés a
felhasználó kérésére történt (lásd 6. szakasz).

## 1. Miért kell pótolni

A 2026-12-13-i döntés (`docs/superpowers/plans/2026-12-13-laliga2-huracan-iw-colon-decision.md`)
törölte a hamis „Huracán Ingeniero White – Colón, 2026-07-11, 0:2" sort
(`01a1e9e9-2d4f-76da-ad8a-e438cde112f2`, audit `f26c2339-958a-4754-8fda-a32b4d43cfca`).
A valódi 20. fordulós pár ezzel hely nélkül maradt.

## 2. A pótolandó sor

| Mező | Érték |
|---|---|
| Verseny | Primera Nacional (`01a1fa06-171a-7657-b300-a5232109d2a4`), [AR] |
| Szezon | 2026 (`01a201f3-cf36-71b0-8c39-4dbd1da6fce2`) — a Colón 2026. februári–júliusi sorai is ebben vannak |
| Forduló | `20` |
| Csapatok | Colón (`01a1e9e6-e876-7381-8243-a69d93e74749`) – Central Norte (`01a20d19-5c1e-74b5-b8de-30e0b2db79b4`) |
| Kezdés | 2026-07-12 12:00 UTC (date_only helyőrző, ahogy a szezon többi sora), `date_only` |
| Eredmény | 4:0 (`valid`, `decided_by='ft'`) |

## 3. Források

- ESPN Deportes meccsoldal: <https://espndeportes.espn.com/futbol/partido/_/juegoId/401843961/central-norte-colon-santa-fe>
  — „Colón SF 4-0 Central Norte (12 de Jul., 2026)", gólszerzők: Ignacio Lagos 1', 16', Alan Bonansea 50', 61'.
- ESPN fixture-cikk (fecha 20): <https://espndeportes.espn.com/futbol/argentina/nota/_/id/16309932/primera-nacional-2026-fixture-fecha-30-resultados-formato-torneo-b-nacional>
  — „Domingo 12 de julio: Colón 4-0 Ctral. Norte (S)".
- El Litoral (helyi): a mérkőzés 2026-07-12-én 15:30-kor kezdődött a Brigadier Estanislao López
  stadionban, 20. forduló, Zona A.
- A pótlást a `fact.match_link` 2 `source` linkje hordozza (mindkettő ESPN, `research` forrás).

## 4. Duplikátum-ellenőrzés (pótlás előtt, read-only)

- Természetes kulcs (verseny + szezon + forduló + csapatpár + kezdés): 0.
- Ugyanez a csapatpár a Primera Nacionalban 2026-07-05…19: 0.
- Ugyanez a csapatpár 2026-07-12-én bármely versenyben: 0.
- A csapatpár minden meccse: 3 (2025-03-16 Colón–Central Norte 2:0, 2025-07-20
  Central Norte–Colón 3:4, 2026-02-22 Central Norte–Colón 0:0) — egyik sem ütközik.
- Primera Nacional 2026 meccsek: 294 → a pótlás után 295.

## 5. Scriptek

- `scripts/archive/2026-12/check-2026-12-15-colon-central-norte.sql` — read-only állapotkép és duplikátum-próba.
- `scripts/archive/2026-12/corrections-2026-12-15-colon-central-norte-fill.sql` — javítás, alapból dry-run;
  `-v apply=true` ír. Őrök: verseny/csapat/szezon, duplikátum-tilalom; idempotens
  (meglévő természetes kulcs → NOTICE, nincs írás). Ír: `core.match` (1), `core.match_result` (1,
  4:0), `fact.match_link` (2), `ops.audit_event` (1, `match_create_fill`, policy
  `primera-nacional-colon-central-norte-fill-2026-12-15`, `detail`: match + result + links JSON).
- `scripts/archive/2026-12/rollback-2026-12-15-colon-central-norte-fill.sql` — a pótolt sor eltávolítása
  az audit alapján (dry-run alapból).
- A kapu-sort (`ops.publish_gate`) a `footballctl reverify --from 2026-07-12 --to 2026-07-12`
  számolja ki a tárolt adatokból (a script nem ír kaput).

## 6. Mérés (2026-12-15)

- Check script: exit 0; a sor még nincs; duplikátum-próbák 0 / 0 / 0; PN 2026 = 294.
- Dry-run: exit 0; 1 tervezett sor; utóellenőrzés a jelenlegi állapotra 0/0/0/0.
- Apply-teszt `ROLLBACK`-kel: 1 sor, 1 eredmény, 2 link, 1 audit; PN 2026 = 295;
  utána rollback → 294, audit 0.
- Éles apply (2026-12-15 08:50): `INSERT 0 1`, COMMIT; az új sor idja
  `d9b297ef-8195-47ea-aa8b-0d40549b99b1` (Colón – Central Norte, 2026-07-12
  12:00 UTC, date_only, finished 4:0). Utóellenőrzés: sor 1, eredmény 1, link 2,
  audit 1; natural 1, par_pn 1, par_nap 1; PN 2026 = 295; összes meccs 1 236 317.
- `footballctl reverify --from 2026-07-12 --to 2026-07-12`: 98 meccs kész,
  0 hiba; a pótolt sorra 1 verification run (0 finding), kapu
  `verified_publish`, blockers `[]`. A `publish_date = 2026-07-12` kapuk:
  előtte 68 verified + 51 provisional, utána 69 verified + 51 provisional.
- Idempotencia: a script második apply-futása NOTICE („már megvan”),
  `INSERT 0 0`; audit marad 1.
- Duplikátum a pótlás után: azonos csapatpár + azonos UTC-nap a Primera
  Nacional 2026-ban 0 csoport; a csapatpár a 2026-07-01…20 sávban 1 meccs
  (ez az új sor). `footballctl integrity-check match-refs` exit 0 (0).
