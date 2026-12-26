# Napi részletes áttekintő (Daily Report) — design

Dátum: 2026-12-23
Állapot: a felhasználó által rögzített döntések alapján jóváhagyva

## Cél

Minden napra teljes, visszakövethető áttekintő: a nap összes meccse (időpont,
csapatok, verseny, státusz) és minden kiemelt piac kimenetele, a legjobb
elérhető oddssal, a fair piaci valószínűséggel, a saját modell és a Forebet
valószínűségével — piac + vonal + kimenet bontású táblákban, **Átlag %** szerint
csökkenő sorrendben. Elérhető API JSON-ként és naponta generált HTML-fájlként.

## Rögzített döntések

- **Kimenet:** `GET /v1/report/daily/{date}` (read-only JSON) + napi HTML-fájl
  (`~/Library/Application Support/FootballAppV2/reports/YYYY-MM-DD.html`,
  `FOOTBALL_DAILY_REPORT_DIR` felülírhatja; a repóba nem kerül).
- **Rangsor egysége:** `(piac, vonal, kimenet)` külön tábla, pl. „1X2 · Hazai
  győzelem”, „Over 8.5 Corners”, „BTTS · Igen”; sorok **Átlag %** csökkenően.
- **Átlag %:** `(modell_% + forebet_%) / 2`; ha csak az egyik van, az az érték;
  ha egyik sem, `null` (HTML: `–`) és a sor a lista végére kerül.
- **Fő piacok:** 1x2 (H/D/V); ou 0.5–4.5 (over/under); btts (yes/no); dc
  (home_draw/home_away/draw_away); dnb (home/away); home/away_clean_sheet
  (yes/no); odd_even (odd/even); cards 3.5/4.5/5.5; corners 8.5/9.5/10.5;
  ht_1x2 (H/D/V).
- **Extra szekció:** csak adatokkal rendelkező dinamikus piacok: exact_score,
  double_chance, ht_double_chance, htft, asian_handicap, goalscorers, score.
- **Hiányzó adat:** minden napi meccs minden fő táblában szerepel; hiány
  `null` (JSON) / `–` (HTML). A fejléc mutatja a lefedettséget
  (odds / modell / Forebet darabszám a napi meccsekre).
- **Odds:** kimenetenként a legjobb elérhető ár (`price > 1.0`), mellette a
  forrás és a rögzítés ideje.
- **Fair piaci % (de-vig):** mindig egyetlen koherens pillanatképből (azonos
  forrás + fázis + időbélyeg, teljes kimenetkészlettel), külön forrás-
  jelöléssel; a legjobb odds ettől eltérő forrásból is lehet. Ha nincs teljes
  koherens kép, a fair % `null`.
- **Napi generálás:** budapesti napra 08:00, 12:00, 16:00 (worker tickenként,
  ha a fájl régebbi a következő ütemezett óránál); on-demand CLI bármely
  dátumra; API nem ír fájlt.
- **Idő:** a nap és a megjelenített kezdés Europe/Budapest szerint; a JSON
  UTC időbélyeget és `kickoff_local` (`HH:MM`) mezőt is ad.

## Források és korlátok

- **Modell:** `analytics.prediction`, a `-bt-` backtest-verziók kizárásával,
  meccsenként/piaconként a legfrissebb `as_of` (azonos időnél a legfrissebb
  `model_version`). `probability` 0–1 → százalék.
- **Forebet:** `fact.match_insight.forebet->'markets'` (meccsenkénti legfrissebb
  rögzítés). Teljes `prob_split` a 1x2/ht_1x2/btts/ou25/cards/corners
  piacokra; egyes kimenetekre csak `pick + prob_pct` (double_chance, htft,
  asian_handicap). A `prob_split` sorrendje: 1x2/ht_1x2 `[H,D,V]`,
  btts `[No,Yes]`, ou25/cards/corners `[Under,Over]`. A `goalscorers`/`score`
  piacok csak akkor jelennek meg, ha van százalék-adat.
- **Odds:** `fact.odds_quote` + `fact.odds_snapshot.captured_at`; a nyers
  Tipplap-piacok (pl. `exact_score:<id>`, `btts` 01–04) nem képezhetők le
  egyértelműen, ezek kimaradnak a táblákból, de a meccs `odds_count`-jában
  szerepelnek.
- A riport nem ellenőrzött előrejelzés; a nyers forrásadatokból as-of
  számol, nincs jövőbeli információ.

## Visszaállítás

Új modulok + route/CLI/worker bekötés; `git revert` a szelet commitjaira.
Adatbázis-séma és migráció nem változik. A generált HTML-fájl törlése
nem érinti a kanonikus adatot.
