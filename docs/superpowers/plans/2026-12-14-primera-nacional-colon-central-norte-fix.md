# 2026-12-14 — Primera Nacional: a Colón 2026-07-11-i sora (Huracán Ingeniero White – Colón)

**Státusz: TERV — adat nem változott.** A script dry-runja lefutott, írás nem történt.

## 1. Kérdés

Ki volt a `Colón` ellenfele a 2026-os Primera Nacional 2026-07-11 körüli fordulójában?
A DB-ben a `01a1e9e9-2d4f-76da-ad8a-e438cde112f2` sor áll:
`Huracán Ingeniero White` – `Colón`, 2026-07-11, `date_only`, eredmény **0-2**.

## 2. Forrás-bizonyíték: az ellenfél a Central Norte

| Forrás | Mit mond |
|---|---|
| ESPN Deportes, Colón eredményei 2026 | „Dom., 12 de Jul. — **Colón 4 - 0 Central Norte**”, Brigadier López (juegoId 401843961) |
| unosantafe.com.ar (2026-07-12) | „Colón aplastó **4-0** a **Central Norte** … por la **fecha 20** de la Primera Nacional, zona A. Los goles: Ignacio Lago (2) y Alan Bonanasea (2). Ahora visitará al líder Ferro.” |
| ESPN, arg.2 eredmények 2026-07-11 | a szombati 8 meccs között **nincs Colón**: San Telmo–Chaco For Ever, San Miguel–Ferro, Morón–Madryn, Los Andes–Cdad. de Bolívar, All Boys–Alte. Brown, Estudiantes (BA)–Mitre, Tristán Suárez–Nueva Chicago, Rafaela–Maipú |
| es.wikipedia, Primera Nacional 2026 | 36 csapat, Colón a zona A-ban; a 12 novemberi Colón–Midland 1-0 meccsnél AFA-jelentés hivatkozva |
| futbolargentino.com | 2026-07-05: Deportivo Madryn 1-2 Colón (ez a DB-ben is megvan 07-04-ként) |

Tehát: **az ellenfél a Central Norte (Salta)**, a meccs **2026-07-12**-én, **Colón otthon**, **4-0**, a **20. forduló**.
A `Huracán Ingeniero White` valódi klub (Bahía Blanca, Torneo Regional Federal Amateur); a DB-ben
18 meccse 2017-ből van, Primera Nacional-meccse csak ez az egy — tehát nem játszott a Primera Nacionalban.

## 3. Mi történt a sorral

A sor két v1 rekordból jött, és a rossz orientációjú rekord nyert:

| v1 rekord | Verseny | Kezdés | Hazai forrás-kód | Vendég forrás-kód | Eredmény |
|---|---|---|---|---|---|
| `v1-2116896` | Primera Nacional 2026 | 2026-07-11 | `v1t-19368` = **Colón** | `v1t-8128` = **Central Norte** | **4-0** |
| `v1-2628063` | „La Liga 2” 2026/27 | 2026-07-11 | `v1t-7295` = Huracán Ingeniero White | `v1t-19368` = Colón | 0-2 |

A `v1-2116896` pontosan a valódi meccs: **Colón 4-0 Central Norte**. A DB-sor mégis a
`v1-2628063` oldalait és eredményét hordozza (Huracán IW – Colón, 0-2). A 2026-12-13-i
dedupe ezt a sort tartotta meg, mert a LaLiga 2-es párja törlése után ez maradt.

## 4. Célállapot

| Mező | Most | Cél |
|---|---|---|
| `competition_id` | Primera Nacional [AR] | változatlan |
| `season_id` | 2026/27 | változatlan |
| `home_team_id` | Huracán Ingeniero White | **Colón** (`01a1e9e6-e876-7381-8243-a69d93e74749`) |
| `away_team_id` | Colón | **Central Norte** (`01a20d19-5c1e-74b5-b8de-30e0b2db79b4`) |
| `kickoff_at` | 2026-07-11 12:00 UTC | **2026-07-12 12:00 UTC**, `date_only` marad |
| `round_label` | üres | **20** |
| `match_result` | 0-2 | **4-0** |

Nem változik: verseny, szezon, állapot (`finished`), forrás-refek, archívum.

## 5. Miért nem törlés vagy új sor

- A meccs valódi, tehát törölni nem szabad.
- Új sor létrehozása duplikátumot adna: a `Colón`–`Central Norte` 2026-07-12 párra ma
  nincs más sor a DB-ben (mért: 0), és a sor a valódi meccset ábrázolja rossz linkekkel.
- A javítás a meglévő sort igazítja a forráshoz, ezért nincs duplikációs kockázat.

## 6. Végrehajtás

`scripts/archive/2026-12/corrections-2026-12-14-primera-nacional-colon-central-norte.sql`

- dry-run: 1 jelölt, 0 ütközés (mért: 2026-12-14);
- írás: `core.match` (4 mező) + `core.match_result` (2 mező) + 1 `ops.audit_event`
  (`match_identity_correction`, batch `colon-central-norte-2026-12-14`);
- őrök: a sor most a Huracán IW – Colón képet mutatja; a két célcsapat él, AR, senior férfi;
  a forrás-rekord (`v1-2116896`) a Colón–Central Norte 4-0 képet adja; nincs duplikált nap;
- idempotens: csak akkor ír, ha a hazai csapat még Huracán Ingeniero White;
- visszaállás: a script kiírja a rollback `UPDATE`-eket az audit `old_row` mezőjéből.

## 7. Nem ellenőrzött

- A pontos kezdési időpont (a források csak napot adnak; a sor `date_only` marad).
- A fordulószám: a források „fecha 20”-at írnak; a terv a 2026-os szezon zonális beosztását
  nem ellenőrizte (a DB-ben a körök nagy része címkézetlen).
- Az AFA hivatalos jegyzőkönyve nem lett letöltve; a bizonyíték ESPN + helyi sajtó + Wikipedia.
