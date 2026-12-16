# 2026-12-14 — A LaLiga 2-es 96f1 sor (2026-07-12 Linares – Colchagua) döntése

**Státusz: DÖNTÉS — verseny-átírás. Adat még nem változott.**

## 1. Kérdés

A `01a24afd-96f1-71a5-8284-ba9549028dc1` sor a `LaLiga 2` [ES] versenyben van,
2026-07-12-i kezdéssel, `Linares Deportivo` [ES] – `Colchagua` [CL] párossal,
4:0 eredménnyel. A 2026-12-13-i dedupe ezt a sort kihagyta, mert nem talált
primera B-s párját. Kérdés: van-e párja, és ha nincs, mi legyen a sorral?

## 2. Forrás-bizonyíték: a meccs valódi

Külső források szerint a meccs 2026-07-12-én lejátszódott, 4:0-ra:

| Forrás | Mit mond |
|---|---|
| campeonatochileno.cl, `/match/deportes-linares-colchagua-2026-07-12/` | `Liga de Segunda División Panini`, **Fecha 14**, 12 de julio 15:30, Estadio Tucapel Bustamante, **4 : 0**, félidő 0-0, játékvezető Agustín Valenzuela Chamorro |
| t13.cl, „Liga Segunda División 2026: Calendario” | Fecha 14 (11–12 julio): „12/07 - 15:30 Deportes Linares **4-0** Colchagua” |
| linaresenlinea.cl (2026-07-13) | „Deportes Linares goleó 4-0 a Deportes Colchagua”, a csapat a harmadik helyen zárta az alapszakaszt |
| thesportsdb.com, event 2443467 | `Chile Segunda División` 2026, **Round 14**, 2026-07-12 19:30 UTC, FT |
| sportytrader.com | 12/07/2026, `Segunda Division`, 4-0 |
| globalsportsarchive.com, match 4121804 | a meccs „Segunda **La Liga 2D** 2026” néven szerepel |

Az utolsó sor magyarázza a hibát: a forrás a chilei **másodosztály alatti
harmadik osztályt** (Segunda División Profesional) „La Liga 2D” néven írja, és
a v1 import ezt „La Liga 2” [ES]-ként vette fel.

## 3. Forrás-bizonyíték: Primera B [CL] pár NINCS

| Mérés | Érték |
|---|---|
| Primera B [CL] meccs 2026-06-29 … 2026-07-17 között | **0** |
| Primera B [CL] meccs 2026-07-12-én (bármely csapat) | **0** |
| `Colchagua` összes DB-meccse | 2 (2026-05-10 Primera B, és ez a sor) |
| `Linares Deportivo` Primera B-meccsei | 11 (2026-03-22 … 2026-06-28) |
| A Fecha 14 többi meccse a DB-ben (2026-07-11/12) | **0** |
| A sor forrása | csak `v1-import` (`v1-2601577`), 5 observation, mind „La Liga 2” [ES] |
| Saját verseny a payloadban | `La Liga 2` / ES / 2026/27, `kickoff_precision: date_only`, `duplicate_placeholder: true` |

A 12 archivált testvérsor mind `date_only` és `duplicate_placeholder` volt; 11-nek
volt Prima B párja. Ennek nincs, mert a valódi versenye nem a Primera B, hanem a
chilei harmadik osztály.

**Újraellenőrzés (2026-12-14, a döntés után):** a sor állapota nem változott (LaLiga 2 [ES], 2026/27, Linares Deportivo – Colchagua, 2026-07-12, 4-0); Primera B [CL] sor a párossal 2026-07-11 … 13 között **0**; az archívumban ilyen pár **0**. A döntés érvényes.

## 4. A döntés

| Lehetőség | Értékelés |
|---|---|
| **Törlés** | Elvetve: a meccs valódi, hat külső forrás igazolja. Törölni valódi adatot nem szabad. |
| **Marad, ahogy van** | Elvetve: a `LaLiga 2` [ES] 2026/27 spanyol bajnokság, spanyol csapattal a hazai oldalon, chilei csapattal a vendég oldalon — ez a kontextus lehetetlen, és a sor most látszik a felületen. |
| **Verseny-átírás** | **Ezt választjuk.** |

Cél: a `Primera B` [CL] verseny `2026/27` szezonja
(`competition_id = 01a1fb4d-0065-7357-b2a5-e6aa68115b38`,
`season_id = 01a1fb4d-0065-7357-b2a5-e6aba372d980`), mert ebben a szezonban él a
11 testvérsor és ugyanez a csapatkör (Colchagua, Lota Schwager, Deportes Rengo,
Provincial Osorno, General Velásquez, Linares Deportivo). A `round_label` a
forrás szerint `14`.

A cél verseny neve pontatlan (a valódi sorozat a chilei harmadik osztály), de a
DB-ben nincs chilei `Segunda División` verseny. A név-javítás külön szelet, nem
ez a döntés. A 11 testvérsor ugyanebben a versenyben van, ezért ez a sor így
lesz konzisztens a saját családjával.

Nem változik: a csapat-hivatkozások (a hazai oldal a spanyol `Linares Deportivo`
[ES] entitás — a chilei klub neve `Deportes Linares`; ez külön csapat-identitás
kérdés), a kezdés (dátum, `date_only`), az állapot (`finished`), az eredmény (4:0).

## 5. Végrehajtás

`scripts/archive/2026-12/corrections-2026-12-14-laliga2-96f1-competition-reassign.sql`

- dry-run: 1 jelölt, 0 ütközés (mért: 2026-12-14);
- írás: `core.match.competition_id`, `season_id`, `round_label` + 1 `ops.audit_event`
  (`match_competition_reassign`, batch `laliga2-96f1-reassign-2026-12-14`);
- idempotens: csak akkor ír, ha a sor most is a `LaLiga 2` [ES] versenyben van;
- visszaállás: a script kiírja a rollback `UPDATE`-et az audit `old_row` mezőjéből.

## 6. Nem ellenőrzött

- A chilei harmadik osztály és a `Primera B` [CL] 2026/27 szezon összekeveredése
  a DB-ben nagyobb hiba (a szezonban 7 harmadik osztályú csapat van). Ennek
  rendezése nem része ennek a döntésnek.
- A hazai csapat entitás (`Linares Deportivo` [ES]) helyessége nem ellenőrzött.
- A kezdés pontos ideje (19:30 UTC) ismert a forrásból, de a sor `date_only`
  marad, hogy illeszkedjen a testvéreihez.
