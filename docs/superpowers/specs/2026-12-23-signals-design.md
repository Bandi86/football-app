# Jelzések — reggeli, meccs előtti Top lista az app-ban — design

Dátum: 2026-12-23
Állapot: a felhasználó által rögzített döntések alapján jóváhagyva

## Cél

A napi részletes áttekintő nemcsak utólagos riport: az app-ban reggel, a még el
nem kezdődött meccsekre szűrve megmutatja a legnagyobb valószínűségű
kimeneteket piaconként és összesen, hogy gyorsan lehessen látni pl. ahol a
legvalószínűbb az Over 4.5 kártya vagy az Over 9.5 szöglet.

## Rögzített döntések

- **Rangsor:** Átlag % = `(saját modell_% + Forebet_%) / 2` (vagy a rendelkezésre
  álló egyik), csökkenő sorrendben; a fair piaci % és legjobb odds külön oszlop.
- **Meccs-kör:** alapból csak `kickoff > most` a kiválasztott budapesti napon;
  kapcsolóval az egész nap is látható.
- **Szűrők:** piac-család, kimenet/vonal, Top N (5/10/20), minimum Átlag %
  (nincs / ≥50 / ≥60 / ≥70), verseny; dátum-navigáció (előző / ma / következő).
- **Kártya/szöglet:** meccs-összesített vonalak (kártyák O/U 3.5/4.5/5.5,
  szögletek O/U 8.5/9.5/10.5) modell + Forebet %-kal; odds ezektől jelenleg
  nincs, ez `–`. Csapat-/játékos-szintű „X sárga lap” nincs az adatbázisban.

## Megvalósítás

- **Backend:** `GET /v1/signals` (read scope, OpenAPI), a
  `fetch_daily_report` egyetlen adatforrásából válogat; query: `date`,
  `upcoming_only=true`, `market`, `line`, `outcome`, `competition_id`,
  `min_avg_pct`, `require`, `limit` (1–50, alap 5). Válasz:
  `signals[]` (minden soron meccs, idő, verseny, piac/vonal/kimenet, Átlag,
  Modell, Forebet, Fair piac, legjobb odds + forrás, források) és `facets`
  (piacok, kimenetek, versenyek darabszámmal a szűrőkhöz).
- **Kliens:** új „Jelzések” fül (`SignalsView`) az `AppTheme` nyelvén: dátum-
  navigáció, „Csak előre” kapcsoló, vízszintes piac- és kimenet-chipek,
  Top N / min. % / verseny szűrők, ranglistás jelzés-kártyák magyar
  AX-címkékkel. A szűrők a `.task(id:)` alapján újratöltik a végpontot.
- **Adat elérhetősége:** a napi riporthoz hasonlóan a reggeli 08:00-s futás
  után fokozatosan teljesedik (12:00/16:00 frissítés); a hiányzó források
  `–`/`null`, nem hamis 0.

## Visszaállítás

Új végpont + kliensnézet + fixture/tesztek; `git revert` a szelet commitjaira.
Adatbázis-séma nem változott.
