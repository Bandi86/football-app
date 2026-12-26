# Főoldal és meccsrészletező újratervezése — terv

Kapcsolódó specifikáció: `docs/superpowers/specs/2026-12-26-app-ui-redesign-design.md`.

## Szeletek

- [x] **U1 — főoldali hierarchia:** hét KPI-chipből háromra szűkítés, a
  hatkártyás rács három alacsony panelre cserélése, a ritka widgetek kivétele
  a kezdőnézetből.
- [x] **U2 — meccsrészletező:** a fülek egy kiválasztott szekciót mutatnak;
  középre rendezett hero és korlátozott olvasási szélesség; a dupla cím eltűnt.
- [x] **U3 — élő eredmény:** a napi nézetből átadott `DayMatch` eredménye
  tartalékként megjelenik, ha a meccsrészletező eredménye hiányzik.
- [x] **U4 — kapu:** Core- és app unit teszt, valós macOS felületen főoldal,
  meccsnézet és elemzés-szekció ellenőrzése.

## Ellenőrzési jegyzet

- `swift test`: 226 teszt, 0 hiba.
- `xcodebuild test ... -only-testing:FootballAppTests`: 162 teszt, 0 hiba.
- A teljes scheme UI-runnerrel indult első próbája a unit tesztek után nem
  zárult le; a célzott app unit teszt külön zöld lett.
- A képernyőolvasó, billentyűzetes fókuszkör és világos mód manuális próbája
  nem része ennek az ellenőrzésnek.
