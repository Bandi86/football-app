# 2026-12-12 — meccs-duplikátumok és elveszett eredmények gyökér-oka

## Probléma

A felhasználó visszatérő jelzése: sok meccs nem kap végleges eredményt,
duplikált, időpont nélküli vagy rossz napon jelenik meg. A korábbi
szeletek a tüneteket (egyes párok merge-elése, verseny-priority, kézi
eredménypótlás) kezelték, de a kiváltó okok éltek.

## Bizonyított gyökér-okok

1. **A research liga JSON-jában nincs csapat-ország.** A csapatfeloldás a
   névre esett vissza. A mexikói „Guadalajara" névre a spanyol `Guadalajara`
   (ES) volt az egyetlen pontos találat, ezért a mexikói csapat ES kontextust
   kapott. Az identitás-őr (S259) a helyes `espn:219 → Chivas (MX)` refet
   „idegennek" látta, review-ba tette, és a **teljes meccset kihagyta** — így a
   forrásban meglevő lezárt eredmény soha nem íródott a kanonikus sorra.
2. **A feloldott verseny országa nem került a csapat-kontextusba.** A research
   `Liga MX` verseny országa `INT`, a kanonikus entitásé `MX`.
3. **Az ESPN-linkelési őr a hiányzó ESPN-refet is ütközésnek vette.** Ha a
   jelöltnek nem volt ESPN-refje (csak livescore-ból jött), a név-variáns link
   elutasította, és második kanonikus sor keletkezett.
4. **A v1 `date_only` helyőrzők rossz napon/versenyben élnek.** A helyőrző és a
   pontos testvér más napra és más versenyentitás alá esett; a feed ID-alapú
   dedupe-je (S215) ezt nem látta.
5. **A feed nem látta a név-variáns duplikátumokat.** Ugyanaz a fixture két
   csapatentitás alatt (Machida / Machida Zelvia, J. League / Japanese J1
   League) két sorral jelent meg.

## Döntések

### D1 — Hazai ligában a liga országa az identitás-kontextus

A csapat identitás-kontextusának országa: a megfigyelt kód, ha van; különben a
**feloldott kanonikus verseny** országa (a nyers `INT` helyett); a név-alapú
találat csak nemzetközi/határon átnyúló ligában (pl. MLS US/CA) vagy egyező
ország esetén nyer.

A **tárolt** ország továbbra is a megfigyelt kódból jön (`INT` → nincs alias-
ország). Indok: az identitás-feloldáshoz kell a kontextus, de a forrás által
nem állított országot nem írjuk be a csapat/alias sorba.

### D2 — Determinisztikus klub-szuffix exact kulcs (nem fuzzy merge)

A linker a `CLUB_TOKENS` listával (FC, CF, AFC, SC, …) egy további **exact**
kulcsot képez (`Perth Glory FC` → `perthglory`). Csak azonos kontextusban és
pontosan egy entitásnál linkel. Ez nem fuzzy entitás-összevonás: ugyanaz a
determinisztikus szabály, amit a név-hasonlítás már használ.

### D3 — ESPN-ütközés csak eltérő ismert ID esetén

A név-variáns link akkor utasít el, ha a jelöltnek van **más** ismert ESPN-ID-je.
A hiányzó ESPN-ref nem ütközés: a bejövő ESPN-rekord épp a livescore-sort
egészíti ki. Ez megszünteti a „frissített forrás második sort hoz létre" osztályt.

### D4 — Orphan `date_only` guard a feedben

Ha egy eredmény nélküli `date_only` helyőrzőnek ±3 napon belül **pontosan egy**
`exact` testvére van ugyanarra a csapatpárra (versenytől függetlenül), a
helyőrző nem jelenik meg a napi listán. A pontos sor a hiteles. Két jelöltnél
nem tippelünk.

### D5 — Név-alapos azonos-napos feed-szűrés

A feed a `NameKey` előre számolt jellemzőivel, blokkoló token-indexszel
csoportosítja a névrokon sorokat. Egy csoportból egy sor marad, de:
- **eltérő eredmény esetén nem rejt el semmit** (emberi döntés),
- két pontos, eredmény nélküli sor nem bizonyítottan ugyanaz → nem von össze,
- az adatot nem írja át; ez csak megjelenítési szűrés.

### D6 — Index a guardhoz

`core.idx_match_pair_kickoff` a `(least(home,away), greatest(home,away),
kickoff_at)` kifejezésre. Nélküle a korrelált guard a teljes táblát pásztázta
(mért: 27 s). A batch-elt orphan-lekérdezés csak a nap helyőrzőire szűr.

## Visszaállítás

- Kód: a változás visszafordítható `git checkout --`-tal; a szelet nem
  módosított sémát a meccs/eredmény táblákon.
- Index: `DROP INDEX core.idx_match_pair_kickoff;`
- Adat: a merge-ek az `ops.dedupe_archive`-ban, a cancellet helyőrzők
  `ops.audit_event`-ben; a research JSON-ból újraingestelhetők.

## Kiegészítés — 2026-12-12, teljes research-audit (S314)

### D7 — Fordított oldalú forrás-eredmény fordítva írandó

A tükrözött link eddig eldobta az eredményt. A gólszámok a forrás saját
orientációjában értendők; a kanonikus orientációra fordítva (home/away, ht,
et, pens) kell írni. A státusz orientációfüggetlen. Ez determinisztikus,
nem találgatás; a csapatpár ugyanaz.

### D8 — A catch-up nem igényel friss forrásfájlt

A `catchup-<dátum>` jobok szándékosan a korábbi napok fájlját olvassák újra.
A „friss fájl” kapu csak a `slot-*` (napon belüli) refresh-re vonatkozik;
enélkül a tegnapi eredmények 6 órát késnek (mért: 13:30).

### D9 — A merge átveszi a hiányzó napi publish gate-et

Az áldozat gate-je eddig törlődött; ha a túlélőnek nem volt napi gate-je,
a merge után kiesett a feedből. Most a hiányzó napi gate átkerül; a
meglévő `withheld` gate fail-closed marad (nem írjuk felül).

### D10 — Tartalék- és korosztályjelölő nem mosható össze a felnőttel

- A `II` / `2` / `B` utótag ekvivalens, de csak ha **mindkét** oldalon van
  jelölő (felnőtt vs tartalék soha).
- A rövidebb név nem nyeli el a tartalék/korosztály/nem jelölőt
  (`Benfica` ≠ `Benfica II`, `Feyenoord` ≠ `Feyenoord Rotterdam Under 19`).
- A korosztály-jelölés (`U19`, `Under 19`) és a nem jelölő (`W`, `Women`)
  identitást hordoz.

### D11 — Női csapatok kontextusa

A v1 által `gender=female, branch=senior` alatt tárolt 521 női csapatot
`branch=women`-re javítottuk (audit: `team_context_branch_fix`). Enélkül
a női ligák forrás-csapatai review-ba futottak, és a meccs eredménye
kimaradt (mért: Canberra United–Wellington Phoenix).

### D12 — A szétesett eredményű párok adatszintű merge-e

Ha ugyanaz a meccs két csapat-/versenyentitás alatt él, és az egyik oldalon
van eredmény, a másikon nincs (vagy azonos), a `dedupe pair` auditáltan
összevonja; a túlélő a fő entitás vagy az eredményes sor. **Eltérő eredmény
esetén nem olvasztunk** — webes ellenőrzés/emberi döntés kell.

### D13 — A verseny-alias ország-kötése (S317)

A `identity.alias` bejegyzés csak akkor oldhat fel versenyt, ha az alias
országa egyezik a forrás országával; ha a forrás országa semleges (INT/XX),
akkor a verseny országához kell illeszkedni. Ország-kontextus nélkül marad a
semleges wildcard. A semleges kód nem hoz létre ország-sort. Ez zárja ki, hogy
a „Première Ligue” a férfi Ligue 1-re, a „Serie C” a Serie A-ra oldódjon.

### D14 — A `date_only` helyőrzők publikálása (S317)

A napi feed nem publikál `date_only` (csak dátumot ismerő) helyőrzőt, mert a
12:00Z placeholder hamis/„idő nélküli” sort eredményez. Kivétel: ha a sornak
már van végeredménye, mert a lejátszott meccs adata nem tűnhet el. A többi
`date_only` sor a DB-ben marad, amíg egy forrás pontos kezdést ad.

## Következmények

- A hazai ligák név-ütközései (pl. Guadalajara MX/ES) nem blokkolják többé a
  meccs eredményét.
- A hiányzó ESPN-ref nem akadálya a név-variáns linknek.
- A rossz napos v1 helyőrzők nem jelennek meg a napi listán.
- A név-variáns duplikátumok a feedben egy sorra csökkennek; az eltérő
  eredményű párok továbbra is emberi döntést igényelnek.
