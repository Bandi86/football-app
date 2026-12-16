# V1 projekt leltár és biztonságos átállási terv (2026-12-04)

**Felhasználói döntés:** a v1 nem folytatódik; a végső cél a v2 app és projekt.
A v1-ből minden szükséges adatot/képet át kell menteni, és csak utána lehet
fokozatosan törölni. A mentés most NEM történt meg (lásd kapacitás).

## 1. Mért leltár (read-only, 2026-12-04)

| Út | Méret | Tartalom | Átmentve a v2-be? |
|---|---:|---|---|
| `~/Documents/Code/football-app` (összesen) | **5,2 G** | teljes v1 repo, 1112 nem commitelt változás | — |
| `scrappers/tipplap` | 1,4 G | Tipplap scraper + adat | külön másolat: `~/Library/Application Support/FootballResearch/tipplap-scraper` (374 M) — **NEM azonos méret, ellenőrizendő** |
| `data/fm27` | 1,2 G | Football Manager 27 nyers adat | a belőle származtatott adat a v2 DB-ben van; a nyers fájlok egyedi |
| `node_modules` | 1,5 G | npm függőségek | **újragenerálható** (`npm install`) |
| `data/reep_cut` | 298 M | Reep CSV.gz (matches/seasons/relationships/competitions) | a v1 DB Reep-forrásából származtatott; a nyers cut egyedi |
| `dist` + `public` | 161 M + 160 M | build artifact + **10 396 kép** | a v2-ben 10 953 kép, `ops.asset` 8 254 sor (8087 csapatlogo + 167 versenylogo) — **részben átmentve, nem igazolt a teljes fedés** |
| `backups` | 140 M | csv/kis dump-ok (a 4 nagy dump-ot 11-24-ben töröltük) | nem átmentve, de kis méret |
| `scrappers/fm27` | 28 M | fm27 scraper kód | kód, archiválható |
| `docs`, `work`, `screenshots` | 21+20+20 M | dokumentáció, munka, képernyőképek | egyedi, **megtartandó** |
| `src`, `scripts`, `tools` | 2,1+5,9+135 M | v1 forráskód | **archiválható** (nem fut tovább) |

## 2. Adatbázis

- v1 `football_app`: **17 GB**, 1 474 743 meccs (1888–2027).
- v2 dev: **9 600 MB**, 315 391 meccs; 760 `v1-*` provenance-szal áthozva.
- A v1 teljes mentése (`pg_dump -Fc`) **most nem fér el**: szabad hely **9,8 GiB (96%)**.

## 3. Biztonságos átállás — sorrend (mindegyik lépés kapu)

### A. Most (adatírás nélkül)
1. A v2 2026-os backfill és verifikáció befejezése (fut: `proc_42f721d799a6`).
2. A v1→v2 phantom audit lezárása (kész: 490 027 felső korlát, crosswalk kell).
3. A képek fedésének pontos ellenőrzése: v1 `public` 10 396 kép vs v2 `ops.asset`
   + fájlrendszer — külön script kell, __nem__ lehet „kb. megvan” alapján törölni.

### B. Mentés (csak ha A zöld)
4. Hely szabadítása vagy külső tárgy csatlakoztatása (`/Volumes`-en most nincs).
5. `pg_dump -Fc football_app > football_app-final-YYYYMMDD.dump` (~17 GB),
   `pg_restore --list` + méret + SHA256 rögzítése.
6. A v1 repo egyedi részeinek archiválása: `docs`, `work`, `screenshots`,
   `assets-manifest`, `data/fm27`, `data/reep_cut`, `scrappers/fm27`, `src`, `scripts`.
   A `node_modules`, `dist` és a régi venv **nem** kell (újragenerálható).

### C. Törlés (csak ha B ellenőrizve)
7. Először a regenerálhatók: `node_modules`, `dist`, `__pycache__`, logok.
8. Utána a már átmentett és ellenőrzött könyvtárak (pl. `public`, ha a képfedés 100%).
9. A v1 DB törlése **csak** a dump ellenőrzése után — és akkor is először csak `DROP`/archive,
   nem `rm` a fizikai fájlokra.

## 4. Visszaállás

- A dump-ból `pg_restore -d football_app ...` bármikor visszaállítható.
- Az archívum (tar.zst) visszabontása a régi útra.
- A `node_modules` és `dist` újraépíthető a repo `package.json`-ból.

## 5. KRITIKUS: a v2 logók egy része a v1 fájlaira hivatkozik (2026-12-04)

A képfedés MD5-tel mért: v1 `public` 10 396 kép → v2-ben csak **4 455** egyezik
tartalom szerint, **5 941 hiányzik** (túlnyomó részt `assets/megapack/team/*.webp`).

**A gyökérok:** a v2 `ops.asset` 8 254 sorából **5 554 a v1 `dist` könyvtárára
hivatkozik** `file:///Users/susleczandras/Documents/Code/football-app/dist/assets/...`
URL-lel, és **611 sornak nincs `storage_key`**. Tehát ha a v1 `dist`/`public`
könyvtárat töröljük, a v2 app **5 554 csapatlogót veszít el** — még akkor is, ha
a v1 DB mentése megvan.

**Kötelező lépés a törlés előtt:**
1. Az 5 554 v1-local-file URL-hez tartozó kép átmásolása a v2 asset storage-ba
   (`~/Library/Application Support/FootballAppV2/agent/data/assets/<hash>/...`).
2. Az `ops.asset.url` frissítése `/v1/asset/<storage_key>` útra, vagy a
   `storage_key` kitöltése — auditalt, visszaállíthatóan.
3. Újra mérni: v1-local-file URL-ek száma **0**, MD5-hiány **0** (vagy dokumentált
   kivétel).
4. Csak ezután törölhető a v1 `dist`/`public`.

**Ezért a „képek megvannak a v2-ben” feltételezés NEM igazolt** — a `public` sort
priorizálni kell a mentési sorrendben.

## 6. Most NEM történt

Semmilyen törlés, sem mentés, sem archiválás. Ez csak a leltár és a kapu.
