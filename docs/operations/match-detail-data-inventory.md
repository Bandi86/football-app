# Meccsrészletező — adatleltár és megjelenítési döntések (2026-11-29)

A cél: egy helyen látszódjon, **mi jeleníthető meg**, mi hiányzik és **miért**,
hogy a panel ne ígérjen olyat, ami nincs, és ne mutassa ugyanazt kétszer.
A számok a football_v2_dev read-only lekéréséből származnak.

## 1. Mért lefedettség

| Adat | Elérhetőség | Következtetés |
|---|---|---|
| core.match | 313 906 meccs | alap |
| fact.match_stats | 124 963 sor | xG/szöglet/lap/lövés csak ahol van |
| fact.match_link | 4 787 sor | jövőbeli meccshez jellemzően 0 — forrás-blokk őszintén üres |
| fact.match_insight | 27 035 sor | research réteg |
| preview_hu | 88 / 27 035 | ritka — csak akkor mutatjuk, ha van |
| injuries | 2 881 / 27 035 | ritka — üres esetén egyértelmű hiányüzenet |
| season_stats | 24 048 / 27 035 | van, de a legtöbb mező null |
| average_rating | 22 sor | nem Sofascore-értékelés, nem nevezhető annak |
| possession_pct | 22 sor | szinte mindenhol hiányzik |
| assists | 0 sor | nincs ilyen forrásadat |
| rank_label | 23 984 sor | megbízható, megjeleníthető |
| fact.match_team_stats | 0 sor | nincs csapat-szintű passz/támadás/védekezés adat |

## 2. A headerbe olvasztott adatok (S233 + S235)

Egyetlen nagy blokk, minden tény **egyszer**:

1. verseny · szezon · forduló · státusz · publikációs jel;
2. két 46 pt-es csapatcímér + kattintható név + helyezés + ELO;
3. középen nagy eredmény (lezárt) vagy HH:mm kezdés (jövőbeli, nem 0:0);
4. utolsó 5 meccs W/D/L + eredmény mindkét csapatnál;
5. középen 1X2 odds számok;
6. teljes kezdési idő, játékvezető, stadion, időjárás, statisztika forrása.

A korábbi külön metaGrid és a H2H részben lévő FormStrip **eltávolítva**,
az 1X2 sor az Odds blokkból is kikerült — nincs duplikáció.
A bevezető csak akkor jelenik meg, ha preview_hu tényleg van.

## 3. Szekciórend (S235)

1. **Áttekintés** — hero, félidő/hosszabbítás/büntetők, ellenőrzési sáv,
   hiányzók, kulcsjátékosok (csak akkor, ha van adat);
2. **Pre-match** — gólok/támadás/védekezés/fegyelmi/trend mutatók coverage-szal,
   szezon-összehasonlítás (csak ha season_stats van), passzhiány jelzése;
3. **Események** — idővonal (üres állapottal);
4. **Egymás ellen** — számolt összesítő + meccsenkénti H2H + következő meccsek;
5. **Statisztika** — tabella + a meccs saját statisztikája;
6. **Felállás**, 7. **Lövések**, 8. **Odds** (BTTS/OU + részletes piacok + shadow
   predikció), 9. **Research** (riport, forráslinkek, jegyzetek, idővonal).

## 4. Kifejezetten nincs / nem mutatható

- **Passz/támadás-védekezés csapatmutatók:** fact.match_team_stats üres —
  „PASSZOK · NINCS ADAT" magyar magyarázat, nem becslés, nem 0.
- **Szezonális góllövőlista:** a research csak meccs-szintű játékosstatot ad.
- **Sofascore-értékelés:** tiltott forrás; a 22 average_rating sor nem
  azonosítható Sofascore-ként.
- **Biztos kezdő:** a lineups[].role csak forrás-szerep (kezdő/kispad),
  megerősített kezdőnek nem nevezhető.
- **Forráslinkek jövőbeli meccshez:** nincs match_link sor — üres, nem kitalált.

## 5. Ellenőrzés

A leltárat a /v1/match/{id} élő válaszaira és a fenti SQL-lekérésekre alapoztuk;
a megjelenítést a fixture-alapú UI-tesztek és valódi macOS képernyőképek
(/tmp/fb-merged-header.png) ellenőrzik.
