# Játékvezető-duplikátumok kanonikus alakja — terv és dry-run (2026-12-12)

**Státusz: TERV + dry-run. Adatváltozás nem történt.** A felderítő
lekérdezések és a dry-run script csak SELECT-et futtattak.

**Mért állapot (2026-12-15): a 96 review-sor mind `approved` (0 pending), a
96 névhez 96 külön referee entitás és 96 alias tartozik.** A 47 csoportban
így 2 (a G44-ben 4) entitás van; **a csoportonkénti egy entitás csak
entitás-merge-dzsel érhető el** — az approve / approve-create út ezt nem
adja (a sorok már approved-ak, a kanonizáló script SKIP-el). A check script
elvárt értékei ezt a mért állapotot tükrözik (7. pont). Az entitás-merge út
és a G05 dry-run: `docs/superpowers/plans/2026-12-15-referee-entity-merge.md`.

Kiindulás: `docs/superpowers/plans/2026-12-11-referee-review-triage.md` 3.
szakasza (95 név, 48 pár-csoport). Ez a terv a csoportokat **egy entitásra**
viszi, és a hozzá tartozó döntést, auditot és visszaállítást rögzíti.

## 1. Mért kiinduló állapot (dev DB, 2026-12-12)

| Ellenőrzés | Érték |
|---|---|
| Referee entitás (`merged_into_id IS NULL`) | **1 195** |
| Pending referee review | **2 756** |
| A triázs 95 neve + `Sultan Mohammed` | 96 név |
| Ebből pending review-sor | **96 / 96** (mindegyik pontosan 1) |
| Ebből létező referee entitás (foldolt név) | **0** |
| Ebből létező alias (foldolt név) | **0** |
| Csoport (union-find a pár-listán) | **47** |

Következmény: nincs mit „összevonni” — **egyetlen entitás sem létezik** ezekre
a nevekre. Az „egy entitásra mutassanak” cél csak úgy érhető el, hogy
csoportonként **egy** új entitás jön létre, a többi alak pedig ehhez az
entitáshoz kötődik (forrás-ref + alias). A 2026-12-11-es bootstrap terv e
nélkül 2 648 külön entitást hozott volna létre, köztük 95 duplikátum-alakot.

A triázs 48-at írt, a pár-lista viszont 47 csoportot ad: a `Sultan Mohamed` /
`Sultan Mohamed Saleh` / `Sultan Mohamed Yousif` három pár két csoportja
ugyanabba a láncba tartozik. Ezt a csoportot először HOLD-ra tettük; a 4.
pontban webes forrásból eldöntöttük.

## 2. Kanonikus alak szabályai

A szabály a triázs alak-leírására épül, nem találgat:

1. **Diakritikus alak** — ha a két alak foldolva azonos (`identity.fold_name`
   szerint), akkor a jelesebb írásmód a kanonikus (`Andrei Moroiţă`,
   `Vojtěch Opočenský`). A fold miatt a másik alak ugyanúgy feloldódik.
2. **Családnév elöl (FIFA)** — kelet-ázsiai névnél (koreai, kínai) a
   családnév áll elöl: `Kim Jong-Hyeok`, `Ma Ning`, `Ai Kun`. A családnevet a
   két alak közös tokenjeiből vettük; ha nem egyértelmű, a csoport HOLD.
3. **Teljes alak** — ha az egyik alak a másik bővítése (második vezetéknév,
   patronimikon), a teljes alak a kanonikus (`Cristian Campo Hernández`,
   `Svend Funder-Kristensen`). Kivétel a G01: a hosszú alak ismételt
   forrás-konkatenáció (`Ahmed Eisa Mohamed Ahmed Eisa Darwish`), ezért ott a
   rövid alak a kanonikus.
4. **Kézi javítás** — G22: a forrás `Park  Jeong-Ho` (dupla szóköz). A
   kanonikus név `Park Jeong-Ho`; a szóköz javítása külön, auditált átnevezés
   (lásd 5. pont D lépés).

## 3. Eredmény: 47 csoport kanonikus alakkal

| Csoport | Kanonikus | Variáns(ok) |
|---|---|---|
| G01 | Ahmed Eisa Mohamed | Ahmed Eisa Mohamed Ahmed Eisa Darwish |
| G02 | Ahn Jae-Hoon | Jae-Hoon Ahn |
| G03 | Ai Kun | Kun Ai |
| G04 | Andrei Moroiţă | Andrei Moroita |
| G05 | Carlos Andrés Gariano | Andrés Carlos Gariano |
| G06 | Park Byung-Jin | Byung-Jin Park |
| G07 | Choi Gwang-Ho | Gwang-Ho Choi |
| G08 | Choi Gyu-Hyun | Gyu-Hyun Choi |
| G09 | Cristian Campo Hernández | Cristian Campo |
| G10 | Shan Dan'ao | Dan'ao Shan |
| G11 | Daniel Lovětínský | Daniel Lovetinsky |
| G12 | Wang Di | Di Wang |
| G13 | Diego Flores Seguel | Diego Flores |
| G14 | Lee Dong-Jun | Dong-Jun Lee |
| G15 | Edgars Maļcevs | Edgars Malcevs |
| G16 | Frida Mia Klarlund Nielsen | Frida Mia Klarlund |
| G17 | Gao Peng | Peng Gao |
| G18 | George Găman | George Gaman |
| G19 | He Kai | Kai He |
| G20 | He Xin | Xin He |
| G21 | Horațiu Feșnic | Horatiu Fesnic |
| G22 | Park Jeong-Ho | Park  Jeong-Ho, Jeong-Ho Park |
| G23 | Jin Jingyuan | Jingyuan Jin |
| G24 | Park Jin-Ho | Jin-Ho Park |
| G25 | Kim Jong-Hyeok | Jong-Hyeok Kim |
| G26 | José Luis Alba Dorado | José Luis Alba |
| G27 | Juan Gabriel Calderón Perez | Juan Gabriel Calderón |
| G28 | Kim Woo-Sung | Woo-Sung Kim |
| G29 | Kim Yong-Woo | Yong-Woo Kim |
| G30 | Ko Min-Gook | Min-Gook Ko |
| G31 | Liang Songshang | Songshang Liang |
| G32 | Ma Ning | Ning Ma |
| G33 | Matej Choreň | Matej Choren |
| G34 | Matěj Kubečka | Matej Kubecka |
| G35 | Meng Xiangkun | Xiangkun Meng |
| G36 | Song Min-Seok | Min-Seok Song |
| G37 | Mischa Huru Kellerhals | Mischa Huru |
| G38 | Mu Yuchen | Yuchen Mu |
| G39 | Rareș George Vidican | Rares George Vidican |
| G40 | Rasa Grigonė | Rasa Grigone |
| G41 | Ren Tong | Tong Ren |
| G42 | Seol Tae-Hwan | Tae-Hwan Seol |
| G43 | Shūhei Ishimaru | Shuhei Ishimaru |
| G44 | Sultan Mohamed Saleh Yousif Alhammadi | Sultan Mohamed Saleh, Sultan Mohamed Yousif, Sultan Mohamed, Sultan Mohammed |
| G45 | Svend Funder-Kristensen | Svend Funder |
| G46 | Vitālijs Spasjoņņikovs | Vitalijs Spasjonnikovs |
| G47 | Vojtěch Opočenský | Vojtech Opocensky |

Gépileg olvasható lista (review-id-vel): 
`scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv` — 96 sor, oszlopok
`group_id, canonical_name, variant_name, role, rule, review_queue_id`.
Szerepek: **47 canonical, 49 variant, 0 hold** (96 sor).

## 4. A volt HOLD-csoportok döntése (2026-12-13, webes ellenőrzés)

### G05 — Carlos Andrés Gariano: egy személy

Argentin játékvezető. A teljes név **Carlos Andrés Gariano** (San Carlos de
Bariloche, 1985; FIFA-játékvezető 2025 óta). Az AFA és a Liga Profesional a
meccseken **Andrés Gariano** alakot használja, azaz a két keresztnév közül csak
a másodikat. Ezért nincs két személy: a `Carlos Andrés Gariano` a teljes alak,
a `Andrés Carlos Gariano` ugyanaz fordított szórenddel.

- Kanonikus: **Carlos Andrés Gariano**
- Variáns: Andrés Carlos Gariano
- Források: [Wikipedia (es)](https://es.wikipedia.org/wiki/Andr%C3%A9s_Gariano),
  [Transfermarkt](https://www.transfermarkt.com/andres-gariano/profil/schiedsrichter/37729),
  [AFA-designáció](https://www.afa.com.ar/es/posts/programacion-y-arbitros-de-la-fecha-13-de-la-liga-profesional-y-de-las-categorias-de-ascenso),
  [Liga Profesional](https://www.ligaprofesional.ar/notas/arbitraje/2026/10/06/autoridades-de-la-fecha-12-7)

### G44 — Sultan Mohamed Saleh Yousif Alhammadi: egy személy

Egyetlen emiratí játékvezető. A FIFA hivatalos játékvezetői listája egyetlen
ilyen nevet tartalmaz: **ALHAMMADI Sultan Mohamed Saleh Yousif Alhammadi**
(nemzetközi 2021 óta). Az AFC és a Transfermarkt ugyanezt a teljes nevet
használja; az UAE Pro League hivatalos küldése **Sultan Mohamed Saleh** alakot
ír, a fotmob-profilok pedig kétfelé vágják (`…Saleh` és `…Yousif`), de a két
profil ugyanannak a személynek a rövidítése (a teljes név mindkét tokent
tartalmazza). A `Sultan Mohamed` és a `Sultan Mohammed` ugyanennek a rövid,
illetve elírt alakja.

- Kanonikus: **Sultan Mohamed Saleh Yousif Alhammadi**
- Variánsok: Sultan Mohamed Saleh, Sultan Mohamed Yousif, Sultan Mohamed, Sultan Mohammed
- Források: [FIFA nemzetközi lista 2023 (PDF)](https://cloudfront.bernews.com/wp-content/uploads/2023/01/2023-FIFA-Refereeing-International-Lists.pdf),
  [FIFA szövetségi oldal](https://inside.fifa.com/ar/associations/UAE/referees),
  [AFC Kupadöntő küldése](https://www.the-afc.com/en/club/afc_cup/news/match_officials_confirmed_for_afc_cup_20232024_final.html),
  [Transfermarkt](https://www.transfermarkt.com/sultan-mohamed-yousif/profil/schiedsrichter/20833),
  [UAE Pro League küldés](https://www.uaeproleague.ae/en/fixtures/327b991c-7625-11f1-b32b-0289588efdb9),
  [scores24 teljes név](https://scores24.live/en/soccer/r-sultan-mohamed-saleh-yousif-alhammadi)

### Mi történt adatban (mérés, 2026-12-13)

A 96 TSV-név review-sora **mind `approved`** (a bootstrap approve-create-all
futott), és mind a hat érintett névhez **külön referee entitás** tartozik:

| Név | Entitás |
|---|---|
| Andrés Carlos Gariano | `01a26999-9189-7011-b555-a893c07b19a2` |
| Carlos Andrés Gariano | `01a26999-9188-764d-aaf0-90855bffad64` |
| Sultan Mohamed | `01a26999-9136-70b0-b44b-95aa545f01d8` |
| Sultan Mohamed Saleh | `01a26999-9134-7797-a0d5-f986a9321d32` |
| Sultan Mohamed Yousif | `01a26999-9133-724e-8fdf-066fcc68a5ad` |
| Sultan Mohammed | `01a26999-9132-7431-a000-0430318e5f45` |

Ezért a döntés végrehajtása **nem** approve-create, hanem **entitás-merge**:
G05-nél a `…9188` marad, a `…9189` olvad bele; G44-nél a `…9134` marad
(átnevezve a teljes alakra), a `…9133`, `…9136`, `…9132` olvad bele. A merge
módja a projekt szabályai szerint archívummal és audittal járó külön szelet;
ez a dokumentum csak a döntést rögzíti. Adat nem változott.

## 5. Végrehajtási lépések (`--apply` esetén)

Csoportonként, a `role=canonical` sorból indulva:

- **A) Entitás:** `footballctl identity approve-create <review_id> --note
  referee-canonical-2026-12-12`. Ez egy tranzakcióban: `core.entity`
  (`kind='referee'`), reviewed alias a kanonikus névre, `source_entity_ref`,
  review-döntés, `ops.audit_event` (`identity_approve_create`).
- **B) Variánsok:** `footballctl identity approve <review_id> --entity <új id>
  --note referee-canonical-2026-12-12`. Ez: kézi `source_entity_ref` a
  variáns forrás-rekordjára, review-döntés, `ops.audit_event`
  (`identity_approve`).
- **C) Variáns-alias:** a B lépés **nem** ír `identity.alias` sort (a
  `review.rs` `approve` ága csak refet és döntést ír). Ezért a script külön,
  auditált INSERT-et tesz: `identity.alias` (`status='reviewed'`,
  `method='manual_review'`, `lang='und'`) + `ops.audit_event`
  (`referee_canonical_alias`). Enélkül egy későbbi ingest ugyanarra a
  névre újra review-sort nyitna.
- **D) Átnevezés (csak G22):** a kanonikus entitás neve `Park Jeong-Ho`
  (a forrás neve dupla szóközös). `UPDATE core.entity SET canonical_name` +
  a nyers alak aliasa + `ops.audit_event` (`referee_canonical_rename`).

Idempotencia: minden lépés csak `status='pending'` review-sort dolgoz fel, az
alias INSERT `ON CONFLICT DO NOTHING`. Ez a lépéssor a **tiszta kiindulásra**
(96 pending) vonatkozik; a mért állapotban (0 pending, mind `approved`) minden
csoport SKIP, és a csoportonkénti egy entitást csak az `identity merge-referee`
(`docs/superpowers/plans/2026-12-15-referee-entity-merge.md`) adja.

## 6. Futtatás

```bash
./scripts/archive/2026-12/run-2026-12-12-referee-canonical.sh            # dry-run (alap)
./scripts/archive/2026-12/run-2026-12-12-referee-canonical.sh --apply     # írás
```

A dry-run megmutatja: hány csoport/variáns érintett, van-e már entitás vagy
alias, van-e országos kontextus (context-ütközés kockázata), és mennyi marad
pending. Írást nem végez.

## 7. Ellenőrzés (mért állapot, 2026-12-15)

`scripts/archive/2026-12/check-2026-12-12-referee-canonical.sql` (read-only, a TSV-t olvassa).
**2026-12-15-i apply: a 45 nem-HOLD csoport entitás-merge (`identity
merge-referee --apply`) megtörtént; a G05 és a G44 nincs merge-elve.**
A script a mért állapotot várja:

| Mutató | 2026-12-15 apply előtt | 2026-12-15 apply után (mért) |
|---|---|---|
| Pending a 96 névből | 0 | **0** |
| Review-sor `approved` | 96 | **96** |
| Aktív referee entitás a 96 névre (foldolt) | 96 (névenként 1) | **51** (45 túlélő + G05 2 + G44 4) |
| Alias a 96 névre (foldolt) | 96 (entitásonként 1) | **96** (51 entitáson) |
| Csoport entitásszámmal | 46 × 2, G44 × 4 | **G05 × 2, G44 × 4** (a többi 45: 1) |
| Fold-ütközés a kanonikus entitások között | 0 | **0** |
| Audit `referee_merge` (note `referee-canonical-2026-12-12 *`) | 0 | **45** |
| Archívum (`ops.entity_merge_archive`, kind referee) | 0 | **45** |

**A csoportonkénti egy entitás csak entitás-merge-dzsel érhető el.** A
`run-2026-12-12-referee-canonical.sh` a mért állapotban minden csoportra
„SKIP: review már approved” eredményt ad; az entitás-merge az
`identity merge-referee` paranccsal (alapból dry-run, archívum + audit,
visszaállítás a `scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql`
scripttel) megy. A G05 és a G44 merge-e nyitott
(`docs/superpowers/plans/2026-12-15-referee-entity-merge.md`).

Történelmi elvárás (a tiszta, 96 pending-es kiindulásra; a bootstrap óta nem
érvényes): 0 pending, 47 entitás, 96 alias, csoportonként 1 entitás, 47
`identity_approve_create`, 49 `identity_approve`, 2 `referee_canonical_alias`,
2 `referee_canonical_rename`.

## 8. Visszaállítás

`scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-rollback.sql` (csak
jóváhagyással, mert törléssel jár):

1. ellenőrzi, hogy a létrehozott entitásokra nincs-e meccs-hivatkozás
   (`core.match.referee_entity_id`, `fact.match_official`) — ha van, **megáll**;
2. a review-sorokat visszaállítja `pending`-re (a `decided_by` = batch-note
   alapján);
3. törli a batch `source_entity_ref` sorait;
4. törli a batch alias sorait;
5. törli az új `core.entity` sorokat (a mért állapotban 96 entitás; a
   csoport-merge-elt entitások visszaállítása külön út: a
   `scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql` az archívumból).
6. `ops.audit_event` (`referee_canonical_rollback`) sorral zárja a láncot.

A `core.match.referee_entity_id` és a `fact.match_official` érintetlen: ezekre
a nevekre eddig nem mutatott entitás.

## 9. Kockázatok

- **Ország-kontextus:** ha egy review-sor `context`-jában országkód van, az
  `approve` `ContextConflict`-tal elbukhat. A dry-run ezt kiméri; a 96 sorból
  várhatóan 0 ilyen.
- **Névforma:** a „családnév elöl” szabály emberi konvenció, nem forrásadat.
  Ha a későbbi forrás ettől eltérően írja a nevet, az alias miatt akkor is
  feloldódik; a megjelenített név továbbra is a forrásból jön.
- **G13 `Diego Flores`:** a triázs „nem játékvezető” listáján is szerepel
  (játékosnév-egyezés). A csoport kanonikus alakja `Diego Flores Seguel`; a
  játékvezető voltát ez a terv nem bizonyítja, csak a név-alakot rendezi.
- A 2 711 további pending referee review-t ez a szelet nem érinti.

## 10. Nem ellenőrzött

- Az `--apply` a tiszta (96 pending-es) kiindulásra nem futott le; a 45
  létrehozás, a 45 approve és a 46 alias valós viselkedése (idő, hibák,
  `ContextConflict`) ismeretlen. A mért állapotban az `--apply` minden
  csoportra SKIP (a sorok már approved-ak).
- A bootstrap `approve-create-all` 96 referee entitást és 96 aliast hozott
  létre (0 pending). A csoportonkénti egy entitás entitás-merge-dzsel érhető
  el; ennek útja (`identity merge-referee`) és a G05 dry-run kész
  (`docs/superpowers/plans/2026-12-15-referee-entity-merge.md`), de éles
  merge a dev DB-n nem futott.
- A `footballctl identity approve` referee-kindnál nem futott le eddig ebben a
  szeletben; a `ContextConflict`-ág csak kódolvasás alapján került a tervbe.
- A G05 és G44 webes ellenőrzése megtörtént (4. pont), de a két csoport
  entitás-merge-je nem futott le; annak ideje, hibái és archívuma ismeretlen.

## 11. Következő döntési pont

1. Elfogadod a 47 kanonikus alakot (3. pont)?
2. Mehet-e a csoportok entitás-merge-dzsel (`identity merge-referee`,
   alapból dry-run, archívum + audit) a mért állapot (96 entitás) után?
   Először a G05 csoport (lásd `docs/superpowers/plans/2026-12-15-referee-entity-merge.md`).
3. A kanonizáló script (`run-2026-12-12-referee-canonical.sh`) a mért
   állapotban minden csoportra SKIP; csak a tiszta (96 pending) kiindulásra
   való, ezért a csoport-egy entitást nem éri el.
