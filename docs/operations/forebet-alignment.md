# Forebet-illeszkedés: automatikus ellenőrzés és nyomvonal (2026-12-25)

A Forebet napi csomagja a `research` napi envelope-ban `forebet:<id>` UID-kkel
érkezik. A kanonikus rendszerhez:

- a **meccset** `identity.source_entity_ref` (`entity_kind = 'match'`,
  `source_entity_id = 'forebet:…'`, aktív) köti a kanonikus `core.match`-hez;
- a **csapatokat** `forebet:<team_id>` team-refek és reviewed aliasok kötik
  (ha egy új forebet csapatnév nem oldható fel, `identity.review_queue`
  `fuzzy_candidate` sor keletkezik — ez kézi döntés, fuzzy auto-merge tilos);
- az **előrejelzést** a `fact.match_insight.forebet` blokk hordozza.

## Mit ellenőriz a napi audit

A `storage::repositories::forebet_audit::run_day` a napon (UTC) megfigyelt
`forebet:*` `match_core` rekordokra nézi:

| probléma (`problems` elem) | jelentés |
|---|---|
| `unlinked` | nincs aktív match-ref a forebet UID-hoz (a fixture nem kapcsolódott kanonikus meccshez) |
| `canceled_match` | a ref `canceled` vagy placeholder sorra mutat |
| `date_only_kickoff` | a kanonikus sor `date_only` precíziós |
| `pending_team_review` | a forebet csapat-ID-hoz függő `identity.review_queue` sor tartozik |
| `missing_forebet_insight` | a meccsen nincs `fact.match_insight.forebet` blokk |

## Hol jelenik meg (nyomvonal)

1. **`ops.forebet_alignment_log`** — napi pillanatkép soronként
   (`captured_day`, `source_entity_id`, `canonical_match_id`, `kickoff_at`,
   `insight_present`, `pending_team_reviews`, `problems[]`, `detail`);
   azonos napon idempotens upsert.
2. **`ops.issue`** — a problémás, kanonikus meccshez kötött forebet sorok
   `forebet_alignment` kóddal (warning) jelennek meg a meccsen; a függő
   forebet review-k `identity_review` (warning) jelet kapnak a jelölt
   csapat-entitáson. Ha a probléma megszűnik, a jel `resolved_at`-tal lezárul.
3. **`ops.audit_event`** — minden futás `forebet_alignment_audit` eseményt ír
   a napi számokkal (`total`, `linked`, `unlinked`, `missing_insight`,
   `pending_reviews`, `problem_rows`).
4. **Napló**: a worker `tracing::warn!`-nal jelzi, ha `problem_rows > 0` vagy
   függő forebet review van.

## Automatizálás

A `footballd` worker tickje 30 percenként lefutó sweepjében (a dedupe sweep
mellett) **automatikusan** lefuttatja a mai és a tegnapi napra a
`forebet_audit::run_day(pool, date, true)`-t. Nincs kézi lépés.

## Kézi ellenőrzés és API

```sh
# dry-run (nem ír)
footballctl forebet-audit --date 2026-12-25
# naplózás (log + issue + audit)
footballctl forebet-audit --date 2026-12-25 --apply
```

```
GET /v1/ops/forebet-audit?date=2026-12-25   (ops token)
```

A válasz a mentett napi napló problémás sorait (`problems[]`), a
`problem_rows`/`total` számokat és a még függő forebet review-kat adja.

## Mi történik új forebet névnél

Ha egy új forebet csapatnév (pl. `Willem II Tilburg`) nem oldható fel
automatikusan, a linker `identity.review_queue` sort nyit
(`fuzzy_candidate`). A napi audit ezt `pending_team_review` problémaként
naplózza és `identity_review` issue-t tesz a jelölt csapatra, így a rendszer
és az üzemeltető azonnal látja, melyik forebet név igényel döntést. A
jóváhagyás (`footballctl identity approve <review-id> --entity <team-id>
--note …`) reviewed aliast és `forebet:<team_id>` refet hoz létre, a
következő forebet csomag már automatikusan oldódik fel, és az issue lezárul.
