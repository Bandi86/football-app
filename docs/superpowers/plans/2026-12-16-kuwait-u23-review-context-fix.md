# Kuwait U23 (soccerway YPYOUEU6) — a „forrás SA / csapat KW” ellentmondás javítási terve (2026-12-16)

**Státusz: VÉGREHAJTVA (2026-12-16).** A review-sor javítva (`review_queue_correction` 1), a pár másik fele is rendben (lásd `scripts/archive/2026-12/corrections-2026-12-16-kuwait-u23-review-pair.sql`: ULvtOuns review → `Saudi Arabia U23` / `SA`, entitás- és csapat-ország `SA`), és a `Kuwait U23` [XX] duplikátum beolvadt a fő entitásba (3 meccs, `team_merge`).

## 1. A probléma

A soccerway `YPYOUEU6` aktív ref a `Kuwait U23` [KW] entitásra mutat
(`01a1e8a9-8877-72de-80e8-25debce863b2`), de a hozzá tartozó jóváhagyott
review-sor (`01a1e8a8-5a4d-75ea-9eee-b47c5b6da037`) a **„Saudi Arabia U23”**
nevet és **`SA`** országkódot hordoz. A forrás-oldali és a csapat-oldali
országkód tehát eltér: forrás `SA`, csapat `KW`.

## 2. Forrás-ellenőrzés: melyik a helyes?

**A `KW` (Kuwait U23) a helyes.** A Soccerway-en:

- a csapat-oldal: `https://www.soccerway.com/team/kuwait/YPYOUEU6/` —
  címe: *Kuwait U23 stats, results, fixtures & transfers | Soccerway*;
- az érintett meccs URL-je a két oldalt is megnevezi:
  `https://www.soccerway.com/match/kuwait-YPYOUEU6/saudi-arabia-ULvtOuns/`
  → `YPYOUEU6 = kuwait`, `ULvtOuns = saudi-arabia`;
- megerősítés: `https://www.futbol24.com/team/AFC/Saudi-Arabia-U23`
  (2026-11-17: Saudi Arabia U23 – Kuwait U23 3–2).

A DB-beli saját auditok ugyanezt rögzítik:

- 2026-12-11 11:19:35 `identity_ref_relink` (batch `f1-126-source-verified-2026-12-11`):
  `source_name = "kuwait"`, a ref átkerült a `Saudi Arabia U23 [XX]`
  entitásról a `Kuwait U23 [KW]` entitásra; indok: „a soccerway kanonikus
  mérkőzés-URL a saját csapat nevét adja; a review-név keresztezett esetben
  az ellenfél.”
- 2026-12-14 11:09:48 `identity_ref_verify` (batch `ab149-source-verified-2026-12-12`):
  `source_slug = "kuwait"`, `source_name = "kuwait U23"`, `entity_cc = "KW"`,
  decision `confirmed`; `evidence_url = https://www.soccerway.com/match/x-YPYOUEU6/y-ULvtOuns/`.
- A `stage.observation` 2026-11-17 09:18 / 09:29 sorai a keresztezett nevet
  hordozzák (`Szaúd-Arábia U23`, majd `Saudi Arabia U23` / `SA`) — ezek
  forrás-snapshotok, nem javítjuk őket.

Tehát: **a ref célja helyes**, a hiba a 2026-11-17-i keresztezett observationből
a review-sorba átment név és országkód.

## 3. Javasolt javítás (1 review-sor)

`identity.review_queue` `01a1e8a8-5a4d-75ea-9eee-b47c5b6da037`:

| Mező | Most | Javított |
|---|---|---|
| `proposed_name` | `Saudi Arabia U23` | `Kuwait U23` |
| `context.country_code` | `SA` | `KW` |
| `decision_note` | (kiegészül a javítás okával) | — |

- Audit: `review_queue_correction` (subject `review_queue`), `policy =
  kuwait-u23-review-2026-12-16`, `old_row`, `old`/`new`, `reason`,
  `evidence_url`, `ref_id`, `entity_id`.
- Ref, entitás, meccs, observation nem változik.
- Idempotens: ha a sor már `Kuwait U23` / `KW`, 0 UPDATE és 0 új audit.

## 4. Scriptek és dry-run (2026-12-16)

- `scripts/archive/2026-12/corrections-2026-12-16-kuwait-u23-review-context.sql`
  (dry-run alapból, `-v apply=true` élesít; őrök: review-sor létezik és
  `approved`, forráskód `YPYOUEU6`, ref aktív és a Kuwait U23 [KW] entitásra
  mutat, a csapat országa KW, a jelenlegi érték pontosan a régi `Saudi Arabia
  U23` / `SA` vagy már az új; bármi más → `MEGÁLLVA` hiba, írás nélkül).
- `scripts/archive/2026-12/rollback-2026-12-16-kuwait-u23-review-context.sql` (az audit
  `old_row`-jából állít vissza).

Dry-run eredménye (exit 0, ROLLBACK, adat nem változott):

| review_id | forráskód | mostani név / cc | cél név / cc | csapat / cc | ref | státusz |
|---|---|---|---|---|---|---|
| `01a1e8a8-5a4d-75ea-9eee-b47c5b6da037` | YPYOUEU6 | Saudi Arabia U23 / SA | Kuwait U23 / KW | Kuwait U23 / KW | active | **javítandó** |

Utóellenőrzés a dry-runban: a sor még `Saudi Arabia U23` / `SA`, audit a
policy-ra 0. A rollback dry-run exit 0 (még nincs mit visszaállítani).

## 5. Nyitott, külön döntést igénylő pontok

1. **A pár másik fele:** a `ULvtOuns` ref (`01a1e8a9-8877-72de-80e8-25df8424395c`)
   a `Saudi Arabia U23` [XX] entitásra mutat (`01a1e8a9-8873-763d-9400-3eda939eacdb`,
   78 meccs, 2 ref, 5 alias) — a forrás szerint ez helyes (`saudi-arabia`),
   de a review-sora (`01a1e8a8-5a1d-73ce-bdd3-026122e57c89`) keresztben
   `Kuwait U23` / `KW`, és a csapat országa `XX`. Ez külön javítás:
   review-sor átírása `Saudi Arabia U23` / `SA`-ra + a csapat országa
   `XX → SA` (a 2026-12-12-i XX-pótlás ezt „ütközés (más ország)” miatt
   kihagyta). Ez a script nem érinti.
2. **Kuwait U23 duplikátum:** van egy másik `Kuwait U23` entitás
   (`01a21208-f7a0-74ca-a2be-b84d98ddee95`, `XX`, research `fm:608810`,
   3 meccs 2026-09-ből) — a P2 merge-előnézet csoportja
   (`scripts/archive/2026-12/check-2026-12-14-p2-preview.sql`); a merge-őr ország-pótlás
   után engedné.

## 6. Következő döntési pont

1. Jóváhagyod-e a review-sor javítását (`-v apply=true`)?
2. Készüljön-e külön terv a pár másik felére (ULvtOuns / Saudi Arabia U23
   XX → SA + review-sor) és a Kuwait U23 duplikátumra?
