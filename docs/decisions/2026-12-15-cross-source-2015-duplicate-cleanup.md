# 2026-12-15 — 2015-ös cross-source duplikátumok rendezése

Állapot: **végrehajtva**, auditált `duplicates-resolve --apply` (S216/S229/S328).

## Megállapítás

A `footballctl integrity` kemény hibát adott 36 feloldatlan cross-source
duplikátum-csoport miatt. UTC-nap szerinti bontásban mind a 36 csoport a
2015-08-21…2015-09-20 közötti történeti (v1-import) sorokból állt; a
psql Budapest-időzónás nézetében látott 2026-08-i találatok csak
időzóna-eltolt naphatár-műtermékek voltak.

## Végrehajtás

- Dry-run: `footballctl duplicates-resolve --from 2015-08-01 --to 2015-09-30`
  → 36 jelölt.
- Apply: ugyanaz `--apply`-val → **36 csoport, 36 sor** `canceled` +
  `duplicate_placeholder=true`, mindegyikhez `ops.audit_event`
  (`duplicate_fixture_cancel`) a győztes id-val és a szabállyal
  (`result-country-uuid-rule`).
- A vesztes kiválasztása determinisztikus: exact > eredmény > országkódos
  verseny > alacsonyabb UUID; a 32 már megjelölt placeholder mellett 4
  további sor is vesztett.

## Ellenőrzés

- UTC-nap szerinti cross-source csoportok: **36 → 0**.
- `footballctl integrity` → **OK — de ADATHIÁNY**; 0 duplikált
  kickoff/fixture, 0 cross-source, 0 árva provenance, 0 aktív ref probléma.
- Az azonos-napos review-jelzés 1007 → 971 (a canceled helyőrzők kiestek).

## Visszaállítás

A vesztes sorok id-jai az audit-eseményekből kiolvashatók; visszaállítás
normál esetben nem szükséges, mert mindkét tag azonos csapatpár + UTC-nap
duplikátuma volt. Ha mégis: az adott `ops.audit_event` `subject_id`-jára
`status='finished'`, `duplicate_placeholder=false` visszaállítás külön,
ellenőrzött scripttel, majd a szükséges verseny-átírás/dedupe újraértékelése.
