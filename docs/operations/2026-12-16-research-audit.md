# Research integráció audit (2026-12-16)

Hatókör: a v2 oldali research integráció (adapter, worker, offline importok,
előellenőrző eszközök, dokumentáció) és a research-kapcsolt adatállapot
elemzése. A külső `football-research` gyűjtő kódja nem része ennek a
repónak, ezért csak a v2 által olvasott kimeneteket vizsgáltuk.

## 1. Integrációs pontok

- `rust/crates/ingest/src/research.rs` — napi envelope + detail JSON
  (olvasás, meccs/odds/esemény/statisztika megfigyelések, verseny-aliasok,
  ország-szkópos versenyref).
- `research_events.rs`, `research_insight.rs`, `research_players.rs` — a
  közös esemény-, insight- és játékos/lineup/shot feldolgozás.
- `rust/crates/worker/src/scheduler.rs`, `tick.rs` — a `research` policy
  napi discovery + 4 órás refresh-sávjai, a friss-fájl kapu, a research utáni
  automatikus dedupe-pass.
- `rust/bins/footballctl/src/{match_insight_import,player_import,incident_import}.rs`
  — offline importok a már tárolt JSON-ekből; napi futtatásukat a
  `scripts/v2-imports.sh` adja.
- Dokumentáció: `docs/operations/research-source.md`,
  `research-sync.md`, `docs/research/*`.

## 2. Talált és javított hibák

- `scripts/precheck-research-days.py`:
  - a v2-összehasonlítás minden versenyt újnak jelzett, mert a research
    országkódjait (ISO3, pl. `ESP`, `ENG`) nyersen hasonlította a v2
    `core.country.code` (ISO2 / `GB`) értékeihez; most a `domain`
    `iso3_to_iso2` táblájából olvasva kanonizál (`ENG/SCO/WAL/NIR → GB`,
    `INT → XX`);
  - a kickoff nap-ellenőrzés UTC-stringet hasonlított a helyi naphoz, ezért a
    hajnali UTC-kezdésű meccsek hamis „napon kívüli” jelzést kaptak; most a
    kickoff időzónájából számolja a helyi dátumot;
  - a `DATABASE_URL`-t nem olvasta a `.env`-ből, ezért alapból kimaradt a
    v2-összehasonlítás; most hiányzó env esetén a repo `.env`-jét használja;
  - új sor: `lejárt nyitott (scheduled/live)` — a stale nyitott sorok
    azonnal láthatók betöltés előtt.
- `scripts/research-sync.sh` fejléc/komment: a két research launchd ágens
  tényleges (letiltott) állapotára igazítva; a dokumentumok frissítve.
- `docs/operations/research-source.md`: az elavult „S38b következő szelet”
  és „csak kézi gyűjtés” részek helyére a jelenlegi állapot (aktív
  verseny-aliasok, worker 1440/360 perces policy, `v2-imports.sh`).

## 3. Adatállapot-elemzés (2026-12-16)

Mérés a fejlesztői adatbázison:

- **83** olyan kanonikus meccs van, amely lejárt (kickoff > 3 órával ezelőtt)
  és `scheduled`/`live` állapotú, és rendelkezik research-provenance-szal.
  Eloszlás: 12-16: 2, 12-15: 4, 12-13: 5, 12-12: 6, 12-09: 1, 12-08: 6,
  12-07: 1, 12-06: 1, 12-05: 10, 12-04: 3, 12-01: 11, 11-29: 12, 11-28: 6,
  11-27: 2.
- A research napi JSON-okkal összevetve a research-kulcs (`natural_key`)
  alapján:
  - **78** esetben a research napi fájl is `scheduled`/`live` — forrás
    adathiány (később sem lett eredmény), kitalált eredménnyel nem pótolható;
  - **5** esetben a research napi fájl `finished` + eredménnyel rendelkezik,
    de a közelebbi vizsgálat szerint **egyik sem egyszerű eredménypótlás**:
    - OB U19–Viborg U19 (11-28): a helyes, lejátszott sor 11-30-i (6-0) —
      a 11-28-i sor elavult előzmény-változat;
    - TBD Home–TBD Away (11-28, Serie B): placeholder sor, a mögötte lévő
      valódi research UID (espn:401932610) már a 11-29-i SMU–Wisconsin
      lejátszott meccshez tartozik;
    - West Ham (W)–Aston Villa (női) (12-13): ugyanaz a meccs, mint a
      lejátszott West Ham United (női)–Aston Villa (női) sor — csapatnév-
      variáns duplikátum;
    - Como Women–Parma Calcio W (12-13): ugyanaz a meccs, mint a lejátszott
      Como 1907–Parma Calcio W sor — a másik sorban sérült a nemi hozzárendelés
      (férfi Como 1907 a női Serie A-ban);
    - Deportivo La Coruña (női)–Athletic Club (női) (12-13): a napi
      envelope-ban nincs ilyen női párosítás; a férfi La Liga Deportivo–Athletic
      meccs van lejátszva ugyanabban az idősávban.
- Következtetés: **nincs olyan biztonságosan, forrásból pótolható eredmény**,
  amelyet vakon be lehetne írni. A stale sorok tisztítása külön, auditált
  adatminőségi szeletet igényel (csapat-alias merge + duplikátum-archiválás,
  illetve a forrásoldali TBD-sorok kezelése); a mostani szelet ezért nem
  módosított adatbázist.

## 4. Ellenőrzés

- `cargo test -p football-ingest --test research --test research_materialize --
  --test-threads=1`: lásd a checkpoint mérést.
- `python3 -m py_compile scripts/precheck-research-days.py` EXIT 0;
  `python3 scripts/precheck-research-days.py 2026-12-15 2026-12-13` fut,
  a v2-összehasonlítás aktív (a korábbi 35/151 helyett reális számok).
- `bash -n scripts/research-sync.sh` EXIT 0.

## 5. Nyitott javaslatok (későbbi szelet)

1. A fenti 5 duplikátum/placeholder eset auditált tisztítása (csapat-alias
   merge, duplikátum-merge, TBD placeholder leállítás) külön tervvel és
   rollbackkel.
2. A research-forrás oldali stale nyitott sorok jelzése a napi precheckben
   (már méri a script); riasztás a napi ellenőrzésbe kötve.
3. A 83 research-kapcsolt stale sor forrásoldali pótlása (új forrás vagy a
   research gyűjtő javítása) — adatpótlási szelet.
