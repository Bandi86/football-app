# A 12 kétjelöltes team-ref entitás-szintű listája (2026-12-11)

**Státusz: LISTA, adat nem változott.**

Forrás: `docs/superpowers/plans/2026-12-10-ab-relink-dryrun.md` 6. pont (12 ref).
A mérés a mai állapot; a dry-run óta néhány ref már átkerült.

## 1. Módszer

- A forrásnév a ref legfrissebb `stage.observation` sorából jön
  (`entity_kind='team'`, `normalized_payload->>'name'`).
- Jelölt: minden `core.team`, amelynek neve egyezik a forrásnévvel
  (kis/nagybetűtől függetlenül). Entitás-szinten egy sor.
- Meccsszám: a csapat hazai + vendég meccseinek száma a `core.match`-ben.
- Létrehozás dátuma: `core.entity.created_at`.

## 2. Táblázat

„Most” = a ref jelenlegi célja. „A” és „B” = a két jelölt entitás.

| # | Forrásnév (nem) | Most (ország, meccs, létrehozva) | A jelölt | B jelölt | Javaslat |
|---|---|---|---|---|---|
| 1 | Faroe Islands U19 (male) | FO, 57, 2026-11-17 | FO `male/youth`, 57, 2026-11-17 | FO `female/women`, 0, 2026-11-24 | most jó (A) |
| 2 | Germany U17 (male) | GB Northern Ireland U17, 85, 2026-11-17 | DE `male/youth`, 173, 2026-11-17 | XX `female/women`, 4, 2026-11-24 | A |
| 3 | Germany U19 (male) | LT Lithuania U19, 85, 2026-11-17 | DE `male/youth`, 149, 2026-11-17 | — | A |
| 4 | Kuwait U23 (male) | XX Saudi Arabia U23, 72, 2026-11-17 | KW `male/youth`, 20, 2026-11-17 | XX `male/youth`, 3, 2026-11-25 | A |
| 5 | Lithuania U19 (male) | DE Germany U19, 149, 2026-11-17 | LT `male/youth`, 85, 2026-11-17 | LT `female/women`, 0, 2026-11-24 | A |
| 6 | Luxembourg U19 (male) | PL Poland U19, 112, 2026-11-17 | LU `male/youth`, 59, 2026-11-17 | XX `male/youth`, 3, 2026-11-29 | A |
| 7 | Montenegro U17 (male) | PL Poland U17, 127, 2026-11-17 | ME `male/youth`, 82, 2026-11-17 | — | A |
| 8 | Northern Ireland U17 (male) | DE Germany U17, 173, 2026-11-17 | GB `male/youth`, 85, 2026-11-17 | — | A |
| 9 | Norway U17 (male) | NO, 126, 2026-11-17 | NO `male/youth`, 126, 2026-11-17 | XX `female/women`, 3, 2026-11-24 | most jó (A) |
| 10 | Poland U19 (male) | LU Luxembourg U19, 59, 2026-11-17 | PL `male/youth`, 112, 2026-11-17 | — | A |
| 11 | Serbia U21 (male) | RS, 56, 2026-11-17 | RS `male/youth`, 56, 2026-11-17 | XX `male/youth`, 0, 2026-11-23 | most jó (A) |
| 12 | Ukraine U19 (male) | UA, 137, 2026-11-17 | UA `male/youth`, 137, 2026-11-17 | UA `female/women`, 0, 2026-11-24 | most jó (A) |

## 3. Amit a lista mutat

- Mind a 12 forrás-observation `male`; a női jelölt ezért egyik esetben sem helyes.
- 4 ref már a helyes entitáson van (1, 9, 11, 12).
- 8 ref más ország csapatára mutat (2–8, 10). Négy pár **keresztezett**:
  Germany U17 ↔ Northern Ireland U17, Germany U19 ↔ Lithuania U19,
  Luxembourg U19 ↔ Poland U19. Ezeknél a javítás egyszerű csere.
- A 2026-11-17-i entitások a v1 seedből jönnek, a 2026-11-23…29-i `XX`
  entitások az ingest óta keletkeztek; a régi, meccses entitás a valószínű cél.

## 4. Nyitott

- Kuwait U23 és Luxembourg U19 `XX` jelöltje 3 meccses, friss entitás; ezeknél
  a forrás-oldali ellenőrzés (melyik meccs melyik) még hiányzik.
- A relink nincs végrehajtva; a döntés a felhasználóé.
