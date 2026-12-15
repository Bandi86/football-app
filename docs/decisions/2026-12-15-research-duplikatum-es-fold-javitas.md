# 2026-12-15 — Research-duplikátumok, női csapatkontextus és latin fold javítás

Állapot: **audit + kódjavítás**, adatmódosítás nélkül (a 0046 migráció a
függvényt/indexeket frissíti).

## Kiinduló megfigyelés

A párhuzamos Kitti Bot munka commitjai után a 2026-12-13-i napi feedben 12
`scheduled` sor volt, miközben a research napi fájl
(`2026-12-13.json`, 2026-12-14 06:37 UTC) 495 meccset, ebből 475
`finished`-et és csak 9 valóban unresolved sort tartalmazott. A feedben
például egyszerre szerepelt:

- `Liga F: Granada (női) – Ath. Bilbao` (scheduled) és
  `Granada (női) – Athletic Club W` (finished 0–2);
- `Frauen-Bundesliga: Freiburg – Wolfsburg` (scheduled) és
  `Freiburg (W) – Wolfsburg W` (finished 0–2);
- `Women's Serie A: Napoli – Ternana Women` (scheduled) és
  `Napoli Women – Ternana Femminile (W)` (finished 2–2);
- `Liga F: Tenerife – Eibar` (scheduled) és
  `Tenerife (női) – Eibar (női)` (finished 0–0).

A 12-12-i feedben `Metalul Buzău – CSM Resita` és
`Metalul Buzău – CSM Reşiţa` is külön sor volt, mindkettő 5–0-val.

## Gyökér-okok

1. **A linker a `manual_review` aktív team-refeknél kihagyta a kontextus- és
   ország-ellenőrzést.** A S318 védelme csak a nem-`manual_review` refekre
   futott, ezért a tipplap férfi-slugjai (`tenerife`, `freiburg`, `napoli`,
   `wolfsburg`) női versenyben is a férfi entitásra linkelhettek. Ezekből
   lettek a `scheduled` férfi-entitású duplikátumok, miközben a research a
   helyes női entitáson hozta a `finished` eredményt.
2. **A latin fold tábla hiányos volt.** A `ș`, `ț`, `ţ`, `ă` és számos
   további latin ékezetes betű nem hajtódott ASCII törzsre, ezért a
   `NameKey` és az SQL `identity.fold_name` másképp látta ugyanazt a
   csapatnevet (pl. `CSM Reșița` / `CSM Reșita` / `CSM Resita`).
3. **A napi feed név-alapú duplikátum-szűrője nem kezelte a női jelölő
   eltérését azonos versenyen belül.** A „Tenerife” / „Tenerife (női)”,
   „Como Women” / „Calcio Como 1907” típusú párok ezért nem kerültek össze.

## Javítások

- `rust/crates/identity/src/linker.rs`: a kontextus- és ország-ütközés
  ellenőrzése már a `manual_review` aktív team-refekre is lefut; ilyenkor a
  ref kimarad, és a név+kontextus dönt (női entitás vagy review).
  Új teszt: `manual_review_male_ref_is_not_used_in_women_context`.
- `rust/crates/domain/src/identity.rs` + `db/migrations/0046_full_latin_fold.sql`:
  a 261 latin ékezetes betűt lefedő, rendezett `FOLD_MAP` tábla és az SQL
  `translate`-pár azonos leképezéssel; a `fold_name` indexek újraépülnek.
  A `sql_fold_name_matches_rust_fold_name` teszt új román/vietnámi
  mintákkal bővült.
- `rust/crates/storage/src/repositories/day.rs`: a név-alapú same-day szűrő
  új, opcionális verseny-azonosítós változatot kapott
  (`name_variant_same_day_losers_scoped`). Azonos versenyen belül a záró
  női jelölők (`W`, `Women`, `női`, `Femminile`, …) levágásával is
  összeveti a neveket; külön versenyek között nem (férfi PL vs női WSL két
  valódi meccs lehet). Két új teszt fedi le a pozitív és negatív esetet.

## Ellenőrzés

- `cargo test -p football-domain`, `football-identity` linker/review,
  `football-storage` identity_repos/day_query/day_feed_rule/same_day_integrity/
  duplicate_fix/integrity: zöld; a teljes `./scripts/check.sh` exit 0.
- A 2026-12-13-i feed a temp daemonnal: **488 → 482 sor**, a 12 `scheduled`
  sorból **6 rejtve** (Granada–Ath. Bilbao, Como–Parma, Napoli–Ternana, West
  Ham–Aston Villa, Freiburg–Wolfsburg, Tenerife–Eibar), mind a hatnál a
  finished testvér marad.
- A 2026-12-12-i feed: **611 → 606**, 5 azonos-eredményű duplikátum rejtve
  (Perth Glory, Metalul Buzău–CSM Reșița, Ryūkyū–Nara, Fleury–Le Havre,
  Saint-Malo–Lens).
- Maradó 6 scheduled 12-13-on: Brighton–Everton (WSL), Southall–Kingstonian,
  Al-Dhafra–Al-Nasr, FC Rapid Bucuresti–UTA Arad, Crystal Palace–Man Utd (WSL),
  Universidad Catolica–LDU Quito. Ezek egy része valódi source-hiány, másik
  része eltérő csapatnév/alias (pl. Rapid 1923 vs Bucuresti, Liga de Quito)
  miatt külön entitás — adatalapú merge/relink döntést igényel.

## További gyökér-ok: aszimmetrikus klub-szó és tartalékjelölő

A 2026-12-01…12-15 közötti napok visszamenőleges ellenőrzése 73 azonos
kontextusú, de eltérő kanonikus nevű csapat-entitás-párt talált (224 érintett
meccs), például `Pyramids FC` / `Pyramids`, `FK Sileks` / `Sileks`,
`Benfica II` / `Benfica B`, `Kolding IF W` / `Kolding (női)`. Az ok: a
linker csak a forrásnév klub-szó nélküli kulcsát kereste, a tárolt kanonikus
névét nem; így az egyik irányban azonosított név a másik irányban új entitást
hozott létre. A linker most mindkét oldal egzakt kulcskészletét (teljes fold,
klub-szó nélküli alak, női marker-variánsok, tartalékjelölő II/2/B variánsok)
veti össze kontextus-egyezés mellett, egyértelműség esetén ExactName, különben
változatlanul review. Ez nem fuzzy merge; a meglévő duplikált entitások
összevonása továbbra is auditált adatmunka.

## Visszaállítás

A migráció visszaállítása a 0020-ban definiált `fold_name` függvény és a
három index újraépítésével történik; a linker/szűrő változtatások revertje
külön commitokkal visszavonható. Adatbázis-üzleti adat nem módosult.
