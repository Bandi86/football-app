# Verseny-duplikátumok: országfüggő alias, nem entitás-merge

Dátum: 2026-12-08 (S268 + S271)
Státusz: elfogadva, felülvizsgálható

## Probléma

Ugyanaz a bajnokság két verseny-entitás alatt él, mert a források más nevet
küldenek ugyanarra a ligára. Bizonyított esetek:

| ország | entitás A (kanonikus) | entitás B (duplikátum) |
|---|---|---|
| AT | `Austrian Bundesliga` (90 meccs) | `Bundesliga` DE alá került osztrák fixture-ök |
| BA | `Premijer Liga` (1830 meccs) | `Premier League` BA (79 meccs) |
| BO | `Primera División` BO (2140 meccs) | `Bolivian Liga Profesional` BO (1 meccs) |

Az azonos nevű ligák több országban léteznek (`Premier League` 25+ országban),
ezért a név önmagában nem azonosító: a feloldásnak **országfüggőnek** kell lennie.

## Elvetett megoldás: entitás-merge

`footballctl identity merge-competition --from <duplikátum> --into <kanonikus>`
dry-run eredménye mindhárom páron:

```
Error: a két verseny fold-olt neve eltér: "Premijer Liga"/"Premijer Liga" != "Premier League"/"Premier League"
Error: a két verseny fold-olt neve eltér: "La Liga"/"Primera División" != "Bolivian Liga Profesional"/"Bolivian Liga Profesional"
```

Az S81-es név-őr szándékosan tiltja az eltérő nevű versenyek összevonását (ez
védi a valóban különböző ligákat, pl. `2. Bundesliga` vs `Bundesliga`). A
`--force` csak a meccsszám-őrt kerüli meg, a név-őrt nem. A név-őr megkerülése
(átnevezés merge előtt) visszafordíthatatlan és hamis kanonikus nevet hagyna
maga után, ezért elvetve.

## Választott megoldás

1. **Megjelenítés:** országfüggő alias a kliens katalógusban
   (`CompetitionCatalog.aliases`), a kulcs a (fold-olt név, ország):
   - `("bundesliga", "AT") → "Austrian Bundesliga"`
   - `("premier league", "BA") → "Premijer Liga"`
   - `("bolivian liga profesional", "BO") → "Primera División"`
   A német `Bundesliga` (DE), az angol `Premier League` (GB-ENG) és a chilei /
   costa rica-i `Primera División` érintetlen — ezt negatív teszt rögzíti.
2. **Adat:** a duplikátum-entitás alatti **valódi duplikátum fixture-öket** a
   kanonikus entitás sorára kell merge-elni (`dedupe pair`, illetve
   `dedupe matches --apply`), különben a közös szekcióban kétszer jelenik meg a
   meccs.
3. **Ami marad:** a csak a duplikátum-forrásban létező, nem duplikált fixture-ök
   a saját entitásuk alatt maradnak, de az alias miatt a kanonikus szekcióban
   látszanak. Ez tudatos kompromisszum: az entitás-szétválás megmarad, a
   megjelenítés egységes.

## Következmények

- Új forrás újra létrehozhatja a duplikátum-entitást; a védelem az alias, nem a
  séma. Ha a duplikátum fixture-ök szaporodnak, a szelet a `dedupe` takarítás.
- Az entitás-szintű statisztika (meccsszám entitásonként) továbbra is ketté van
  osztva: `Premijer Liga` 1830 + `Premier League` (BA) 61.

## Bizonyíték (2026-12-08)

- AT: `Bundesliga` DE alatt **0** osztrák csapatú meccs (S268 fixture-merge után).
- BA: 79 duplikátum-entitás-meccsből **18** pontos duplikátum → `dedupe pair` ×18,
  utána duplikátum a két entitás között **0**; `Premijer Liga` 1830 (változatlan),
  `Premier League` BA 61.
- BO: 1 meccs (`ABB–Real Tomayapo`, 2026-11-28), nem duplikátum → csak alias.
- `swift test` (FootballAppCore): 198/198 zöld, benne a három alias-teszt és a
  negatív esetek.

## Visszaállítás

- Alias: a `CompetitionCatalog.aliases` sor törlése (kód-visszaállítás).
- Dedupe: a `dedupe pair` archív törlést végez; visszaállítás csak a napi
  adatbázis-mentésből lehetséges — ezért a művelet csak ellenőrzött párra
  futtatható.
