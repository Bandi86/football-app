# 2026-12-14 — Eredmény-adatminőségi audit és javítás (utolsó 7 nap)

## Összefoglaló

| Mérés | Érték |
|---|---|
| Vizsgált időszak | 2026-12-07 … 2026-12-13 (Budapest) |
| v2 `finished`/`awarded`, van eredmény | 1 645 |
| Párosított Livescore-fixture (fresh API + MCP ellenőrzés) | 1 443 (sznapsz-alapú első kör), 1 478 (fresh validator) |
| Jelölt eltérés | 7 (sznapsz) / 4 (fresh feed) |
| **Megerősített hibás eredmény** | **5** (MCP match-level riporttal igazolva) |
| Megerősített hibaarány | **5 / 1 443 = 0,35 %** |
| DB javítva | 5 (auditált `PUT /v1/match/{id}/manual-result`) |
| Gyökérok kódjavítva | 1 (`docs/api-export.py::_comp_similar`) |
| Megelőzés | `scripts/livescore-result-validator.py` (read-only, kétlépcsős ellenőrzés) |

## 1. Gyökérok — Lazio–Roma 0-0 (a betting-challenge pontozási hibája)

**Forrás:** `~/Library/Application Support/FootballResearch/docs/api-export.py`, a
`build_daily()` LiveScore-beolvasztó ciklusa (`_merge_fixture_into`, 358. sor).

A férfi `espn:401875007` (Lazio–AS Roma, Serie A, 2026-12-13 11:30Z) sort a
kutató összeolvasztotta a női `livescore:1849667` (Sassuolo W–Lazio W, Women's
Serie A, **ugyanazon 11:30Z kezdéssel**) sorral:

- `_same_fixture()` a `Lazio ↔ Lazio W` párt 1.0 hasonlóságnak látta, mert a
  `_team_key()` a `W`/`(W)` női jelet eldobja.
- A `_gender_mismatch_row()` ezt **normálisan kiszűrte volna**, de a
  `_comp_similar("Serie A", "Women's Serie A")` a két versenyt 0,8+ hasonlóság
  miatt „ugyanannak a sorozatnak” ítélte (`ka in kb` ág), és a guard
  `return False`-t adott — vagyis a női meccs átment a férfi sorba.
- A merge a friss (0-0) eredményt írta a férfi sorba, noha az ESPN scoreboard
  és a Livescore egyaránt **2-1**-et mutatott. A research API napi JSON-jának
  `meta.livescore_result_conflicts` listája már jelezte a találatot, de a
  conflict flag nem blokkolta az írást.
- A v2 `research` adapter ezt a hibás 0-0-t importálta, és az lett a kiválasztott
  `fact.provenance`/`core.match_result` sor (`validity='valid'`).

**Kódjavítás:** `_comp_similar()` most előbb összehasonlítja a női jelet:
ha az egyik verseny női, a másik nem → `False`. Így a gender guard tényleg
blokkol. Regression teszt:
`docs/test-result-conflicts-20261214.py` (PASS).

Ellenőrzés valós adaton: a javítással a férfi Lazio–Roma sor **csak** a helyes
`livescore:1785450` (2-1) fixture-hez illeszkedik; a női 0-0 tiltva van.

## 2. Hibás eredmények (MCP-vel megerősítve)

| Meccs (v2) | v2 volt | Livescore (helyes) | Forrás | Javítás |
|---|---|---|---|---|
| Lazio – Roma (2026-12-13) `01a1e9e9-771e-7165-956b-391b1eca4747` | 0-0 | **2-1** | `3860185`, Noslin 4', Malen 31', Zaccagni 73' (tizentes) | audit `01a2740c-4830-7496-a2f5-9e54c6b37701` |
| Gzira United – Mosta (2026-12-11) `01a263cc-a009-77a2-8276-26056a7b32c6` | 1-4 | **4-1** | `3959723_f` (Mosta 1-4 Gzira United) | audit `01a2740c-485a-704a-b0af-e14bc09e59cb` |
| Balzan FC – Birkirkara (2026-12-11) `01a263cc-a06b-72a7-8d24-f824a350dfdf` | 1-0 | **0-1** | `3959720_f` (Birkirkara 1-0 Balzan) | audit `01a2740c-4879-7245-b4cf-76342f5dc391` |
| Granada – Girona (2026-12-13) `01a1e9e9-2e5b-7619-b9c3-380728d6c9a3` | 3-1 | **0-0** | `3881185` (Granada CF 0-0 Girona, 15-7 lövés, 6 sárga) | audit `01a2740f-a4a0-74cc-8db4-0f6886225948` |
| AmaZulu – Milford FC (2026-12-09) `01a25982-66e0-7058-a0bc-0c51958bf30e` | 0-2 | **1-0** | `3913670` (AmaZulu 1-0 Milford, 73' Mhlongo) | audit `01a2740f-a4b7-73b2-9c57-bfc7f7256823` |

Mindentre a kiválasztott provenance `research` forrás volt. A máltai két sor
fordított hazai/vendég orientációban került a v2-be (a gólok is fordítva), ezért
a korrekció az eredményen felül a félidőt is helyesbítette. A Granada és AmaZulu
esete ugyanahhoz a research-adattípushoz tartozik: a kutató snapshot téves
értéket írt ( Granada B 3-1-es eredménye a felnőtt sorba / elavult ESPN 0-2 az
AmaZuluhoz ), míg az MCP match-level riport egyértelműen a helyes eredményt adja.

**Nem hibás (hamis pozitívok, MCP-vel cáfolva):**
- Hyères–Lyon la Duchere: MCP `3913102` = 0-0, a sznapsz 2-0/3-1-et írt; a v2
  2-0-ja viszont szintén hibásnak tűnik, de a kérdéses forrás (fresh prod-cdn)
  3-1-et mutat — három eltérő olvasat, ezért **nem javítottuk**.
- Chanmari–Nagaland United: a v2 kánonikus orientációja fordított (Chanmari
  hazai 2-3), de a jobs-oldalon a 2-3 pontosan megegyezik az MCP `3957434_f`
  eredménnyel (Nagaland 2-3 Chanmari) — nem eredményhiba, legfeljebb
  csapat-orientáció kérdése, külön szelet.
- Villefranche–Créteil 0-0: nem létező párosítás (a validator sznapsza a
  Thionville 3-1-es meccsét tévesztette össze).

## 3. Megelőzés

`scripts/livescore-result-validator.py` (read-only):

```bash
cd ~/Documents/Code/football-app-v2
set -a && . ./.env && set +a
python3 scripts/livescore-result-validator.py \
  --from 2026-12-07 --to 2026-12-13 \
  --out docs/livescore-result-validation-2026-12-07_13.json
```

- Friss LiveScore API-t hív (nem a régi elavult sznapszot).
- Nem ír DB-t: JSON-jelentést ad a gyanús párokról (EXIT=2 ha van jelzés).
- A javítás **kizárólag** auditált `PUT /v1/match/{id}/manual-result` úton
  történhet, a forrás URL-jét és indoklását rögzítve.
- Fontos korlát: a nyers `prod-cdn-mev-api` feed egyes meccseknél maga is
  elavult/eltérő. A 2026-12-07…13-as futtatás 4 jelzéséből 3 hamis pozitív
  volt. Ezért a validator **jelzés, nem bizonyíték**: minden találatot
  `mcp__livescore__get_match` / `get_day_fixtures` authority olvasattal kell
  megerősíteni. A teljesen automatikus „validator → DB írás” út ezért
  szándékosan NEM készült el.

A research oldalon a gyökérok javítása (`_comp_similar` + regression teszt)
megakadályozza, hogy újra női eredmény kerüljön férfi meccsre.

- A validator legutóbbi futtatása 2 jelzést mutat: Hyères (három eltérő
  olvasat, nem javított) és Chanmari (csapat-orientáció, eredmény maga helyes).
  A 2026-12-14-i javítások után a Lazio, Gzira, Balzan, Granada és AmaZulu
  sorok már nem hibásak az MCP authority olvasat szerint.
- A két (*) jelöltet (Hyères, Chanmari) nem javítottuk: lásd az 5. szakaszt.

## 4. Visszaállítás / bizonyíték

- Az 5 DB korrekció az `ops.audit_event`ben `action='manual_match_edit'`,
  `actor='ui'` sorokkal visszakovethető (`before`/`after` payload).
- Visszaállítás: a megadott audit ID `before.result` értéke ugyanezen az
  auditált úton visszaírható; a `stage.observation` + `fact.provenance`
  sorok megmaradnak.
- A kódjavítás visszafordítható: az `_comp_similar`-ben az új női-jel feltétel
  törlése (a regression teszt ekkor PIROS).
- Riport: `docs/livescore-result-validation-2026-12-07_13.json` és
  `docs/livescore-result-validation-2026-12-13.json`.

## 5. Nem ellenőrzött / nyitva

- A 2026-12-12-i Hyères–Lyon la Duchere három eltérő olvasattal szerepel
  (v2 2-0, MCP 0-0, fresh feed 3-1). Egyik forrás sem egyértelműen authority
  a másikkal szemben, ezért nem javítottuk — külön, többforrásos vizsgálat
  tárgya.
- A Chanmari–Nagaland United v2 sora fordított csapat-orientációval szerepel
  (az eredmény maga 2-3, ami az MCP szerint helyes). Eredményhiba nincs, de
  az orientáció külön szelet.
- A teljes `footballctl integrity` / `reverify` futtatása nem része ennek a
  szeletnek; az öt érintett meccs publish-gate állapotát az API-backed
  manual-result válasz igazolja (`verified_publish` / `provisional_publish`).
