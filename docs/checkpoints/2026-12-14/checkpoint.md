# Checkpoint — 2026-12-14

## Induló állapot

- Meccsszám: 1 236 282; `ops.dedupe_archive`: 45 490 sor.
- Nyitott: a LaLiga 2 alatti uruguayi sorok (41 pár) dedupe-ja; a spanyol
  `XX` csapatok ország-pótlása; a 96f1 Linares–Colchagua sor besorolása.

## Tervezett apró szeletek

- [x] Nem szabványos országkódok javítása (KSA/ROM/IND/TAI) — script kész,
  dry-run 12, apply-teszt tranzakcióban + ROLLBACK.
- [x] Al Ansar AFC Challenge League relink — dry-run 3, apply-teszt + ROLLBACK.
- [x] LaLiga 2 96f1 Linares Deportivo – Colchagua: döntés verseny-átírás,
  dry-run 1. Nincs alkalmazva.
- [x] LaLiga 2 `XX` csapatok (6) ország-pótlása — script kész, dry-run 6.
- [x] Spanyol versenyű `XX` csapatok (38) ország-pótlása — script kész,
  dry-run 38 / 0 ütközés / 2009 meccs. Nincs alkalmazva.
- [x] 41 uruguayi pár bontásának újramérése: 13 azonos napi + 7 naphatáros +
  0 egyéb; a korábbi „14/7/2” téves.
- [x] **UY dedupe `--apply` a 20 újrapárosított párra.**

## Záró eredmény

- UY dedupe lefutott: `scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh --apply`,
  exit 0, 41 pár feldolgozva, ebből 20 merge és 21 SKIP (a duplikátum már nem
  volt a DB-ben).
- Meccsszám: 1 236 282 → **1 236 262** (−20).
- `ops.dedupe_archive`: 45 490 → **45 510** (+20); mind a 20 új sor a helyes
  survivorra mutat, a megjegyzés egyezik.
- Ellenőrzés: a 20 duplikátum egyike sincs a `core.match`-ben; mind a 20
  survivor `finished`; a `Segunda División [UY]`-ban 0 azonos csapatpár +
  azonos nap csoport; a 20 survivor között 0 ütközés; a `LaLiga 2`-ban 0
  maradék sor uruguayi ellenféllel.
- `footballctl integrity-check match-refs`: aktív match-ref meccs nélkül **0**.

## Következő döntési pont

1. A spanyol `XX` csapatok ország-pótló scriptjének élesítése (6 vagy 38).
2. A 96f1 Linares–Colchagua verseny-átírás élesítése.
3. A 24 pár nélküli uruguayi sor sorsa (hiányzó forduló vagy hiányzó sor).
