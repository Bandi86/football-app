# További célzott tisztítás 2026-12-15 (S12)

## Változások

- **Tottenham női duplikátum merge:** a téves, 0 meccses „Tottenham” női
  csapat-entitás beolvadt a valódi Tottenham Hotspur (női) entitásba
  (via-alias bizonyítékkal); a tipplap forrás-ref és alias a valódi női
  csapathoz került. A férfi Tottenham Hotspur aliases „Tottenham” névvel
  kontextus szerint oldódik fel.
- **World Cup U17 csoport-szellemversenyek:** Group I/J/K/L (0 meccses,
  generikus üres versenyek) beolvasztva a World Cup U17 fő versenybe.
  Közben kiderült, hogy a Group I/K/L 2026/27 szezonjaiban 18 meccs még a
  csoport-szezonra hivatkozott, miközben a versenyük már a World Cup U17
  volt; ezeket átmozgattuk a fő 2026/27 szezonra
  (ops.audit_20261215_worldcup_season_fix), majd a versenyek merge-elhetők
  lettek.
- **CONCACAF Play-In:** üres szellem-verseny beolvasztva a
  Women's World Cup Qualification CONCACAF fő selejtező alá.
- **National League GB-SCT → GB-ENG:** a Barrow–Forest Green postponed
  angol National League meccs átmozgatva a skót azonos nevű verseny alól az
  angol National League 2026/27 szezonjába
  (ops.audit_20261215_comp_move_archive_extra2).

## Ellenőrzés

- Név-alapú, competition.id nélküli ütközések: 99 → **49**
  (ops.audit_20261215_nullid_comp_mismatch_v5).
- A maradék 49 nagy része szándékosan nem mozgatott, mert forrás-oldali
  eltérő szemantika vagy nemi eltérés: Segunda División UY → LaLiga 2 (24),
  Primera B CL → LaLiga 2 (11), Première Ligue női → Ligue 1 (2),
  Frauen-Bundesliga → Bundesliga (1), Liga F → La Liga (1), valamint
  egyedi forrás-hibák (Cup RU → Second League B, Europa League → Scottish
  Premiership, USL Championship → NCAAM, Primera A → Cup, Allsvenskan →
  Swedish Pro/Rel, J2 League → J2/J3, Liga MX Femenil → Apertura).
- Globális duplicates-resolve dry-run: 0 placeholder duplikátum.
- Kódváltozás nem történt; a futó daemon és a korábbi zöld ellenőrzés
  változatlan.

## Visszaállítás

- Tottenham merge és verseny-merge-ek: ops.entity_merge_archive payload +
  team_merge/competition_merge audit események.
- World Cup szezonjavítás: ops.audit_20261215_worldcup_season_fix
  (old_season_id/new_season_id).
- National League meccsmozgatás: ops.audit_20261215_comp_move_archive_extra2.
