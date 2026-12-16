# App-reform előkészítés (2026-12-16)

Új ág: `feat/app-reform-2026-12-16`, kiinduló commit: `adf7c02` (= `main`
és `origin/main`). A rendezési kör (git, scripts/docs, gyorsítások, research
és backend audit) ezen a ponton a `main`-en van, a munkakönyvtár tiszta.

## Kiinduló állapot

- Git: `main` = `origin/main` = `adf7c02`; csak ez az ág és a
  `feat/app-reform-2026-12-16` létezik.
- Backend kapu (2026-12-16): `cargo fmt --all --check` EXIT 0,
  `cargo clippy --workspace --all-targets -- -D warnings` EXIT 0,
  `cargo test --workspace -- --test-threads=1` EXIT 0 (139 bináris,
  934 teszt).
- Kliens: `apps/FootballApp` (~69 fájl), `apps/FootballAppCore` (~115),
  `apps/FootballAppTests` (~16), `apps/FootballAppUITests` (1),
  `apps/project.yml` (XcodeGen). A legutóbbi rögzített kliens-mérés
  (2026-12-15-i checkpoint): 199 Core + 136 app teszt zöld; ebben a körben
  a Swift tesztek nem lettek újrafuttatva.
- A generált `apps/FootballApp.xcodeproj` és az `apps/.build` a
  takarításban törlődött; az első kliens lépés előtt:
  `cd apps && xcodegen generate && cd ..`.
- Adatbázis: a napi daemon és a worker fut; a rendezési kör adatbázist nem
  módosított. Nyitott adatminőségi pontok külön szeletre:
  - 83 research-kapcsolt lejárt `scheduled/live` sor (lásd
    `docs/operations/2026-12-16-research-audit.md`),
  - 2 C-csoportos forrás-ellenőrzést igénylő meccs (2026-12-16-i checkpoint),
  - `integrity::report_fast` ~2,8–5,9 s (index/migráció nélkül maradt).

## Kiinduló architektúra

```text
apps/FootballApp/          SwiftUI nézetek (napi lista, részletező, versenyek,
                           csapatok, játékosok, modell/Kitti Bot, üzemeltetés)
apps/FootballAppCore/      teszthető üzleti logika, DTO-k, API-kliens
apps/FootballAppTests/     app unit tesztek
apps/FootballAppUITests/   XCUITest akadálymentességi/viselkedési harness
tests/fixtures/contract/   API↔Swift szerződésfixture-ök
rust/                      backend (domain, storage, ingest, identity,
                           verification, api, worker, prediction, kittybot, ai)
```

Kapcsolódó meglévő dokumentumok:
- `docs/superpowers/specs/2026-11-10-swiftui-daily-list-design.md`
- `docs/superpowers/specs/2026-11-20-app-design.md`
- `docs/superpowers/specs/2026-11-25-app-oldalak-bovites-design.md`
- `docs/superpowers/specs/2026-11-26-adatmegjelenites-fotmob-design.md`
- `docs/operations/ui-accessibility-checklist.md`
- `docs/operations/2026-12-16-backend-audit.md`

## Reform-szabályok (a szeletekhez)

1. Minden szelet a `feat/app-reform-2026-12-16` ágon, kicsi és
   visszafordítható; a szelet végén zöld kapu és dokumentált mérés.
2. Az API↔kliens szerződést a `tests/fixtures/contract/*.json` és a két
   oldal tesztjei őrzik; mezőátnevezés/típusváltás csak tudatos, mindkét
   oldali változtatással és szerződésfrissítéssel.
3. Minden képernyőnél marad az akadálymentességi címkeforrás és a
   billentyűzet-navigáció; UI-változásnál valódi macOS viselkedésellenőrzés.
4. A backend üzleti szabályai nem kerülnek a Swift nézetekbe; a kliens a
   helyi API-n keresztül olvas/ír.
5. Nem törlünk adatot, nem telepítünk launchd-ot és nem nyúlunk külső
   projekthez külön felhasználói döntés nélkül.

## Nyitott kérdések a reform indulásához (felhasználói döntés)

1. Mi a reform fő célja: vizuális/UX újratervezés, architektúra-modularizálás,
   új funkciók, vagy mindhárom adott sorrendben?
2. Mely képernyők az elsők (pl. napi lista, meccs-részletező, versenyek,
   csapatok, modell/Kitti Bot, üzemeltetés)?
3. Marad-e a jelenlegi „éjféli stadion” design-rendszer és a meglévő
   adatmegjelenítési elvek, vagy teljesen új irány kell?
4. Az API/backend szerződés változhat-e a reform során, vagy fix?
5. Kell-e a reformhoz külön specifikáció (`docs/superpowers/specs/`) a
   kódolás előtt? (Javasolt: igen, kis, tesztelhető szeletekkel.)
