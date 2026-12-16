# App-reform baseline és mérések (2026-12-16)

Ág: `feat/app-reform-2026-12-16` (kiinduló `0317a7b` + terv `5259223`).

## 1. Eszközlánc

- `xcodegen generate`: EXIT 0 (a `apps/FootballApp.xcodeproj` újragenerálva).
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (`apps/FootballAppCore`): **199 teszt / 32 suite zöld** (EXIT 0).
- `xcodebuild test -project apps/FootballApp.xcodeproj -scheme FootballApp -destination 'platform=macOS'`:
  az app unit tesztek **136/136 zöldek** (`FootballAppTests.xctest`, 0 failure),
  de a parancs EXIT 65 lett, mert a scheme az UI-test runner-t is indította, és
  az `FootballAppUITests-Runner` elakadt: `Timed out while enabling automation
  mode` (TCC/automation engedély). Az UI-tesztek külön belépőponton
  (`./scripts/run-ui-tests.sh`) futnak, ebben a baseline-ban nem futottak.
- `git status`: tiszta (a generált xcodeproj/.build ignorált).

## 2. Jelenlegi kliens-leltár

- `apps/FootballApp`: 69 forrásfájl, ~13 600 sor.
- Legnagyobb nézetek: `MatchListView` 797, `OperationsView` 761,
  `HomeHeader` 722, `KittiBotView` 666, `MatchDetailContent` 665,
  `HomeView` 645, `Scoreboard` 510, `MatchCardModel` 508 sor.
- `apps/FootballAppCore`: ~115 fájl (modellek, szolgáltatások, prezentáció).
- `apps/FootballAppTests`: 136 teszt-függvény (Xcode-mérés: 136/136 zöld).
- `apps/FootballAppCoreTests`: 71 teszt-függvény, Xcode/Swift-mérés: 199 teszt.
- `apps/FootballAppUITests`: 41 teszt-függvény.
- Jelenlegi fő navigáció: Főoldal, Versenyek, Csapatok, Üzemeltetés, Kitti Bot,
  Modell; globális keresés (⌘F), AI (sparkles), jobb oldali részletező panel.

## 3. Futó daemon API-mérések (2026-12-16, régi bináris)

`curl` a helyi `127.0.0.1:49372` API-ra (runtime token; 2–3 futtatás):

| Végpont | Válaszidő | Megjegyzés |
|---|---:|---|
| `/v1/health` | 6,6–8,3 ms | nyilvános |
| `/v1/day/2026-12-15` | 403–894 ms | melegítés után ~0,4 s |
| `/v1/teams` | 2 691–3 015 ms | a javított SQL még nincs a futó daemonban |
| `/v1/ops/status` | 2 835–5 908 ms | ops token; integritás-riport dominál |
| `/v1/search?q=arsenal` | 139–171 ms | |
| `/v1/model/overview` | 55–263 ms | |
| `/v1/ops/summary` | 28–42 ms | |
| `/v1/competitions?date=...` | 23–34 ms | |

Megjegyzés: a 2026-12-16-i backend-szelet gyorsításai (teams 3,9 s → 83 ms;
ops N+1 megszűntetése; párhuzamos API-olvasások) a repóban vannak, de a futó
daemon még a korábbi binárissal fut, ezért a fenti számok a reform előtti
kiinduló állapotot mutatják. Újratelepítés külön üzemeltetési döntés.

## 4. Backend állapot

- `cargo fmt --all --check`: EXIT 0 (utolsó mérés a rendezési körben).
- `cargo clippy --workspace --all-targets -- -D warnings`: EXIT 0.
- `cargo test --workspace -- --test-threads=1`: EXIT 0 — 139 teszt-bináris,
  936 teszt, 0 bukás (a 2a szelet utáni mérés; a reform előtt 934 volt).
- Modell-adatok: `analytics.prediction` 1x2 91 122, btts 60 748, ou 60 748 sor;
  `fact.odds_quote` 1x2 ~3,38 M, ou ~591 ezer, dc ~33 ezer, btts ~23 ezer sor.

## 5. Nyitott / következő lépés

- A 2a szelet (több piacos gólmátrix-modell) a `football-prediction` crate-ben
  és a `prediction_fit`-ben készül; új modellverzió: `dixon-coles-eb-v2`.
- A Swift UI tesztek baseline-ja külön `./scripts/run-ui-tests.sh` futtatással
  pótolható, ha az automation engedély elérhető.
- A baseline méréseket minden UI-szelet után újra kell venni.
