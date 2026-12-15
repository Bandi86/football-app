# Rossz team-refek javítási terve (2026-12-10)

Állapot: **terv, nem futott**. Adat nem változott. Minden szám a mai dev DB
(`football_v2_dev`) méréséből jön; a lekérdezések a terv végén olvashatók.

## 1. Probléma

Az aktív team-refek egy része markeres forrásnévre (U-korosztály, női) **senior
vagy férfi entitásra** mutat. Két külön hiba:

- **Téves hivatkozás (647 sor, 84 entitás, mind `soccerway`)**: az entitás neve
  nem tartalmaz jelölőt, tehát valódi senior/férfi csapat. A forrás rekordja
  ifjúsági vagy női csapatot ír le.
- **Metaadat-hiba (251 sor, 234 entitás, főleg `research`)**: az entitás neve
  tartalmazza a jelölőt (`Poland U19`, `… (W)`), de a `core.team` sora
  `age_group='senior'` / `gender='male'`. A hivatkozás helyes, a metaadat rossz.

Összes vizsgált sor: **898**. A ref nem tárol nevet, ezért a nevet a
`identity.review_queue` sora adja. Egy forrás-esemény két csapatot is tartalmaz,
ezért a sor a fixture másik oldalának nevét is mutathatja: a besorolás
konzervatív, a jelöltet a név és az ország együtt adja.

## 2. Hatókör és szabályok

- Csak `status='active'` team-refek; más entitás-kind nem érintett.
- Automatikus lépés csak **determinisztikus** jelöltnél: a forrásnév foldolt
  alakja pontosan egy entitás nevével egyezik, és a marker (U-szám / női)
  egyezik. Máskor kézi lista.
- Minden írás egy tranzakció, `ops.audit_event` sorral, és **idempotens**: a
  script újrafuttatva kihagyja a már javított sorokat.
- Új entitást a terv **nem** hoz létre automatikusan. Ha nincs jelölt, a sor
  kézi listára kerül (létrehozás vagy lezárás döntéssel).

## 3. Dry-run besorolás (mért)

| Osztály | Ref-sor | Név | Művelet | Automatikus? |
|---|---|---|---|---|
| **A** – 1 jelölt, ország rendben | 285 | 84 | relink a markeres entitásra | igen |
| **B** – 1 jelölt, a *mostani* cél országa más | 229 | 70 | relink (218 sornál a forrás kontextusa = jelölt országa) | igen |
| **C** – több jelölt | 10 | 3 | kézi: melyik entitás | nem |
| **D** – magyar név, senior alias + markerszám alapján 1 cél | 79 | 61 | relink (pl. `Dánia U17` → `Denmark U17`) | igen |
| **E** – magyar név, több cél | 11 | 9 | kézi | nem |
| **F** – magyar név, nincs senior alias / nincs cél | 33 | 27 | előbb HU ország-alias, utána relink; ha nincs entitás: lezárás | nem |
| **G** – metaadat-hiba | 251 | 234 | `age_group`/`gender`/`branch` javítás a névből | igen |

Ellenőrzés: 285 + 229 + 10 + 79 + 11 + 33 = **647** téves hivatkozás;
G külön **251** sor. Az összes érintett sor forrása: `soccerway` 647,
`research` 249, `openfoot` 1, `v1-import` 1.

### Besorolás szabálya (röviden)

1. Markeres forrásnév: `U\d{2}` vagy `W`/`Women`/`női` token.
2. Jelölt entitás: `fold_name(canonical_name) = fold_name(forrásnév)`, marker
   egyezik (`age_group='youth'` U-nál, `gender='female'` nőinél), nincs merge.
3. Pontosan 1 jelölt → A/B/D; 0 vagy több → C/E/F.
4. D-nél a magyar nevet előbb a meglévő reviewed alias fordítja angolra
   (`Szerbia` → `Serbia`), majd a marker számából lesz a cél (`Serbia U17`).

## 4. Végrehajtási lépések

### 4.1. Relink (A, B, D): 285 + 229 + 79 = 593 sor

- Egy tranzakcióban, soronként:
  `UPDATE identity.source_entity_ref SET entity_id = <új> WHERE id = <ref> AND status='active' AND entity_id <> <új>`.
- Audit: `identity_ref_relink`, `subject_kind='source_entity_ref'`, detail:
  `old_entity_id`, `new_entity_id`, `source_code`, `source_entity_id`,
  `source_name`, `batch='team-ref-repair-2026-12-10'`, `reason`.
- Idempotencia: a WHERE feltétel miatt a második futás 0 sort ír; a script a
  végén kiírja, hány sor maradt.
- Őr: ha a jelenlegi entitás neve már tartalmazza a markert, a sor kimarad.

### 4.2. Kézi listák (C, E, F): 10 + 11 + 33 = 54 sor

- CSV: `class, source_code, source_entity_id, source_name, current_entity,
  current_cc, candidates, javaslat`.
- F-nél két aleset:
  - van senior entitás, csak a magyar ország-alias hiányzik (pl. `Ausztria`,
    `Csehország`, `Bosznia-Hercegovina`, `Egyesült Arab Emírségek`) → alias
    felvétele után relink indulhat;
  - nincs markeres entitás → vagy `approve-create` (név + ország + marker
    kontextussal), vagy a ref lezárása.
- Lezárás: `status='rejected'` + audit `identity_ref_close` (ok: nincs helyes
  cél; a forrás rekord nem hoz létre több meccset).

### 4.3. Metaadat-javítás (G): 251 sor / 234 entitás

- `core.team`: `age_group`, `gender`, `branch` a névből (`U19` → youth/youth,
  `(W)`/`W`/`Women`/`női` → female/women), csak ahol eltér.
- Audit: `identity_team_meta_fix`, detail: régi és új értékek, bizonyíték a név.
- Idempotens: a WHERE csak az eltérő sorokat érinti.

### 4.4. Ellenőrzés

```sql
-- 1) maradt-e markeres név senior entitáson
select count(*) from <besorolás nézet>;              -- várt: 0 (A,B,D után)
-- 2) új alias/ref nem mutat-e összevont entitásra
select count(*) from identity.source_entity_ref r
  join core.entity e on e.id=r.entity_id
 where r.status='active' and e.merged_into_id is not null;   -- várt: 0
-- 3) audit darabszám = írt sorok száma
select action, count(*) from ops.audit_event
 where detail->>'batch'='team-ref-repair-2026-12-10' group by 1;
```

## 5. Visszaállítás

- Relink: az `identity_ref_relink` audit `old_entity_id`-jából soronként
  visszaírás, új audit mellett. A batch-jelölés miatt egy lekérdezéssel
  listázható.
- Lezárás: `status='active'` visszaállítás ugyanazzal a batch-jelöléssel.
- Metaadat: az `identity_team_meta_fix` audit régi értékeiből.
- Alias: `DELETE FROM identity.alias WHERE reviewed_by=…` (lásd a 2026-12-10-i
  alias backfill bejegyzést).

## 6. Kockázatok

- **A ref nem tartalmaz nevet.** A hiba a review-sorból származik; ha egy
  forrás-esemény két csapatot tartalmaz, a sor a másik oldal nevét mutatja.
  Ezért minden automatikus lépésnél a jelölt neve és országa is egyezik.
- **A relink megváltoztatja a jövőbeli ingest célját** arra a forrás-rekordra.
  A meglévő meccsek csapata nem változik (a match a team-id-t tárolja).
- **Új entitás létrehozása** duplikátumot adhat, ha a név másik írásmód. Ezért
  a terv új entitást nem hoz létre, csak kézi döntéssel.
- **B osztály** 11 sora ország-kontextus nélkül van; ezeket a script a kézi
  listára teszi, nem relinkel.

## 7. Nyitott kérdések

1. Az F osztály 27 neve: új entitás vagy lezárás? (Előbb a hiányzó magyar
   ország-aliasok felvétele.)
2. A C/E osztály 21 sora: melyik entitás a helyes?
3. A relink és a metaadat-javítás egy szeletben fusson, vagy külön?

## 8. Besorolás lekérdezése (olvasás)

```sql
-- 1) markeres forrásnév olyan aktív team-refen, ahol az entitás senior/férfi
select q.source_id, q.source_entity_id, q.proposed_name, r.entity_id,
       e.canonical_name, t.age_group, t.gender
  from identity.review_queue q
  join identity.source_entity_ref r
    on r.source_id=q.source_id and r.entity_kind='team'
   and r.source_entity_id=q.source_entity_id and r.status='active'
  join core.entity e on e.id=r.entity_id and e.kind='team'
  join core.team t on t.id=e.id
 where q.entity_kind='team'
   and ((q.proposed_name ~* 'u[-\s]?[0-9]{2}' and t.age_group='senior')
     or (q.proposed_name ~* '(^|\s|\()(w|women|n[oő]i)(\s|\)|$)' and t.gender='male'));

-- 2) jelölt (pontos név + marker)
select r.id as ref_id, r.entity_id as old_entity, e2.id as new_entity
  from identity.review_queue q
  join identity.source_entity_ref r
    on r.source_id=q.source_id and r.entity_kind='team'
   and r.source_entity_id=q.source_entity_id and r.status='active'
  join core.entity e2 on e2.kind='team' and e2.merged_into_id is null
   and identity.fold_name(e2.canonical_name) = identity.fold_name(q.proposed_name)
  join core.team t2 on t2.id=e2.id
 where q.entity_kind='team'
   and ( (q.proposed_name ~* 'u[-\s]?[0-9]{2}' and t2.age_group='youth')
      or (q.proposed_name ~* '(^|\s|\()(w|women|n[oő]i)(\s|\)|$)' and t2.gender='female') )
   and e2.id <> r.entity_id;
```

A teljes, 898 soros bontás futó példánya a mai munkamenetben készült; a
szkript ebből a két lekérdezésből és a HU-alias fordításból áll össze.

## 9. Nem ellenőrzött

- Valódi ingest újrafuttatás nem történt; a besorolás review-sorokon alapul.
- A 647 sor felső becslés: a fixture másik oldalának neve is bekerülhet.
- Az új CLI/script még nem készült el; ez a dokumentum csak a terv.

## 10. Klaszter-terv a „más csapatra mutató" párokra (2026-12-10)

### 10.1 Mérés (friss, ugyanaznap)

| Mutató | Érték |
|---|---|
| Rossz (marker-ütköző) team-ref | **647** sor |
| Érintett senior célentitás | 84 (nemzeti csapatok) |
| Külön forrásnév | 234 |
| Ifjúsági jelölő → senior cél | 645 sor, **130 klaszter** |
| Klaszterméret | 1–5 sor, átlag 5,0 a top klasztereknél |
| Egyetlen youth jelölt a klaszterre | **127 klaszter** |
| Két youth jelölt (egyértelműsíteni kell) | **3 klaszter** |
| „Női" hamazpozitív | 2 (`Hà Nội FC`, `Công An Hà Nội` — a `n[oő]i` minta) |

A klaszterek laposak: nincs nagy klaszter, a legnagyobb 5 soros. Ezért a
javítást **ország × korosztály** klaszterenként kell futtatni, egy batch-ben.

### 10.2 Legnagyobb klaszterek (mind 5 soros)

| Klaszter | Cél (youth) | Cél id |
|---|---|---|
| Andorra U17 | Andorra U17 | `01a1e8a9-88c2-7709-bd84-c23a2d467413` |
| Austria U19 | Austria U19 | `01a1e8a9-88d1-755a-8601-a313051809c7` |
| Azerbaijan U17 | Azerbaijan U17 | `01a1e8a9-88b5-715e-90f4-dc3c4470cd97` |
| Azerbaijan U19 | Azerbaijan U19 | `01a1e8a9-88e0-76e2-8e9a-59a674cb9e30` |
| Bahrain U17 | Bahrain U17 | `01a1e8a9-88ed-77f4-baa7-8218bad23362` |
| Botswana U23 | Botswana U23 | `01a1e8a9-88fe-7743-8bc5-934885d93a7a` |
| Brunei U17 | Brunei U17 | `01a1e8a9-88f3-7177-9893-92fd26d29b57` |
| Bulgaria U17 | Bulgaria U17 | `01a1e8a9-88ba-750d-be75-245532f1a72b` |

A többi 122 klaszter azonos mintát követ (1–4 sor).

### 10.3 Javítási fázisok

**F1 — ifjúsági relink, egyértelmű klaszterek (127 klaszter, ~630 sor)**

- Cél: a `source_entity_ref.entity_id` átírása a `<Ország> U<kor>` youth
  entitásra.
- Előfeltétel (fail-closed): pontosan **egy** jelölt; `t.age_group='youth'`,
  `e.merged_into_id is null`, ország egyezik, a forrásnév markere U<kor>.
- Audit: `team_ref_relink`, `detail`: `{batch, old_entity_id, new_entity_id,
  cluster, source_entity_id}`.
- Dry-run: klaszterenként a sorok száma és a jelölt id (fenti lekérdezés).
- Visszaállítás: `entity_id = old_entity_id` a `detail`-ból, ugyanazzal a
  batch-jelöléssel; a relink sorok listája így visszakereshető.

**F2 — többjelöltes klaszterek (3 klaszter)**

- Nem relinkelünk. Kilistázni a jelölteket (ország, korosztály, létrehozás
  dátuma, meccsszám) és **döntést kérni**. Ha a jelölt a helyes, ugyanaz a
  relink fut; ha nincs, F3.

**F3 — hiányzó youth entitás**

- Ebben a mérésben nincs ilyen (mind a 130 klaszternek van jelöltje). Ha
  megjelenik: entitás-létrehozás csak külön jóváhagyással, `entity_create`
  audittal, utána relink.

**F4 — a 2 „női" hamazpozitív**

- Nem adatjavítás: a review-besoroló `n[oő]i` mintája a vietnámi `Nội` szót
  találja el. A mintát szóhatárra kell szűkíteni, vagy a besorolást a
  `t.gender` mezőre bízni. Kód-javítás, külön szelet.

### 10.4 Futtatási sorrend és ellenőrzés

1. Dry-run: klaszterenként `count(*)`, jelölt-szám, `jelolt = 1` szűrő.
2. Apply tranzakcióban, `reviewed_by`-hoz hasonló batch-jelöléssel
   (`u-ref-relink-2026-12-10`), klaszterenként külön `detail.cluster`.
3. Ellenőrzés apply után:
   - `select count(*) from <rossz halmaz>` → ifjúsági részben **0** a F1
     klaszterekre;
   - youth entitáson aktív refek száma nőtt a relinkelt sorokkal;
   - `ops.audit_event` `team_ref_relink` sorok száma = relinkelt sorok;
   - nincs ref `merged_into_id`-vel rendelkező entitásra.
4. Idempotencia: ismételt futás `UPDATE 0`.

### 10.5 Kockázatok

- A forrásnév markere hamis lehet (pl. „U19" a klub nevében). Ezért a
  klaszter-jelölő csak **pontos** `<Ország> U<kor>` nevet fogad el, és a
  F2-nél megáll.
- A relink a meccs-hivatkozásokat nem érinti; a `match` refek külön halmaz.
- A 645 sor felső becslés: a fixture másik oldalának neve is bekerülhet; a
  dry-run ezt klaszterenként láthatóvá teszi.

### 10.6 Állapot

Terv kész, **adatváltozás nem történt**. A F1 futtatása külön jóváhagyást
kér, mert 600+ ref-et ír át.

### 10.7 Dry-run eredmény (2026-12-10, read-only)

| Fázis | Klaszter | Ref sor | Érintett youth entitás |
|---|---|---|---|
| F1 — egyjelöltes, relinkelhető | **127** | **630** | 127 |
| F2 — két jelölt (nem relinkelünk) | 3 | 15 | 6 (duplikált youth pár) |

- A teljes ifjúsági halmaz 645 sor; ebből 630 relinkelhető, 15 nem.
- F2 klaszterek: **Faroe Islands U19**, **Lithuania U19**, **Ukraine U19**.
  Mindegyiknél két `U19` entitás van: egy `01a1e8a9-88…` és egy
  `01a20cb7-7d…` id-sor. Ez entitás-duplikátum, nem ref-hiba: előbb a két
  youth entitást kell összevonni (külön döntés), utána relinkelni.
- Ország-eltérés a célnál: 7 klaszter, mind `XX` (hiányzó országkód) az
  egyik oldalon. Nem blokkolja a relinket (a név pontos), de külön kis
  adatpótlás kell: Cameroon U23, Slovakia U17/U19, Slovenia U19 (senior
  oldalon `XX`); Saudi Arabia U23, South Korea U21/U23 (youth oldalon `XX`).

Minta a dry-runból (6 sor):

```text
soccerway | Andorra U17 | Andorra | új: 01a1e8a9-88c2-7709-bd84-c23a2d467413 | régi: 01a1e3ca-1870-748a-a9b8-bcb0cdd6d588
soccerway | Austria U19 | Austria | új: 01a1e8a9-88d1-755a-8601-a313051809c7 | régi: 01a1e88c-19ee-7753-b58e-5eff8569a43d
```

Az F1 javasolt hatóköre (jóváhagyásra):

```sql
-- előfeltétel: pontosan egy youth jelölt klaszterenként
with jelolt as (
  select q.source_id, q.source_entity_id, r.id as ref_id, r.entity_id as old_entity,
         e2.id as new_entity, w.ename, w.kor
    from identity.review_queue q
    join identity.source_entity_ref r
      on r.source_id=q.source_id and r.entity_kind='team'
     and r.source_entity_id=q.source_entity_id and r.status='active'
    join core.entity e on e.id=r.entity_id and e.kind='team'
    join core.team t on t.id=e.id and t.age_group='senior'
    join core.entity e2 on e2.kind='team' and e2.merged_into_id is null
     and e2.canonical_name = e.canonical_name || ' U' || substring(q.proposed_name from '(?i)u[-\s]?([0-9]{2})')
    join core.team t2 on t2.id=e2.id and t2.age_group='youth'
   where q.entity_kind='team'
     and q.proposed_name ~* '(^|\s|\()u[-\s]?[0-9]{2}(\s|\)|$)'
)
select count(*) from jelolt;  -- várható: 630 sor, 127 új entitás
```

Apply (tranzakcióban, 630 sorra): `entity_id = new_entity`, majd
`team_ref_relink` audit sorok `detail`-lal (`batch`, `old_entity_id`,
`new_entity_id`, `source_entity_id`). Visszaállítás: `entity_id = old_entity_id`
a `detail` alapján.
