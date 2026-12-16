# Főoldal és inspector UX-audit / redesign (2026-12-16)

## Kiindulás és minta
A Football Manager 27 / modern sportadat-appok (FotMob, Sofascore) közös tanulsága:
- **egy képernyő = egy fő történet**: bal oldalon a böngészhető lista, jobb oldalon
  a kijelölt elem részletes kontextusa;
- a részletek nem modális ablakokban nyílnak, hanem **ugyanabban a jobb oldali
  panelben navigálnak** (meccs → csapat → verseny → meccs), visszaúttal;
- a widgetek egységesek: minden kártya egy kérdésre válaszol (mikor? kik? mi az
  esély? mi a forma? mi történt? mi hiányzik?);
- a felső sáv a navigációé, a tartalom a listáé és az inspectoré.

## Mi volt jó a jelenlegi főoldalon
- bal lista / jobb részletező kiosztás már megvolt széles ablakban;
- napi KPI-sáv, érdekességek, értékjelölt szűrő, kompakt/kártyás nézet;
- a meccs-részletező 10 szekciója és az Elemzés/Összefüggések tartalom gazdag;
- a keresés, kedvencek, összecsukható ligák jó alapot adnak.

## Mi zavaró / mi hiányzott
- a csapat- és versenyhivatkozások a meccs-részletezőből **modális sheetet**
  nyitottak, elveszítve a bal oldali listát és a kontextust;
- a jobb panel üres állapota csak ennyi volt: „Válassz meccset”;
- nem volt navigációs útvonal (honnan jöttem, hogyan megyek vissza);
- a jobb panel egyetlen nézetet mutatott, nem tudott csapatot/versenyt váltani;
- a meccs-részletező hosszú volt, de az Elemzés már külön szekcióba került.

## Új működés (most beépítve)
- **Inspector stack** a jobb oldali panelen:
  - `match → team / competition / match` célpontok,
  - a meccs-részletező csapat-, verseny- és meccslinkjei nem sheetet nyitnak,
    hanem a panelen belül navigálnak;
  - vissza gomb (⌘[), útvonal-felirat (pl. „Meccs / Csapat”), bezárás;
  - a `TeamSheet` és `CompetitionSheet` beágyazható módban (`embedded`) fut,
    saját fejléc/keret nélkül, ugyanazokkal az adatokkal és fülökkel;
  - a bal oldali lista kijelölése megmarad, a jobb panel vált.
- **Üres állapot** magyarázattal: válassz meccset, a részletezőből csapatra és
  versenyre is ugorhatsz.

## Következő widget-ötletek (a minta alapján, későbbi szeletekre)
1. Csapat-adatlap a jobb panelen widget-rácsban: forma, következő 3 meccs,
   Elo-trend, hazai/idegen mérleg, keret, sérülések.
2. Verseny-adatlap: tabella + következő forduló + legnagyobb value-jelek.
3. Meccs-kártyán közvetlen csapat/liga link (kattintható címer/név), hogy a
   listából is lehessen váltani.
4. Panel összecsukható szekciói és „kedvenc widgetek” beállítás.
5. Kanonikus piac-nevek egységesítése az odds-mátrixban (dc/double_chance stb.).

## Érintett fájlok
- `MatchDetailPanel.swift` — inspector stack, útvonal-sáv, beágyazott nézetek.
- `MatchDetailSheet.swift` — `MatchDetailPane` külső link-callbackjei.
- `TeamSheet.swift`, `CompetitionSheet.swift` — `embedded` mód és navigációs
  callbackek (`onOpenMatch`, `onOpenTeam`, `onOpenPlayer`).
- `ReformComponents.swift`, `ReformMatchVisuals.swift` — korábbi reform-widgetek.

## Frissítés — teljes ablakos főoldal és dashboard (2026-12-16)

A felhasználói visszajelzés alapján a kétoszlopos felosztás megszűnt a
főoldalon:

- a főoldal **100% széles**; a napi lista a teljes szélességet használja;
- a meccsre kattintva **teljes ablakos részletező** nyílik meg, bal felül
  „Vissza” gombbal (⌘[);
- a részletezőből csapatra/versenyre/meccsre kattintva ugyanez a teljes
  ablakos útvonal-stack navigál (meccs → csapat → verseny → meccs), felül
  útvonal-felirattal és vissza gombbal;
- a főoldal tetején **FM27-inspirált dashboard** van:
  - KPI-k (meccs, élő, következő, lezárt, oddsos, modell, érték),
  - értékjelölt szűrő és kártyás/kompakt nézetváltó,
  - widgetek: Nap fókusza, Értékjelöltek (top 3 edge), Adatlefedettség
    (odds/modell/érték arányok), Ezen a napon régen (top 3 történelmi meccs),
  - minden widget kattintható, a megfelelő meccs részletezőjét nyitja.

## Frissítés — 6 widget-es dashboard (2026-12-16)

Az „Ezen a napon régen” widget eltávolítva; helyette a főoldali dashboard
6 azonos méretű widgetet rendez 3 oszlopos rácsban:

1. Nap fókusza (élő most / következő kezdés / legnagyobb Elo-különbség),
2. Értékjelöltek (top 3 modell–piac edge),
3. Adatlefedettség (odds / modell / érték arányok),
4. Piacmélység (top 3 meccs a legtöbb elérhető piaccal),
5. Legnagyobb Elo-különbség (top 3, Elo-értékekkel),
6. Ligák a napon (top versenyek meccsszámmal, kattintásra verseny-adatlap).

Minden widget azonos magasságú, kattintható, és a valós napi adatokból dolgozik.

## Frissítés — teljes ablakos meccs-részletező elrendezés (2026-12-16)

A teljes ablakos részletező a nagyobb felületet kihasználva widget-rácsot kapott:

- a hero alatt 5 azonos magas KPI-widget: Elo, Forma (utolsó 5 pöttyei),
  Tabella-helyezés, Modell 1X2 valószínűségi sáv, H2H-összesítő;
- az Áttekintés kártyái (Bevezető, Hiányzók/sérülések, Kulcsjátékosok)
  adaptív rácsban, egymás mellett;
- a Pre-match, Statisztika (tabella + statisztika) és H2H (H2H + következő
  meccsek) szekciók kétoszlopos adaptív rácsban;
- az Elemzés piac-csoportjai (1X2, kétesély, BTTS, O/U, kapott gól nélkül)
  többoszlopos kártyarácsban jelennek meg.

## Frissítés — meccs-részletező átrendezés és kupa-tabellavédelem (2026-12-16)

- a bajnoki tabella csak liga-formátumú versenyhez jelenik meg: a backend
  a kupákhoz/sorozatokhoz (tier = 0 vagy cup/kupa/copa/coupe/pokal/trophy
  név) nem számol tabellát (home_position/away_position/table_slice üres),
  és a kliens is rejti; a KPI-sávban ilyenkor „Sorozat” kártya jelenik meg
  a fordulóval;
- a KPI-sáv 6 kártyás: Elo, Forma, Tabella/Sorozat, Piaci 1X2, Modell 1X2, H2H;
- az Áttekintés, Pre-match, Statisztika, H2H, Elemzés és Odds szekciók
  adaptív rácsokban rendezve (nem egybefolyó széles sorok);
- az Összefüggések/Elemzés/Elemzési piacok és az Összefüggések kártyák a
  valószínűségek/összehasonlítások mellett animáltan jelennek meg;
- a régi „Saját predikció” kártya csak akkor látszik, ha nincs új Elemzés.

## Frissítés — kreatív vizualizációk a meccs-részletezőben (2026-12-16)

- **Csapat-radar**: ötszögletű Canvas-radar a lövés, kaput talált, szöglet,
  szabálytalanság és xG arányokkal, animált megjelenéssel (Reduce Motion
  esetén azonnali).
- **xG-idővonal**: kumulatív hazai/vendég xG görbe a lövések percei alapján.
- **Lövés-hőtérkép**: 3×2 zónás hőtérkép (kapu előtt / távolabb × bal/közép/jobb)
  darabszámmal és intenzitással.
- A Lövések szekció három kártyás adaptív rácsban jeleníti meg a lövésképet,
  az xG-idővonalat és a hőtérképet.

## Frissítés — csapat advanced metrikák (2026-12-16)

- Új backend végpont: GET /v1/team/{id}/metrics (opcionális competition_id):
  a legutóbbi befejezett verseny/szezon alapján számol csapat- és
  ligaátlagokat a fact.match_stats és core.match_result adataiból.
- Kategóriák: Támadás (gól, xG, lövés, kaput talált, konverzió), Védelem
  (kapott gól, kapott xG, kapott lövés/kaput talált, kapott gól nélküli
  meccsek), Kapus (becsült védés és védési arány a kaput talált lövésekből),
  Középpálya/fegyelem (szögletek, szabálytalanságok, lapok), Eredmény (pont,
  győzelmi arány, BTTS%, O2.5%).
- Minden metrikánál: csapatátlag, ligaátlag, eltérés % és irány (magas/alacsony),
  valamint top erősségek és gyengeségek; összefüggés-mutatók (több lövés /
  kaput talált / xG / szöglet / lap mint az ellenfél -> győzelmi arány és
  pont/meccs az összesített arányhoz képest).
- A TeamSheet (csapat-adatlap, a meccs-részletezőből is elérhető) új
  „Advanced metrikák” kártyát kapott; birtoklás hiányában ezt a UI is
  kimondja, nem talál ki értéket.
