# Verseny-névkonszolidáció és maradék alias-ütközések (2026-12-15)

## Kiinduló állapot

Az S7 után a competition.id nélküli, név-alapú forrásokból még 2 643
meccs-enkénti név-változati ütközés maradt (ops.audit_20261215_nullid_comp_mismatch_v2).
Ezek nagy része csoport-/fázis-verseny volt (Liga 3 csoportok, EFL Trophy
csoportok, UEFA/CONCACAF Nations League csoportok, U21/U19/U17 selejtezők,
argentin Federal A fázisok, orosz kupa csoportok, spanyol Segunda Federación
csoport-névváltozatok stb.), kisebb része névvariáns szellem-verseny vagy
valóban más versenyszintbe sorolt meccs.

## Változások

Ez a szelet csak auditált adatrendezést végez, kódváltozás nélkül.

### Verseny-merge-ek (ops.audit_20261215_competition_merge_plan2/3/4)

Összesen 227 további verseny-entitás merge (mindegyik ops.entity_merge_archive
backuppal és ops.audit_event competition_merge eseménnyel):

- **plan2 (138 merge):** csoport-/fázisversenyek konszolidálása a fő verseny
  alá: National 1 csoportok, Primera A Clausura, Liga de Expansión MX fázisok,
  Primera División CR Apertura, Besta deildin rájátszás, Veikkausliiga és
  Ykkonen fázisok, Division Profesional Clausura, Copa do Brasil 8th Finals,
  Liga 3 csoportok/zónák, orosz kupa csoportok, EFL Trophy csoportok,
  UEFA Nations League és CONCACAF Nations League csoportok,
  Torneo Federal A fázisok, K League 1 fázisok, Liga AUF fázisok,
  Liga Profesional fázisok, Premier League LY csoportok, AFC elit ágak,
  UEFA Youth League fázisok, CAF Champions League csoportok,
  SAFF Championship fázisok, valamint névvariánsok: WSL → FA Women's
  Super League, Serie A Femminile → Serie A Women, Schweizer Pokal/Svenska
  Cupen/Emperor Cup/KNVB Beker/Copa Chile/Croatian Cup/FA Cup PL/Cup NO,
  Premiership → PSL, Qatar Stars League → Stars League, Superleague → Superliga
  (XK), Szuperliga → Superliga (AL), WWIN Liga BiH → Premijer Liga,
  UAE Pro League → Pro League, ASEAN Champ → ASEAN Championship,
  NWSL Playoff → NWSL, Segunda Division RFEF Group 1/2 → Segunda Federacion
  Group 1/2.
- **plan3 (58 merge):** ugyanezen elv folytatása: AFC U17/AFC U19/CAF/afrikai
  versenyek nem kerültek a UEFA selejtezők alá (hibás minta kiszűrve), a
  valódi UEFA U21/U19/U17 selejtező csoportok viszont igen; továbbá
  Conference League/CAF BL/AFC elit selejtezők a fő verseny alá, AFC Champions
  League Two csoportok/fázisok, Gulf Cup csoportok, ecuadori Serie A fázisok,
  NM Cupen/Cup NO, Northern/Southern Premier névvariánsok, Primera B
  Metropolitana, J.League Cup/League Cup, Prva NL/First NL, National League
  NZ Championship, Friendly International → Friendlies, Eu U17, K League 1,
  Afrikai Nemzetek Kupája lokalizált üres duplikátum, valamint néhány
  országjavítás utáni merge (KNVB Beker XX→NL, Coupe de France XX→FR,
  Paraguayan Primera XX→PY).
- **plan4 (31 merge):** Colombian Primera A → Primera A, Primera Divisió →
  1a Divisió (AD), Cypriot First Division → 1st Division (CY), Bolivian Liga
  Profesional → Primera División, Malta Premier záró csoport, I.League Cup →
  League Cup Indonesia, Isthmian League Premier Division → Isthmian Premier
  Division, German Cup → DFB Pokal, Copa Chile - Play Off → Copa Chile,
  Women's Elitettan → Elitettan, Men's U-21 Friendly → Friendlies U21,
  Liga Nacional: Apertura Play-off → Apertura, Orosz Kupa - Csoportkör → Cup,
  CAF Confed Cup fázisok → CAF Confederation Cup, Australian Championship
  csoportok/rájátszás → Australian Championship, League A: Quarter Finals →
  CONCACAF Nations League, Qualification Round 1: Group A7 → UEFA U17
  Championship Women Qualification, Cymru Premier duplikátum országjavítás után.

### Meccs-áthelyezések (ops.audit_20261215_comp_move_plan3/plan4)

- **193 meccs** 12 egyértelműen eltérő versenybe: Primeira Liga →
  Campeonato de Portugal Prio (31), La Liga/Copa del Rey → Primera Federación
  (9), First League → Second League B (RU, 26), Thai League 1 → Thai League 4
  (17), Chinese Super League → Chinese Football League 2 (5), Indian Super
  League → I-League 2 (6), NCAAM Soccer → NCAAW Soccer (64), FA Cup →
  Scottish Cup (18), FA Trophy → Northern Premier League és Isthmian League
  Premier Division (6+6), Persha Liga → Druha Liga (2), Super League GR →
  Super League 2 (3). Archív: ops.audit_20261215_comp_move_plan3_archive.
- **5 meccs** további célmozgatás: Friendlies → Friendlies U21 (4),
  Second League → First Professional League BG (1). Archív:
  ops.audit_20261215_comp_move_archive_plan4.

## Ellenőrzés

- A név-alapú név-változati ütközések száma 2 643 → **99**
  (ops.audit_20261215_nullid_comp_mismatch_v4).
- A maradék 99 túlnyomó része nem adathiba, hanem forrás-oldali eltérő
  szemantika vagy szándékosan külön verseny: Segunda División UY → LaLiga 2
  (24, ország-hibás forrásnév), Primera B CL → LaLiga 2 (11), Primera
  Federación → RFEF Group 1/2 (40, spanyol alsóbb osztály csoport-név-
  konszolidáció nyitott), World Cup U17 → Group I/J/K/L (7, generikus
  csoportnevek üres versenyekkel), Liga MX Femenil → Apertura (3),
  Première Ligue női → Ligue 1 (2, nemi eltérés), J2 League → J2/J3 (2),
  CONCACAF Play-In (2), valamint néhány egyedi forrás-hiba.
- Globális duplicates-resolve dry-run: **0** placeholder duplikátum.
- A 2026/27-es nagy ligák meccs-/csapatszámai változatlanok és rendben
  vannak (La Liga 380/20, Premier League 380/20, Primeira Liga 306/18,
  Ligue 1 306/18, Bundesliga 306/18, Eredivisie 306/18, Championship 552/24,
  League Two 552/24, Serie A 380/20, Serie B 380/20, Austrian Bundesliga 95/12;
  League One 542/24 és LaLiga 2 437/22 továbbra is forrásadathiányos).
- Kódváltozás nem történt; Swift/UI tesztek nem érintettek, a futó daemon
  változatlan (sha256 99761b692f7940b2).

## Visszaállítás

- A plan2/plan3/plan4 merge-ek az ops.entity_merge_archive és az
  ops.audit_20261215_competition_merge_plan2/3/4 táblák, valamint a
  competition_merge audit események alapján visszafordíthatók (áldozat
  entitások, szezonok, aliasok, refek, meccs-azonosítók az archív payloadban).
- Az országjavítások: ops.audit_20261215_competition_country_fix2/3.
- A meccsmozgatások: ops.audit_20261215_comp_move_plan3_archive és
  ops.audit_20261215_comp_move_archive_plan4 (old_*/new_* id-k).

## Ismert maradékok

- Spanyol Primera Federación / Segunda Federación alsóbb osztályokban a
  csoport- és főverseny-szintek, valamint a 2026/27-es csapatkör még
  részben szét vannak osztva (40 név-ütközés, 53 csapat a fő versenyben).
- World Cup U17 generikus Group I/J/K/L üres versenysorok (7 meccs), valamint
  néhány forrás-hibás egyedi páros (pl. Cup RU → Second League B, USL →
  NCAAM, Europa League → Scottish Premiership) szándékosan nem lettek
  átmozgatva.
- LaLiga 2 Celta Fortuna (~25 meccs) és League One (10 meccs) fixture-
  adathiány; a logóimport idempotenciája továbbra is nyitott.
