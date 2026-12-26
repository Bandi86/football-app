# Főoldal és meccsrészletező vizuális újratervezése

## Cél

A napi meccslista több helyet kapjon az ablakban, a részletező pedig egyetlen
áttekinthető adatlap legyen, amelyben a felhasználó egy kiválasztott szekcióra
fókuszálhat.

## Főoldal

- A dátum és a napi összesítők maradnak az oldal tetején.
- A hét ismétlődő KPI-chip helyett az élő, következő és lezárt mérkőzések
  száma jelenik meg; az összes meccs, odds és időjárás a dátumsávban marad.
- A hatos, fix magasságú widgetrács helyett három panel jelenik meg: nap
  fókusza, legjobb értékjelöltek és adatlefedettség.
- A ritkán kitöltött piacmélység és Elo-widget kikerül a nyitóképernyőről.
- A panelmagasság 112–124 pt, így a meccslista több helyet kap.

## Meccsrészletező

- A felső szekciósáv valódi nézetválasztó: egyszerre csak a kijelölt szekció
  tartalma látszik.
- Az összes szekció elérhető; hiányzó adathoz a meglévő magyar üres állapot
  jelenik meg.
- A fő tartalom legfeljebb 1360 pt széles, a scoreboard legfeljebb 1120 pt,
  középre rendezve. A meccs címe csak egyszer jelenik meg.
- Napi nézetből megnyitva az élő eredmény a napi lista frissebb adatából jön,
  ha a részletező végpont még nem ad eredményt. Nem élő vagy hiányzó állásból
  nem készül becsült eredmény.
- Az API-szerződés, az adatréteg és a tárolás nem változik.

## Akadálymentesség és állapotok

- Megmaradnak a stabil `match.detail.section.*` azonosítók és címkék.
- A szekciók adat-hiány állapota továbbra is szöveges magyarázatot ad.
- Az átmenet tiszteletben tartja a Reduce Motion beállítást.

## Elfogadási feltételek

- A főoldali widgetek legfeljebb egy sorban vannak, a meccslista láthatóan
  több függőleges helyet kap.
- Szekcióváltáskor a korábbi tartalom eltűnik és a kiválasztott tartalom
  jelenik meg.
- Az élő meccs eredménye egyezik a napi listáéval, ha a részletező válasza
  üres.
- Core- és app unit teszt zöld, a valódi macOS felületen a főoldal és egy
  meccsnézet vizuálisan ellenőrzött.
