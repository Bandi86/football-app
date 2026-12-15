# C-Osaka / Saitama: kanonikus entitás és név (2026-12-12)

Döntés két női japán csapat-párról:

| Pár | Túlélő (kanonikus) | Áldozat |
|---|---|---|
| C-Osaka (W) ← C-Osaka N | `01a1f398-e558-7356-8487-551ccbdf3e96` | `01a207b9-0dcd-7499-954c-33662e0900f4` |
| Saitama (W) ← Saitama N | `01a1f398-e559-776b-b79a-43cf367a05e8` | `01a207b9-0dff-77ad-ba4d-7d11a71fe235` |

## Bizonyíték

1. **Azonos kontextus.** Mind a négy entitás `JP / female / senior / women`, egyik sem merge-ölt. A `merge-team` őr ezt ellenőrzi.
2. **A forrás neve „N” utótagú.** A soccerway WE League (női) 2026-11-21-i meccsei: `Mynavi Sendai N – C-Osaka N`, illetve `Saitama N – JEF United N`. Az „N” a forrás női jelölője, nem klubnév-rész.
3. **A projekt kanonikus alakja „(W)”.** A 2026-11-22-i revízió négy „N” utótagú női csapatot nevezett át „(W)” alakra, alias-bejegyzéssel: Beleza, C-Osaka, Saitama, Kickstart (checkpoint 2026-11-22).
4. **A (W) entitás a régi, forrás-kötött entitás.** Rajta van az aktív soccerway ref (`QVUz6GzN`, illetve `AFqGusb5`), és rajta van reviewed `C-Osaka N` / `Saitama N` alias (`alias-backfill-2026-12-10`). Az „N” entitás későbbi bootstrap-ból jött (`review_queue`, ok: `no_exact_match`), nincs refje, csak 1 meccse.

## Miért nem fordítva

A meccsszám szerinti döntés (a több meccses entitás a túlélő) itt 1 : 0 lett volna az „N” javára, de az 1 meccs nem entitás-bizonyíték: az „N” entitás a bootstrap mellékterméke. A név és a forrás-kötés a (W) entitást jelöli ki, és a forrás saját neve („C-Osaka N”) amúgy is reviewed aliasként kerül a (W) entitásra, így a linker továbbra is feloldja.

## Végrehajtás

```
footballctl identity merge-team --from 01a207b9-0dcd-… --to 01a1f398-e558-… --via-alias "…" --apply
footballctl identity merge-team --from 01a207b9-0dff-… --to 01a1f398-e559-… --via-alias "…" --apply
```

Dry-run mindkettőnél: meccsek 1, **lehetséges duplikált meccs 0**. Apply: meccsek 1–1 átmozgatva, utána **merge utáni duplikált meccsek 0**. Archívum: `ops.entity_merge_archive` (2 sor, teljes előtte-állapot). Audit: `ops.audit_event` `team_merge` (2 sor).

## Utóellenőrzés

- `footballctl integrity-check match-refs` → `aktív match-ref meccs nélkül: 0`.
- A két áldozat entitás `merged_into_id`-vel lezárt, `core.team` soruk törölve.
- A meccsek a túlélőn: `Mynavi Sendai N – C-Osaka (W)`, `Saitama (W) – JEF United N` (WE League női, 2026-11-21), egy-egy sor.
- Nincs új duplikált csapat-entitás: a foldolt név + kontextus szerinti csoportok mind `male/youth` (korábbi, nyitott youth-duplikátumok), női/JP csoport nincs.
- A duplikált meccs-csoportok (Raith Rovers, Hamilton Academical, Huracán FC) korábbiak, egyik sem érinti ezt a két csapatot.

## Visszaállítás

Az `ops.entity_merge_archive` sora tartalmazza az entitás, a team-sor, a refek, az aliasok és a meccs-azonosítók előtte-állapotát; a `team_merge` audit rögzíti az áldozatot. Visszaállítás az archívumból kézi, ellenőrzött lépéssel.
