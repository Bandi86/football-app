# Checkpoint — 2026-12-26

## Induló állapot

- Branch: `feat/kitti-labor-backtest`. A munkakönyvtár tiszta volt.
- A 2026-12-25-i „nem hivatkozott” megfigyelés-tisztítás a
  `stage.observation` táblából törölte a történeti `match_odds` sorokat
  (548 436 db), ezért a 2026-12-26-i napi labor 0 mintát mért, a Best of
  0 napot talált, és a `store_run` törölte a szelvény-történetet.
- Felmérés kész: `docs/superpowers/plans/2026-12-26-modell-es-kitti-bot-kovetkezo-szeletek.md`.

## Tervezett szeletek

S1 adat-helyreállítás, S2 üres futás védelme, S3 labor-érvényesség,
S4 modell, S5 Best of változatok, S6 felület. A felhasználó mindet engedélyezte
(„mehet minden sorban”).

## Eredmény

- [x] **S1 — adat-helyreállítás.** A
      `backups/archive-20261225/observation-unreferenced.csv.gz` fájlból a
      `match_odds` sorok visszatöltése a `stage.observation`-ba: 548 436 sor
      beolvasva, 548 030 beszúrva (406 már létezett, a unique kulcson
      kihagyva). Minden `capture_id` és `source_id` létezett (0 hiányzó FK).
      Eredmény: `match_odds` 548 795 sor, 2026-09-29 – 12-26.
- [x] **S1 utómunka — újraszámolás.** A 2026-12-26-i 0 mintás sorok törlése
      után a worker újrafutott: v1 11 920 minta / 1 822 meccs, a Best of
      8 verzióra újraíródott (v1: 17 szelvény, 2 nyert, 15 vesztett,
      tipp-találat 61,4%, ROI +40,2%).
- [x] **S2 — üres futás védelme.** `EmptySampleError` a
      `lab_store::store_reports`-ban, `EmptyBestOfError` a
      `best_of_store::store_run`-ban: 0 minta / 0 nap esetén nincs törlés és
      nincs írás; a worker `warn`-ol, a throttle 60 perc múlva újrapróbál.
      Két új egységteszt (lazy pool, DB nélkül) zöld.
- [x] **S3 — labor-érvényesség.** `arm_verdict` a „tartsd” jelölést 51 karra
      Šidák-korrigált szinten adja (`VERDICT_Z_CORRECTED = 3.03`), a
      „nyugdíjazd” marad 95%-on. Teszt frissítve; élő riport:
      `prob>=0.50` → `nyugdíjazd` (CI felső −2,8%), `prob>=0.65` → `figyeld`.
- [x] **S5 — Best of változatok.** `best_of::StrategyConfig` és `VARIANTS`
      (5 láb / 1,50–2,00; 3 láb / 1,20–1,60; 1 láb / 1,50–2,00),
      `run_backtest_variants`, CLI `--variants` (csak kiír, nem tárol).
      Mért (v1, 11-26 – 12-25, 17 nap): 5 láb +40,2% / 11,8% siker;
      3 láb +67,0% / 64,7%; 1 láb −1,9% / 58,8%. Kis minta → jelölés, nem él.
- [ ] **S4 — modell-javítás:** nyitott, külön szelet.
- [ ] **S6 — felület:** nyitott, külön szelet.

## Kiegészítés — teljes megfigyelés-helyreállítás és db-check javítás

- [x] **S1b — részletes megfigyelések visszatöltése.** Ugyanabból a CSV-ből a
      `match_insight` (110 734), `match_stats` (152 396), `match_events`
      (33 127), `match_team_stats` (980) és `standing` (76) sorok: 297 313
      beolvasva, 294 640 beszúrva (2 673 már létezett), hiányzó FK 0. Eredmény:
      `match_insight` 115 854 (11-23 – 12-26), `match_stats` 152 685
      (11-14 – 12-26), `match_events` 33 669, `match_team_stats` 1 272.
- [x] **db-check drift javítva.** A script 73 táblát várt, a lánc a 0059/0060
      után 75. Emellett a dev DB nem migrációs objektumai (24+1
      `ops.maintenance_audit_log` partíció, `ops.history_audit_fix_log`,
      `ops.match_dedupe_log`) és az ideiglenes `pg_temp_*` táblák most
      kimaradnak a számból. `./scripts/db-check.sh`: dev 75 / test 75, exit 0.
      `./scripts/check-foundation.sh`: exit 0 (első futásban két időzítés-
      érzékeny teszt elhasalt, egyedül és ismételve zöld; a teszt-DB-t
      `db-reset.sh` tisztította).
- [ ] A törölt 1,95 M `match_core` megfigyelés továbbra sincs visszatöltve
      (hely: 10 GB szabad lemez); külön döntés.

## Futott ellenőrzések

- `psql` S1: `staged=548436`, `missing_capture=0`, `missing_source=0`,
  `INSERT 0 548030`, `odds_rows_after=548795`.
- `cargo fmt --all --check` → exit 0.
- `cargo test -p football-kittybot --lib -- --test-threads=1` → 44 passed.
- `cargo test -p football-kittybot --lib store -- --test-threads=1` → 2 passed.
- `cargo build -p footballd --features obscura`, `install-footballd-agent.sh`
  → daemon újraindítva; log: `napi Kitti Labor verzió kész … v1 samples=11920`.
- Élő `kitty-bot best-of --variants` (v1 és a legfrissebb v2) → számok fent.
- `kitty-bot lab-report --days 3` → 152 futás, korrigált verdiktek.

## Nem ellenőrzött / nyitott

- A teljes `cargo test --workspace` a zárás előtt fut; eredménye a következő
  checkpontban (a szelet-csomag nagy volt).
- A visszatöltés csak a `match_odds` sort hozta vissza; a
  `match_insight` (110 734), `match_stats` (152 396), `standing` (159 566),
  `match_events` (33 127) és a törölt `match_core` sorok továbbra is csak a
  CSV-ben és a 11:36-os dumpban vannak. Ezek a meccs-részletező és a Forebet
  megjelenítés miatt külön döntési pont.
- A `forebet-hist-v1` verzió 0 mintás (nincs árazott predikciója); a védőág
  helyesen kihagyja, de a korábbi üres sora 2026-12-25-ről megmaradt.
- S4 és S6 nem indult el.

## Következő döntési pont

1. A teljes megfigyelés-helyreállítás (insight/stats/events/standing) a
   CSV-ből vagy a 11:36-os dumpból?
2. S4 (modell) vagy S6 (felület) legyen a következő szelet?

## S6 — főoldal és meccsrészletező vizuális frissítése

**Munkakönyvtár:** külön `/private/tmp/football-app-v2-ui-refresh` worktree,
`feat/ui-home-match-detail` branch, kiinduló commit `9746c2f`. Az eredeti
`feat/kitti-labor-backtest` munkakönyvtár adatjavító módosításaihoz nem nyúltam.

- [x] A főoldali hét KPI-chipből három maradt; a hatos, fix magas widgetrács
      három alacsony panel lett (nap fókusza, értékjelöltek, adatlefedettség).
      A nyitóképernyőről kikerült a ritkán kitöltött Elo- és piacmélység-kártya.
- [x] A meccsrészletező lapjai egyenként jelennek meg, a scoreboard és a
      tartalom olvasási szélessége korlátozott, a dupla cím megszűnt.
- [x] Élő meccsnél a napi nézetből átadott állás tartalék a később frissülő
      részletező válasza mellé. A 2026-12-26-i Sheffield United–Middlesbrough
      nézetben a lista és a hero is 1–0-t mutatott.
- [x] A magyar feliratok és AX-címkék visszaolvasva; a főoldal, részletező és
      „Elemzés” szekció valódi macOS appban megnyitva.
- [ ] A részletezőben Tab esetén a főoldali rejtett fókuszmodell átadja a
      kezelést a natív fókuszláncnak. A valódi appban a részletező Tab-próbája
      nem adott egyértelmű célvezérlő-fókuszt, ezért teljes billentyűzetes
      hozzáférésként nem igazolt.

**Futott ellenőrzések:**

- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`
  (`apps/FootballAppCore`) → **226 teszt, 0 hiba**.
- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test
  -project apps/FootballApp.xcodeproj -scheme FootballApp -destination
  'platform=macOS' -only-testing:FootballAppTests CODE_SIGNING_ALLOWED=NO`
  → **162 teszt, 0 hiba**, `** TEST SUCCEEDED **`.
- `git diff --check` → exit 0.
- Teljes scheme-próba: a 162 app unit teszt zöld volt, de az UI-runner nem zárt
  le; megszakítottam és a célzott app unit tesztet sikeresen külön lefuttattam.

**Nem ellenőrzött:** VoiceOver felolvasás, teljes Tab-fókuszkör, világos mód és
a keskeny ablak vizuális ellenőrzése. Ezek nem voltak bepipálva. A részletező
1920×1080-as macOS ablakban vizuálisan ellenőrizve; a screenshot az
Áttekintésre korlátozott tartalmat mutatott. A Tab-próba során a felső
navigáció állapota változott, de az AX fókuszjelentés a főablakon maradt.

**Visszaállás:** a szelet UI- és dokumentációs fájljai külön branch-en vannak;
`git revert` a szelet commitján visszaállítja őket.

**Következő döntési pont:** a fennmaradó VoiceOver/Tab/téma ellenőrzés és a
keskeny ablak mérése; az UI-szelet ezek nélkül nem teljesen igazolt.
