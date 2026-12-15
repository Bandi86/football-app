# Csapat-merge és játékos-spell konzisztencia (2026-12-15, S13)

## Indoklás

A csapat-entitás merge-ek után 30 966 `core.player_team_spell` sor még
mindig egy merged-away (áldozat) csapat-entitásra mutatott. Az
`identity_merge::merge_team_impl` csak a meccseket, tabellát,
szezon-statisztikát, asseteket, aliasokat és source-refeket mozgatta; a
játékos-csapat spelleket nem, így a játékosok csapattörténete és a
csapathoz kötött játékos-lekérdezések hiányosak/tévesek lehettek.

## Kódváltozás

- `rust/crates/storage/src/repositories/identity_merge.rs`:
  - a merge archívum payloadja megőrzi az áldozat `player_spells` sorait;
  - a merge eldobja az áldozat azon spelljeit, amelyek ugyanarra a
    (player_entity_id, team_entity_id, source_id, valid_from) kulcsra már
    léteznek a túlélőnél, a többieket a túlélő entitásra mozgatja;
  - a preview/report új mutatókkal bővült (`player_spells`,
    `player_spells_moved`, `player_spells_dropped`).
- `rust/bins/footballctl/src/main.rs`: a merge-team kimenet megjeleníti a
  játékos-spell számokat is.
- `rust/crates/storage/tests/team_merge.rs`: a teszt seed most konfliktusos
  és egyedi player-spellt is tartalmaz; ellenőrzi az átmozgatást és a
  konfliktus eldobását.

## Adatjavítás

`ops.audit_20261215_merged_team_player_spell_fix` archívum alapján:

- 30 966 merged-away csapatra mutató spell feldolgozva;
- 30 887 spell átmozgatva a lánc végén lévő élő túlélő csapat-entitásra;
- 79 konfliktusos spell eldobva (a túlélőnél már létező azonos
  player + source + valid_from kulcs miatt);
- ellenőrzés: 0 spell mutat még merged csapat-entitásra.

## Visszaállítás

- Kód: a commit revertje.
- Adat: az `ops.audit_20261215_merged_team_player_spell_fix` tábla
  tartalmazza minden érintett spell eredeti `old_team_entity_id`-jét és
  akcióját; a `dropped` sorok visszaszúrhatók, a `moved` sorok
  visszaállíthatók az old entitásra.
