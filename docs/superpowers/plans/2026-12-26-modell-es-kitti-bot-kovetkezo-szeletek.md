# Modell és Kitti Bot — állapotfelmérés és következő szeletek (2026-12-26)

Státusz: S1, S2, S3 és S5 megvalósítva (2026-12-26, lásd
`docs/checkpoints/2026-12-26/checkpoint.md`); S4 (modell) és S6 (felület)
nyitott, külön szelet.

Kapcsolódó: `docs/superpowers/plans/2026-12-21-modell-oldal-felulvizsgalat.md`,
`docs/superpowers/plans/2026-12-21-kitti-bot-felulvizsgalat-es-bovites.md`,
`docs/operations/kitti-labor.md`,
`docs/superpowers/specs/2026-12-24-kitti-labor-best-of-5-design.md`.

## 1. Mért állapot — modell

Legnagyobb minta (`dixon-coles-eb-v1`, 2026-11-13 – 12-17, 4 443 meccs,
`analytics.measurement`, Brier, kisebb a jobb):

| Piac | Modell | Piac | Bázis (állandó arány) | Modell − bázis | Piac − modell |
|---|---|---|---|---|---|
| 1x2 | 0.2150 | 0.1955 | 0.2222 | **−0.0072** (jobb) | −0.0195 (piac jobb) |
| OU | 0.2443 | 0.2314 | 0.2500 | **−0.0057** (jobb) | −0.0129 (piac jobb) |
| BTTS | 0.2555 | 0.2411 | 0.2500 | **+0.0055** (rosszabb) | −0.0144 (piac jobb) |

Következtetés: a modell a naiv bázist csak az 1x2-n és az OU-n veri, a BTTS-en
nem; a piac mindhárom piacon jobb. Ezért a core Kitti Bot `no_bet` döntése
helyes, és a pozitív „edge” jelölések modellhibát jeleznek, nem nyereséget.

A legfrissebb verzió (`…-blend-w30-h1460-cntcal`) mérése 2026-12-26-án csak
134 lezárt meccsre van meg (1x2 0.2044 vs piac 0.1483, dc 0.2027 vs 0.1829),
ezért az új verzió előnye még nem bizonyított — több lezárt nap kell hozzá.

## 2. Mért állapot — Kitti Labor (2026-12-25-i futás, v1, 30 nap, 1 815 meccs)

- `all-flat`: 11 883 láb, ROI **−10,5%** (95% CI −12,7% … −8,3%), találat 42,4%.
- 51 karból csak a `prob>=0.65` pozitív pontbecslésű (+0,4%, 156 láb), de a CI
  (−11,2% … +12,1%) tartalmazza a nullát → `figyeld`, nem él.
- Minden `edge>=…` kar negatív (−9,7% … −13,8%); a magas odds sávok a
  legrosszabbak (−13,8% … −18,0%).
- A 30 napos ablakban a v2-verziók mintája kicsi (25–377 meccs), ezért a
  v2-re vonatkozó kar-verdikt még zaj.

Kockázat: 51 kar × napi ismétlés többszörös összehasonlítás. Egy-egy „tartsd”
jelölt véletlen is lehet; a `figyeld`/`tartsd` határt out-of-sample
(osztott ablak) nélkül nem szabad döntésre használni.

## 3. Mért állapot — „5 Best of”

| Verzió | Ablak | Szelvény | Nyert / vesztett | Tipp-találat | Szelvény-siker | ROI | Átl. kombinált odds |
|---|---|---|---|---|---|---|---|
| v1 | 11-23 – 12-22 | 17 | 2 / 15 | 61,4% | 11,8% | +40,2% | 13,16 |
| v2 | 12-18 – 12-23 | 6 | 0 / 6 | 53,3% | 0,0% | −100,0% | 13,08 |

A szelvény nyerési esélye 5 láb × 1,5–2,0 odds mellett ~8–10%; a 17 szelvényből
2 nyert nem különbözik ettől érdemben. A +40,2% ROI nagy szórású, kis mintás
eredmény, nem bizonyított él. A stratégia jelenleg lottó-jellegű.

## 4. Talált adatvesztés (2026-12-25, kritikus)

A `stage.observation` táblából 2026-12-25-én egy „nem hivatkozott”
megfigyelés-tisztítás törölt **548 436 `match_odds`**, 110 734 `match_insight`,
152 396 `match_stats`, 159 566 `standing`, 33 127 `match_events` és 1 950 869
`match_core` sort. A törlés a tiszta „nincs `fact.provenance` hivatkozás”
kritériumra épült, de az árazási és elemzési réteg (labor, Best of, modell–piac
mérés) közvetlenül a `stage.observation.match_odds` sorokat olvassa.

Következmény ma:
- a `match_odds` legkorábbi sora 2026-12-25 13:00, ezért a 2026-12-26-i
  napi labor **0 mintát** mért minden verzióra (kivéve az új verziót: 83 minta);
- a napi Best of minden verzióra 0 napot talált, és a `store_run` a
  `date_from..date_to` ablakban **törölte a korábbi szelvényeket**, majd
  semmit nem írt be — a `best_of_ticket` táblában 1 sor maradt;
- a 0 mintás futások „kész”-ként tárolódnak, ezért a worker ma nem fut újra.

Megőrzött helyreállítási források:
- `backups/pre-forebet-audit-20261225.dump` (2026-12-25 11:36, teljes dump);
- `backups/archive-20261225/observation-unreferenced.csv.gz` (2026-12-25 11:55,
  a törölt sorok teljes CSV-je, 964 MB).

## 5. Talált szoftverhibák

1. **Üres futás felülírja a jó eredményt.** Sem a labor, sem a Best of nem
   ellenőrzi, hogy a betöltött minta nem nulla; a 0 mintás futás „kész” lesz és
   felülírja az előző nap sorait. Javítás: ha egy verzióra a minta 0 (vagy a
   Best of 0 nap), a worker ne tároljon, hanem `warn`/`error` napló és
   újrapróbálkozás; a store ne töröljön, ha nincs mit beírni.
2. **Best of szelvény-történet törlése.** A `store_run` előbb töröl, aztán ír;
   üres backtest esetén a korábbi szelvények elvesznek. Javítás: csak akkor
   töröljön, ha az új futás nem üres, vagy tároljon napi pillanatképet.
3. **Nincs adatminőség-őr a labor bemenetére.** Ha a `match_odds` sorok
   elfogynak (mint most), a riport csendben 0-t mutat. Javítás: a napi futás
   naplózza a betöltött árlefedettséget, és `ops.issue`-t nyit, ha egy küszöb
   alá esik.

## 6. Javasolt következő szeletek (sorrendben)

| # | Szelet | Tartalom | Kockázat |
|---|---|---|---|
| S1 | **Adat-helyreállítás** | a törölt megfigyelések visszatöltése a CSV-ből (vagy a 11:36-os dumpból) a `stage.observation`-ba; darabszám-ellenőrzés aspectenként; utána a 12-26-i labor és Best of újrafuttatása | közepes: nagy INSERT, de csak visszatöltés; a CSV a törölt sorok teljes másolata |
| S2 | **Üres futás védelme** | 0 mintás labor/Best of nem ír felül és nem töröl; `warn` + 60 perces újrapróbálkozás; regressziós teszt | alacsony |
| S3 | **Labor-érvényesség** | out-of-sample osztás (tanító/validáló), többszörös összehasonlítás korrekció, kar-verdikt csak validáló ablakból; a `lab-report` jelölje a bizonytalanságot | alacsony, csak mérés |
| S4 | **Modell-javítás** | a gyenge piacok (BTTS, OU, dnb, clean sheet) külön kezelése; a piaci keverés súlyának újrahangolása a megnövelt mintán; csak mért javulás után új verzió | közepes |
| S5 | **Best of változatok** | 3 láb, 1,20–1,60 sáv, napi 1 tipp, és a jelenlegi 5 láb mérése egymás mellett, azonos ablakon; szelvény-ROI helyett várható érték a döntés alapja | alacsony |
| S6 | **Felület** | a labor és a Best of eredményének megjelenítése az appban (állapot, bizonytalanság, miért nincs tipp) | alacsony |

Elsőként az S1 + S2 kell, mert ezek nélkül minden további mérés zajos vagy
hamis. Utána S3, majd S4/S5 a mérési eredménytől függően.

## 7. Kapuk (minden szeletnél)

- S1: visszatöltött sorok száma = a CSV megfelelő aspect-száma (±0 duplikátum a
  unique kulcson); utána `kitti_lab` napi futás újra, nem 0 mintával.
- S2: új regressziós teszt (0 minta → nincs felülírás), `cargo test -p
  football-kittybot -p football-worker`.
- S3–S5: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --
  -D warnings`, érintett crate tesztek, mért számok a zárásban.
- Minden adatváltozásnál visszaállítási út és checkpoint.

## 8. Nyitott döntési pont

1. Az S1 adat-helyreállítás induljon-e a CSV-ből (célzott, csak a hiányzó
   aspectek) vagy a 11:36-os teljes dumpból (teljes visszaállítás)?
2. Az S2 után melyik irány legyen a következő: labor-érvényesség (S3), modell
   (S4) vagy a Best of változatok (S5)?
