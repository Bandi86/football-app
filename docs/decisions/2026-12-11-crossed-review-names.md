# Keresztezett review-nevek: Kt3jc6fh és 6XL3Bqvb (2026-12-11)

**Státusz: MEGOLDVA — a refek helyesek, a lezárás auditált.**

## 1. Kérdés

Két soccerway csapat-rekord neve ellentétesen szerepelt:

| Forrás-rekord | Review-név | Ref célja |
|---|---|---|
| `Kt3jc6fh` | Germany U19 | Germany U19 (DE, 149 meccs) |
| `6XL3Bqvb` | Lithuania U19 | Lithuania U19 (LT, 85 meccs) |

A 2026-11-17-i observation-lánc mindkét kódra mindkét nevet felvette
(09:18 magyar, 09:26 és 09:31 angol, ellentétes sorrendben), és a legfrissebb
observation mindkét kódra a fordított nevet írta.

## 2. Bizonyíték (forrás-oldal)

A két kód ugyanannak a meccsnek a két oldala (2026-11-17 15:00 UTC).
A kanonikus mérkőzés-URL a neveket is megadja:

```
https://www.soccerway.com/match/x-Kt3jc6fh/y-6XL3Bqvb/
  -> 307 https://www.soccerway.com/match/germany-Kt3jc6fh/lithuania-6XL3Bqvb/
```

Tehát **Kt3jc6fh = Germany**, **6XL3Bqvb = Lithuania**. A két ref helyes.

A csapatoldal (`/team/<kód>/`) nem használható: 307-tel a főoldalra irányít.
A kódot tartalmazó nyers capture nincs a DB-ben, a v1 archívumban nincs ilyen
kód — ezért a mérkőzés-URL a bizonyíték.

## 3. Döntés

- **Nincs relink.** A refek maradnak: `Kt3jc6fh` → Germany U19,
  `6XL3Bqvb` → Lithuania U19.
- A 2026-11-17 09:26/09:31-es observation-ök nevei a fordítottak, a refek nem.

## 4. Végrehajtás

`scripts/archive/2026-12/corrections-2026-12-11-crossed-review-close.sql` — dry-run alapból,
`-v apply=true` íráshoz.

- Dry-run: 2 ref, mindkettő `active`, review `approved`, 0 már lezárt.
- Apply: 2 `ops.audit_event` sor, `action = identity_ref_review_closed`,
  `subject_kind = source_entity_ref`, `detail.batch = crossed-review-2026-12-11`,
  `decision = confirmed`, benne `evidence_url` és `observed_names`.
- Ismételt apply: 0 új sor (a batch-audit száma 2 marad) — idempotens.

## 5. Napi kapu

| Ellenőrzés | Eredmény |
|---|---|
| `footballctl integrity --from 2026-12-10 --to 2026-12-10` | `aktív ref összevont entitásra: 0`, `aktív match-ref meccs nélkül: 0`, verdict OK |
| `footballctl identity crosswalk-check` | `nincs konfliktus` |
| Nyitott `ops.issue` ezekre a refekre | 0 |
| Függő review ezekre a refekre | 0 |

## 6. Nyitott

- A fordított observation-sorok (2026-11-17 09:26 és 09:31) a
  `stage.observation`-ben maradnak; a helyesbítésük külön döntés, mert a
  nyers megfigyelést nem írjuk át.
- A két kód közötti meccs (`soccerway-E3PXan8C`) nem kapott kanonikus
  meccssort; ez nem része ennek a döntésnek.

## 7. Ok-keresés (2026-12-12)

Mérés a dev DB-ből. Ugyanarra a meccsre 3 `match_core` és 6 `team_identity`
observation készült 2026-11-17-én (09:18, 09:26, 09:31), mind ugyanarra a
capture-re hivatkozva (`01a1e836-9545-7230-822a-ff30084e895c`).

| Idő | `6XL3Bqvb` neve | `Kt3jc6fh` neve | `match_core` home |
|---|---|---|---|
| 09:18 | Litvánia U19 | Németország U19 | 6XL3Bqvb |
| 09:26 | Lithuania U19 | Germany U19 | 6XL3Bqvb |
| 09:31 | **Germany U19** | **Lithuania U19** | **Kt3jc6fh** |

A 09:31-es futásban a link sorrendje a helyes (home = `Kt3jc6fh` = Germany), a
megjelenített nevek viszont a másik sorrendben jöttek. A parser ezt nem vette
észre.

### Miért nem vette észre

`soccerway.rs` 138–153 `display_flipped`: a megjelenített hazai nevet
**teljes egyezéssel** hasonlítja a link slugjához.

- A név korosztály-suffixet hordoz: `"Lithuania U19"` → fold `"lithuania u19"`,
  a slug viszont `"lithuania"` → nem egyezik.
- Lokalizált névnél még inkább eltér (`"Litvánia U19"`).
- Ha a link slugja helyőrző (`x`, `y`), a hasonlítás soha nem talál.

Ezért `flipped = false` minden ilyen sornál, és a nevek a megjelenítési
sorrendben maradnak, míg a kódok a link sorrendjéből jönnek.

### Miért lesz ebből látható név

- `observe.rs` 20–32: `ON CONFLICT (… content_hash) DO NOTHING` — a megváltozott
  név **új** observation sor, nem felülírás. Ezért él egymás mellett a 3 név.
- Az olvasók a legfrissebbet veszik: `ORDER BY observed_at DESC LIMIT 1`
  (`storage/identity.rs` 707, `storage/day.rs` 188, `ingest/canonicalize.rs` 577,
  1402). A 09:31-es keresztbe tett sor a legfrissebb, ezért az látszik.

### Hol lehet megakadályozni

1. `soccerway.rs` `display_flipped`: a korosztály/nem suffix levágása után
   hasonlítson (a `team_hints` már ad ehhez bontást), és fogadja el a
   fordított irányt is (`display_away` illeszkedik a home slughoz).
2. `soccerway.rs` 611–628: ha a slug helyőrző (`x`/`y`) vagy a hasonlítás
   bizonytalan, a sor ne adjon `team_identity` nevet — inkább maradjon ki.
3. `soccerway.rs` 620–628: a `teams.entry(code).or_insert_with` csendben
   megtartja az első nevet; ha ugyanarra a kódra a lapon más név jön, azt
   jelezni kell (konfliktus), nem elnyelni.
4. `observe.rs`: írás előtt őr — ha ugyanarra a `source_record_key`-ra a
   legfrissebb `team_identity` név eltér, a névváltás csak bizonyítékkal
   (slug-egyezés) írható; különben `quality_flags` jelölés vagy kihagyás.
5. A capture-hivatkozás nem bizonyíték: a 13 observation egy olyan capture-re
   mutat, amelynek artifactja **nem tartalmazza** a meccs-azonosítót és nincs
   benne egyetlen `event__match` sor sem. Az újrafuttatás bemenete nincs
   archiválva, ezért a hiba nem játszható vissza. Őr kell: a capture csak akkor
   legyen a sor forrása, ha a törzs tartalmazza a `mid`-et.
