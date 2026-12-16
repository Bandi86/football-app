# 2026-07-11 Huracán Ingeniero White – Colón: döntés és terv

Dátum: 2026-12-13. Adatírás nem történt; a scriptek alapból dry-runok.

## 1. A sor

| Mező | Érték |
|---|---|
| id | `01a1e9e9-2d4f-76da-ad8a-e438cde112f2` |
| Verseny | Primera Nacional (AR), szezon 2026/27 |
| Csapatok | Huracán Ingeniero White – Colón |
| Kezdés | 2026-07-11 14:00 (helyi), `date_only` |
| Státusz | `finished`, eredmény 0:2 (nincs félidő) |
| Forduló | nincs (`NULL`) |
| Forrás | v1-import (`fixture-1.0`), 2 aktív forrás-híd: `v1-2116896`, `v1-2628063` |
| Gyerekek | 1 eredmény, 1 kapu-sor, 20 provenance, 0 statisztika / odds / link / jegyzet |

A párja a LaLiga 2 [ES] alatti sor (`01a24afd-96ef-76ed-a55f-a7bfc6e6fdfa`) volt:
2026-12-12-én archiváltan törölve. Mindkét sor ugyanazt a 0:2-t hordozta, tehát
egy forrásból, kétszer került be.

## 2. Webes ellenőrzés

1. **A Primera Nacional 2026 Zona A-ban nincs Huracán Ingeniero White.** A 18
   csapat: All Boys, Ferro, Dep. Madryn, Chaco For Ever, Dep. Morón,
   Estudiantes (BA), Racing (Cba.), Los Andes, Mitre (SdE), Almirante Brown,
   Ciudad de Bolívar, Colón, Central Norte, Godoy Cruz, San Telmo, San Miguel,
   Defensores de Belgrano, Acassuso.
   Forrás: [TyC Sports, zónák](https://www.tycsports.com/primera-nacional/sorteo-primera-nacional-2026-bombos-horario-y-donde-ver-en-vivo-id704568.html),
   [Wikipedia](https://es.wikipedia.org/wiki/Campeonato_de_Primera_Nacional_2026).
2. **A 20. fordulóban (2026-07-11–13) Colón a Central Norte ellen játszott:**
   2026-07-12, 4:0 (Lago 2, Bonansea 2).
   Forrás: [ESPN fixture](https://espndeportes.espn.com/futbol/argentina/nota/_/id/16309932/primera-nacional-2026-fixture-fecha-hora-resultados-formato-torneo-b-nacional),
   [La Nación](https://www.lanacion.com.ar/deportes/futbol/colon-santa-fe-vs-central-norte-salta-por-la-primera-nacional-2026-dia-hora-y-como-ver-online-nid11072026),
   [Uno Santa Fe](https://www.unosantafe.com.ar/colon/el-minuto-minuto-del-partido-colon-y-central-norte-n10269295.html),
   [Noticias Argentinas](https://noticiasargentinas.com/deportes/-primera-nacional--gimnasia-de-jujuy-igualo-con-chacarita-y-mantiene-la-punta-de-la-zona-b_a6a544fea222a027f5f5f2e5c).
3. A 2026-07-11-i sávban a valódi párosítások (San Telmo–Chaco For Ever,
   San Miguel–Ferro, Morón–Madryn, Los Andes–Bolívar, All Boys–Almirante Brown,
   Estudiantes–Mitre, Tristán Suárez–Chicago, Rafaela–Maipú) egyike sem ez a sor.

## 3. Döntés

**Törlés** (import-artefaktum), nem átirányítás és nem önálló sor.

- **Miért nem marad önálló sor:** nincs forrás arra, hogy ez a két csapat
  bármikor találkozott volna; a Huracán Ingeniero White nem tagja a divíziónak.
- **Miért nem átirányítás:** a sor már a helyes versenyben (Primera Nacional)
  van; nincs olyan valódi fixture, amelyre át lehetne irányítani. A 20. fordulós
  Colón-meccs (Colón–Central Norte 4:0) **más** párosítás, azt nem lehet
  „relinkkel" megkapni.
- **Miért törlés:** a hamis pár a Colón 20. fordulós helyét foglalja el, és egy
  0:2-t visz Colón statisztikájába. A törléssel a sor eltűnik; a hiányzó valódi
  forduló külön szeletben pótolható.

## 4. Végrehajtási terv

Sorrend (minden lépés egy tranzakcióban, alapból `ROLLBACK`):

1. **Őrök** — a sor létezik, `finished`, kickoff 2026-07-11, `date_only`,
   Primera Nacional, Huracán Ingeniero White – Colón, 0:2, nincs stats/odds/
   insight/link/jegyzet/predikció. Bármely eltérés → hiba, nincs írás.
2. **Archívum** — `ops.audit_event`, `action='match_delete_artifact'`,
   `policy='laliga2-huracan-iw-colon-delete-2026-12-13'`; a `detail` a teljes
   meccssor, eredmény, kapu, provenance és forrás-hidak JSON-je. Ez a
   visszaállítás forrása, ezért nem kell a `ops.dedupe_archive` (annak
   `survivor_id` kötelező, és itt nincs túlélő).
3. **Forrás-hidak** — a 2 aktív híd `rejected` lesz (aktív híd nem mutathat
   törölt meccsre).
4. **Törlés** — `ops.publish_gate` (nem kaszkádol), `fact.provenance`, majd
   `core.match` (a `core.match_result` kaszkádol).
5. **Utóellenőrzés** — 0 sor, 0 gyerek, 0 aktív híd, 1 audit-esemény,
   0 Huracán Ingeniero White Primera Nacional sor.

Scriptek:

- `scripts/archive/2026-12/check-2026-12-13-huracan-iw-colon-row.sql` — read-only állapotkép.
- `scripts/archive/2026-12/corrections-2026-12-13-huracan-iw-colon-delete.sql` — javítás,
  dry-run alapból; `-v apply=true` ír.
- `scripts/archive/2026-12/rollback-2026-12-13-huracan-iw-colon-delete.sql` — visszaállítás az
  audit JSON-ből, szintén dry-run alapból.

## 5. Mért eredmény (2026-12-13, dry-run)

- Check script: exit 0; a sor megvan, 9 gyerektábla-számláló a fentivel egyezik.
- Delete dry-run: exit 0. A tranzakción belül: `INSERT 0 1` (audit),
  `UPDATE 2` (hidak), `DELETE 1` (kapu), `DELETE 20` (provenance),
  `DELETE 1` (meccs). Utóellenőrzés: 0 sor, 0 gyerek, 0 aktív híd, 1 audit.
  Meccsszám a tranzakcióban: 1 236 394. Utána `ROLLBACK` — adat nem változott.
- Rollback-próba (szintén ROLLBACK-kel zárt tranzakcióban): a törlés után
  visszaállítva 1 meccs, 1 eredmény, 1 kapu, 20 provenance, 2 aktív híd —
  azaz a törlés előtti állapot.

## 6. Következő döntési pontok

1. Futtassuk-e az `apply`-t (éles törlés)?
2. Pótoljuk-e külön szeletben a valódi **Colón–Central Norte 4:0** sort
   (2026-07-12, 20. forduló)? Ehhez forrás-link is kell.
3. Melléklelet, külön szelet: Colón két sora ugyanarra a meccsre —
   `Mitre Santiago d. Estero – Colón` (2026-10-11 22:00) és
   `Club Atlético Mitre – Colón` (2026-10-11 21:00). Ez duplikált entitás,
   nem ennek a sornak a kérdése.
