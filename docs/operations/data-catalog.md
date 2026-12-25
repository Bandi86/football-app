# Adatrendszer-katalógus és hiánykövetés (2026-12-25)

A teljes adatrendszer ország → verseny (liga / bajnokság / kupa) → szezon
szintű áttekintése és naplózása, hogy egy pillantással látható legyen:
melyik országban hány verseny és szezon van, mennyi meccs van ligánként, és
melyik meccs hiányos vagy hibás.

## Mi számít hibának / hiánynak

| jelző | definíció |
|---|---|
| `missing_result` | `finished` meccs, de nincs teljes `home_ft`/`away_ft` eredmény |
| `missing_kickoff` | `date_only` és `scheduled` (nincs valódi kezdésidő) |
| `date_only` | bármely `date_only` precíziós sor |
| `stale_scheduled` | 48 óránál régebbi `scheduled`, eredmény nélkül |
| `withheld` | van `withheld` publish gate sora |
| `missing_odds` | `finished`, de nincs `fact.odds_quote` sora |
| `missing_stats` | `finished`, de nincs `fact.match_stats` sora |
| `missing_team_stats` | `finished`, de nincs `fact.match_team_stats` sora |
| `missing_incidents` | `finished`, de nincs `fact.match_incidents` sora |
| `duplicate_suspect` | ugyanaz a verseny + csapatpár + UTC-nap több nem-canceled soron |

A jelzők egy helyen, a `catalog_base` ideiglenes táblában számolódnak, így az
ország/verseny/szezon aggregátumok és a tételes hibalista ugyanazt jelentik.

## API (ops token)

- `GET /v1/ops/data-catalog?country=HU&competition=<uuid>&from=YYYY-MM-DD&to=YYYY-MM-DD&limit=50`
  — `totals` + `countries` + `competitions` + `seasons` (a `limit` szintenkénti
  sorlétszám, alap 50, max 5000; a számolók mindig a teljes szűrt halmazra
  készülnek). A `competitions[].sources` a stabil, aktív match-refekből
  származó forráslistát adja.
- `GET /v1/ops/data-catalog/issues?country=HU&competition=<uuid>&kind=missing_odds&from=...&to=...&limit=100`
  — tételes meccslista (`match_id`, kickoff, ország, verseny, szezon, csapatok,
  státusz, `issues` lista). A `kind` egy jelző neve vagy `all`.

## CLI (naplózás)

```sh
# dry-run riport (ország/verseny/szezon szintű számok + összesítő)
footballctl data-catalog
footballctl data-catalog --country HU --limit 20
footballctl data-catalog --from 2026-12-01 --to 2026-12-31

# napi naplózás az ops.data_catalog_log táblába (idempotens, azonos napon frissít)
footballctl data-catalog --apply
```

A `--apply` a **teljes** ország- és verseny-szintű képet naplózza
(1 067 verseny + 171 ország a 2026-12-25-i állapotban); az ismételt futás
ugyanazon a napon `ON CONFLICT` frissít, nem dupláz. A naplóban lévő sorok
napok közötti összehasonlításból látszik, melyik liga romlott vagy javult.

## Tábla

`ops.data_catalog_log` (migráció 0059): `captured_day`, `scope_kind`
(`country` | `competition` | `season`), `scope_id`, ország/verseny/szezon
nevek, darabszámok és a fenti hiányjelzők, `sources[]`. Visszaállítás:
`DROP TABLE ops.data_catalog_log`.

## Megjegyzés

A katalógus a meccs-alapú nézet: a meccs nélküli versenyek nem jelennek meg
benne, és a 2 ország nélküli (`country_id IS NULL`) verseny a `totals`-ban
szerepel, az ország-bontásban nem.
