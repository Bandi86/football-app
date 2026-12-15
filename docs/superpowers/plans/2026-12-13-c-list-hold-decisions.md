# C-lista: a 3 HOLD elem forrás-ellenőrzése és döntési javaslat (2026-12-13)

**Állapot: javaslat. Adat nem változott.**
Kiindulás: `docs/superpowers/plans/2026-12-12-c-list-team-fix.md` 2. pont
(HOLD lista).

---

## 1. Al Najma — duplikátum-gyanús meccsek

### 1.1. Mért állapot

Nem **egy** duplikátum-pár van, hanem **kettő**. Mindkettő a szaúdi
`Saudi First Division` versenyben:

| Nap | Sor A (BH entitás) | Sor B (SA entitás) |
|---|---|---|
| 2026-09-01 | `01a26453-8021` Al-Najma – Al Jabalain, 02:00, `verified_publish` | `01a21285-abc3` Al Najma – Al Jabalain, 19:40, `provisional_publish` |
| 2026-09-07 | `01a26453-85ff` Al Okhdood – Al-Najma, 14:00, `verified_publish` | `01a2125e-f5c7` Al Akhdoud – Al Najma, 19:20, `provisional_publish` |

Két extra jel:

- a 2026-09-07-i páron az **ellenfél is duplikált entitás**
  (`01a20cb7-7676…` „Al Okhdood” és `01a1fc04-fcc7…` „Al Akhdoud”);
- a kickoff-idők 17 órával térnek el (02:00 / 14:00 vs 19:40 / 19:20).

### 1.2. Döntési javaslat

**Tartsuk meg a B sort (SA entitás), és archiváljuk az A sort.**

- A klub a szaúdi Al-Najma (Unaizah): a 2010–13 közötti és a 2026/27-es
  `Saudi First Division` meccsek az SA entitásra tartoznak. Forrás:
  [RSSSF 2010/11](https://www.rsssf.org/tabless/sau2011.html),
  [RSSSF 2012/13](https://www.rsssf.org/tabless/sau2013.html),
  [Al-Najma SC (Saudi Arabia)](https://en.wikipedia.org/wiki/Al_Najma_SC_(Saudi_Arabia)).
- A B sor kickoff-ideje hihető (19:40 CEST = 20:40 helyi KSA); az A sor
  02:00 CEST = 03:00 helyi KSA, ami bajnoki meccsnél nem valószínű.
- **Miért nem `footballctl dedupe matches`:** a `is_same_match` feltétele a
  **azonos `kickoff_at`** (`rust/crates/storage/src/repositories/dedupe.rs:872`).
  Itt a két sor 17 órával tér el, ezért az eszköz nem párosítja őket.
  Kézi, auditált lépés kell: archiválás + a forrás-megfigyelések átemelése a
  túlélő sorra.

**Külön lépés:** az `Al Okhdood` / `Al Akhdoud` csapat-duplikátum merge-e
(entitás-szint). Ez a meccs-archiválás után is megmarad.

**Kockázat:** ha a 02:00-s sor a valódi (más időzónából átvett) adat, akkor a
túlélő rossz időpontot kap. Ellenőrzés: a forrás-megfigyelések kickoff mezője
a két soron.

## 2. Al Shorta [SY] — a 2026-11-19-i meccs

### 2.1. Mért állapot

- Meccs: `01a1f39d-3b4a-7026-b265-30eef79529f0`, 2026-11-19, `Premier League`
  [SY], Al Shorta (`01a1f398-e4c3-7512-a4ff-10b71a156b46`) – Tishreen.
- Az entitás **már külön** áll a szír ligában: 1 meccse van, országa **NULL**.
- Az iraki Al-Shorta (`01a1f823-93a4…`) **nincs** érintett ebben a meccsben.

### 2.2. Döntési javaslat

**A meccs helyes, nem kell mozgatni. Az entitás országát SY-ra kell állítani.**

- Forrás: Syrian Premier League, 6. forduló, 2026-11-19, Al-Shorta Damascus
  1–2 Tishreen, Al-Fayhaa Stadion, Damaszkusz:
  [365Scores](https://www.365scores.com/en-uk/football/match/syrian-premier-league-564/al-shorta-damascus-tishreen-sc-8333-8341-564),
  [TheSportsDB](https://www.thesportsdb.com/season/5256-syrian-premier-league/2026-2027),
  [Darbah](https://darbah.com/en/league/syria-premier-league/results).
- Opcionális: kanonikus név `Al-Shorta Damascus` + alias, hogy ne keveredjen
  az iraki Al-Shorta nevű csapattal. Ez név-döntés, ezért külön jóváhagyás
  kell.

**Gate-hatás:** nincs. A `Premier League [SY]` verseny országa SY, a csapat
ország nélküli (XX) → nem blokkol.

## 3. Police United — 2 CAF Champions League meccs

### 3.1. Mért állapot

- Meccsek: `01a255d7-8b5f…` (2025-10-17) és `01a255d7-8cc9…` (2025-10-24),
  `CAF Champions League`, verseny-ország XX, ellenfél Al Hilal Omdurman.
- A meccsek most a **Police United (TH)** entitáson vannak.
- Két lehetséges kenyai Police entitás létezik:
  - `01a1fdc9-31fe-7120-a2ac-71be38c24add` „Police FC”, soccerway ref
    `AX15Kdd9`, **0 meccs**, ország NULL;
  - `01a1fa06-71ae-7144-841d-e027ab419ada` „Kenya Police”, **6 meccs** a
    kenyai bajnokságban, ország NULL.

### 3.2. Döntési javaslat

**A 2 meccs a kenyai Police FC-hez tartozik. A túlélő entitás a
`01a1fa06-71ae…` „Kenya Police”; a `01a1fdc9-31fe…` „Police FC” olvadjon bele,
utána a 2 meccs oldala erre mutasson, ország KE.**

- Forrás: a 2025/26 CAF Champions League 2. előselejtezője, Kenya Police FC –
  Al Hilal Omdurman 0–1 (Nairobi, 2025-10-17), majd 1–3 (2025-10-24):
  [CAF](https://www.cafonline.com/caf-champions-league/news/adetunji-brace-fires-al-hilal-past-police-to-reach-group-stage),
  [2025–26 CAF CL selejtező](https://en.wikipedia.org/wiki/2025%E2%80%9326_CAF_Champions_League_qualifying_rounds),
  [Transfermarkt](https://www.transfermarkt.com/al-hilal-omdurman/vereinsspielplan/verein/8430/saison_id/2025).
- Az `AX15Kdd9` azonosító a hivatkozott CAF/Wikipedia-meccslinksávban a
  Kenya Police FC azonosítója — ez támasztja alá, hogy a `31fe` entitás is a
  kenyai klub.

**Correkció a 2026-12-12-es tervhez:** ott az áll, hogy a „meglévő `Police FC`
entitás KE országú”. Ez nem igaz: a `31fe` országa NULL, és 0 meccse van.
Ezért kell előbb entitás-merge, aztán ország, aztán meccs-átírás.

**Gate-hatás:** nincs. A CAF-verseny országa XX (semleges), ezért a meccsek
nem blokkolnak.

## 4. Összegzés

| Elem | Döntés | Adatlépés | Gate-hatás |
|---|---|---|---|
| Al Najma 2026-09-01 | a BH-sor duplikátum | archiválás + megfigyelés-átemelés | nincs |
| Al Najma 2026-09-07 | a BH-sor duplikátum | ugyanaz | nincs |
| Al Okhdood / Al Akhdoud | egy klub, két entitás | entitás-merge | nincs |
| Al Shorta [SY] | a meccs helyes | entitás országa → SY | nincs |
| Police CAF (2 meccs) | Kenya Police FC | entitás-merge + ország KE + 2 meccs oldalának átírása | nincs |

Egyik elem sem blokkolja a publish gate-et, mert a verseny országa semleges
(XX) vagy a csapat ország nélküli.

## 5. Nem ellenőrzött

- Az Al Najma két sora közül melyik kickoff-idő a valódi: a
  forrás-megfigyelések (`fact.source_observation`) kickoff mezőjét nem
  néztem meg soronként.
- Az „Al Okhdood” / „Al Akhdoud” duplikátum melyik entitás a jobb (meccsszám,
  forrás-ref) — merge-irány még nincs eldöntve.
- Az Al Shorta Damascus névátírás hatása a kliens megjelenítésre.

## 6. Következő döntési pont

1. Jóváhagyod a 4 adatlépést (2 archiválás, 2 entitás-merge, 1 ország, 2 meccs
   átírás)?
2. Az Al Najma soroknál melyik kickoff-idő legyen a túlélőé: a 19:40-es
   (javaslat) vagy a 02:00-es?
