#!/usr/bin/env bash
set -euo pipefail

if [ -f .env ]; then
  set -a
  . ./.env
  set +a
fi

: "${DATABASE_URL:?DATABASE_URL hiányzik}"
: "${TEST_DATABASE_URL:?TEST_DATABASE_URL hiányzik}"

# Elvárt táblaszám: a teljes migrációs lánc (0001–0058) jelenleg 73 tábla
# (az 0055 a kitti_lab két tábláját, az 0058 a best_of három tábláját adja).
# A 0031 három analytics táblát, a 0037–0040 hat kitti_bot táblát ad;
# a 0029–0030, 0032–0034, 0041–0045 csak oszlopot/kényszer/indexet módosítanak,
# a 0046–0049 indexet, az 0050 az ops.integrity_cache, az 0052 a
# core.point_deduction, az 0055 a kitti_lab.run és kitti_lab.arm_result,
# az 0058 a kitti_lab.best_of_run, best_of_ticket és best_of_leg táblát adja.
# A dev DB-ben nem migrációból jövő, egyszeri mentési/audit táblák is élnek
# (ops.audit_YYYYMMDD_*, ops.backup_*); ezek nem a migrációs séma részei,
# ezért a táblaszám kizárja őket — mindkét DB-nél.
expected_tables=73
# A 0042_result_status_invariant.sql (2026-11-30) a 7. validációs szabályt adja
# (RESULT_STATUS_INVARIANT); a korábbi 6 nem aktuális egyik DB-ben sem.
expected_rules=7

for name in DATABASE_URL TEST_DATABASE_URL; do
  url="${!name}"
  identity="$(psql "$url" -v ON_ERROR_STOP=1 -tA -F '|' -c 'SELECT current_database(), current_user;')"
  tables="$(psql "$url" -v ON_ERROR_STOP=1 -tAc "SELECT count(*) FROM pg_tables WHERE schemaname NOT IN ('pg_catalog', 'information_schema') AND NOT (schemaname='ops' AND (tablename ~ '^audit_[0-9]{8}_' OR tablename ~ '^backup_'));")"
  rules="$(psql "$url" -v ON_ERROR_STOP=1 -tAc "SELECT count(*) FROM ops.validation_rule;")"
  business="$(psql "$url" -v ON_ERROR_STOP=1 -tAc "SELECT
    (SELECT count(*) FROM raw.artifact) + (SELECT count(*) FROM raw.capture) +
    (SELECT count(*) FROM stage.observation) + (SELECT count(*) FROM ops.source) +
    (SELECT count(*) FROM ops.validation_run) + (SELECT count(*) FROM ops.validation_finding) +
    (SELECT count(*) FROM ops.issue) + (SELECT count(*) FROM ops.match_note) +
    (SELECT count(*) FROM ops.audit_event) + (SELECT count(*) FROM core.entity) +
    (SELECT count(*) FROM core.country) + (SELECT count(*) FROM core.competition) +
    (SELECT count(*) FROM core.season) + (SELECT count(*) FROM core.team) +
    (SELECT count(*) FROM core.match) + (SELECT count(*) FROM core.match_result) +
    (SELECT count(*) FROM identity.source_entity_ref) + (SELECT count(*) FROM fact.provenance) +
    (SELECT count(*) FROM fact.conflict) + (SELECT count(*) FROM fact.verification) +
    (SELECT count(*) FROM ops.publish_gate) +
    (SELECT count(*) FROM core.standing) + (SELECT count(*) FROM fact.odds_snapshot) +
    (SELECT count(*) FROM ops.source_trust) +
    (SELECT count(*) FROM kitti_lab.run) + (SELECT count(*) FROM kitti_lab.arm_result) +
    (SELECT count(*) FROM kitti_lab.best_of_run) +
    (SELECT count(*) FROM kitti_lab.best_of_ticket) +
    (SELECT count(*) FROM kitti_lab.best_of_leg);")"

  if [ "$tables" -ne "$expected_tables" ] || [ "$rules" -ne "$expected_rules" ]; then
    printf 'HIBA: %s nincs az elvárt migrációs állapotban (elvárt táblák: %s, táblák: %s, szabályok: %s, üzleti sorok: %s)\n' "$identity" "$expected_tables" "$tables" "$rules" "$business" >&2
    exit 1
  fi

  # A 0004 worker táblái az üzleti összegben NEM szerepelnek, külön számoljuk
  # őket; a lekérdezés a táblaszám-ellenőrzés UTÁN fut, hogy hiányzó sémánál a
  # fenti barátságos hibaüzenet jelenjen meg, ne nyers psql-hiba.
  worker_rows="$(psql "$url" -v ON_ERROR_STOP=1 -tAc "SELECT
    (SELECT count(*) FROM ops.source_policy) + (SELECT count(*) FROM ops.fetch_ledger) +
    (SELECT count(*) FROM ops.breaker_state) + (SELECT count(*) FROM ops.job) +
    (SELECT count(*) FROM ops.coverage_slot) + (SELECT count(*) FROM ops.robots_cache);")"

  if [ "$name" = "TEST_DATABASE_URL" ] && { [ "$business" -ne 0 ] || [ "$worker_rows" -ne 0 ]; }; then
    printf 'HIBA: %s tesztadatbázis üzleti sorokat tartalmaz (üzleti: %s, worker: %s) — db-reset.sh szükséges\n' "$identity" "$business" "$worker_rows" >&2
    exit 1
  fi

  printf 'OK: %s, táblák: %s, szabályok: %s, üzleti sorok: %s, worker sorok: %s\n' "$identity" "$tables" "$rules" "$business" "$worker_rows"
done
