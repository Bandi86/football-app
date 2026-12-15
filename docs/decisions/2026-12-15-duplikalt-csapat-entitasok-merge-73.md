# 2026-12-15 — 73 aktív duplikált csapat-entitás auditált merge-elése és meccs-takarítás

Állapot: **végrehajtva**, auditált `footballctl` műveletekkel; az adatbázis
üzleti adatai változtak, a kód nem.

## Kiinduló állapot

A 2026-12-01…12-15 közötti időszak visszamenőleges auditja a napi feedben
használt csapatok között **73 azonos kontextusú (ország/nem/korosztály/ág),
de eltérő kanonikus nevű csapat-entitás-párt** talált 224 érintettmeccsel.
Példák: `Pyramids FC` / `Pyramids`, `FK Sileks` / `Sileks`,
`Benfica B` / `Benfica II`, `Sporting CP B` / `Sporting CP II`,
`Kolding IF W` / `Kolding (női)`, `Botosani` / `Botoșani`.

Az ok részben az volt, hogy a linker korábban csak a forrásnév klub-szó nélküli
kulcsát használta; ezt a `4518eaf`, `13458ae` és `c8d21b6` commitok javítják.
A már meglévő duplikált entitások azonban adatrendezést igényeltek.

## Végrehajtás

1. **Entitás-merge:** a 73 páronként a determinisztikus kulcs (kontextus +
   teljes fold + klub-szó nélküli alak + női marker + tartalékjelölő) alapján
   a több friss meccsel, majd korábban létrejött entitás lett a túlélő.
   Mindegyik `identity merge-team --via-alias --apply` hívással futott, a
   vesztes neve reviewed alias lett a túlélőn; mind a 73 sikerült
   (`ops.entity_merge_archive` 73 új sor).
2. **Keletkezett duplikált meccsek:** a merge-ek 8 napon összesen 9 azonos
   párú duplikált meccset hoztak létre; ezeket `dedupe matches --date <d> --apply`
   takarította (2026-10-17, 10-18, 10-25, 10-31, 11-03, 11-14, 11-15, 12-12).
3. **Placeholder duplikátumok:** a `duplicates-resolve --apply` 2026-08-01…12-12
   között 57, majd 2026-12-13…12-15 között 9 cross-source/placeholder sort
   állított `canceled`-re; mindegyikhez `ops.audit_event` tartozik.

## Ellenőrzés

- `/v1/ops/status` (élő daemon): `verdict=OK`, `duplicate_fixture_groups=0`,
  `duplicate_kickoff_groups=0`, `unresolved_duplicate_fixture_groups=0`,
  `orphan_provenance=0`, `active_refs_to_merged=0`,
  `active_match_refs_without_match=0`, `pending_reviews=12`.
- Globális SQL-ellenőrzés: azonos pár + UTC-nap csoportok (nem `canceled`)
  száma **0**; azonos kickoff-csoportok száma **0**.
- Napi feedek 12-01…12-15 mintáján a felesleges duplikátum-sorok eltűntek
  (pl. 12-12-i 606, 12-13-i 482 sor); a további eltérések valódi forráshiányok
  vagy külön versenyek.
- Megjegyzés: a v1-korabeli logóimport scriptek a `football_app` v1 DB-t
  keresik, ami a gépen már nincs meg; a luukhopman-import dry-run 796 jelöltet
  talál, élesítése külön döntés (a script jelenleg nem szűri a már meglévő
  asset sorokat, ezért előbb idempotens szűrés kell).

## Visszaállítás

- Az entitás-merge-ek előtti teljes állapot az `ops.entity_merge_archive`
  `payload` JSONB-jében van (entity, team, aliasok, refek, match id-k,
  standingek, szezon-statok, assetek); az archív sorok `note` mezője
  tartalmazza a bizonyítékot és az érintett entitásokat.
- A meccs-dedupe-ek és a `duplicates-resolve` `canceled` sorai az
  `ops.audit_event` / `dedupe_archive` alapján visszakereshetők.
- A 73 merge egyenkénti visszafordítása az archívumból külön, ellenőrzött
  scripttel lehetséges; a kód visszaállítása nem érinti az adatokat.

## Következő döntési pont

- A globális (nem csak 15 napos) további 547 lehetséges csapatnév-csoport
  manuális triage-e: nemzeti válogatott vs. azonos nevű klub és egyéb
  többértelmű esetek kizárásával.
- Logó-importok: a luukhopman script idempotens szűrése + futtatása, illetve
  a hiányzó v1 DB nélküli helyettesítő források.
