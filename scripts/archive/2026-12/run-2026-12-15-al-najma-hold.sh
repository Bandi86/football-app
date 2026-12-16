#!/usr/bin/env bash
# 2026-12-15 — Al Najma duplikátum-párok: csapat-merge + archiválás + reverify.
#
# Használat:
#   scripts/archive/2026-12/run-2026-12-15-al-najma-hold.sh             # dry-run (nem ír)
#   scripts/archive/2026-12/run-2026-12-15-al-najma-hold.sh --apply     # végrehajtás + auto reverify
#   scripts/archive/2026-12/run-2026-12-15-al-najma-hold.sh --reverify  # csak a 2 nap reverify-ja
#
# Terv: docs/superpowers/plans/2026-12-15-open-decisions-closeout.md
# Lépések (apply):
#   1) footballctl identity merge-team: Al Akhdoud -> Al Okhdood (via-alias)
#   2) psql corrections-2026-12-15-al-najma-duplicate-archive.sql (2 BH sor)
#   3) footballctl reverify: 2026-09-01, 2026-09-07 (UTC nap)
#
# A dry-run csak kiír (merge preview + SQL dry-run + reverify parancsok).

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi
: "${DATABASE_URL:?DATABASE_URL hiányzik a .env-ből}"

SQL="scripts/archive/2026-12/corrections-2026-12-15-al-najma-duplicate-archive.sql"
PSQL="${PSQL:-psql}"
REVERIFY_DAYS=(2026-09-01 2026-09-07)
MERGE_FROM="01a1fc04-fcc7-72dd-8c8d-a452697e0367"   # Al Akhdoud (13 meccs)
MERGE_TO="01a20cb7-7676-7269-8194-b6028d76ca85"     # Al Okhdood (188 meccs)
MERGE_EVIDENCE="Al Akhdoud = Al Okhdood (Al-Okhdood Club, Najran; ugyanaz a szaudi klub; Wikipedia Al-Okhdood Club)"

CTL=""
for c in "$ROOT/rust/target/debug/footballctl" \
         "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl"; do
  [ -x "$c" ] && { CTL="$c"; break; }
done
[ -n "$CTL" ] || CTL="$(command -v footballctl || true)"

MODE="dry-run"
case "${1:-}" in
  "") ;;
  --apply) MODE="apply" ;;
  --reverify) MODE="reverify" ;;
  -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
  *) echo "HIBA: ismeretlen argumentum: $1 (lásd --help)" >&2; exit 2 ;;
esac

if [[ "$MODE" == "dry-run" ]]; then
  echo "=== 1) csapat-merge dry-run: Al Akhdoud -> Al Okhdood ==="
  if [[ -n "$CTL" ]]; then
    "$CTL" identity merge-team --from "$MERGE_FROM" --to "$MERGE_TO" --via-alias "$MERGE_EVIDENCE" || true
  else
    echo "(footballctl nem található: a merge preview kimarad)"
  fi
  echo
  echo "=== 2) duplikátum-archiválás dry-run ==="
  "$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -f "$SQL"
  echo
  echo "=== 3) kötelező utólépés (dry-run: csak kiírás) ==="
  for d in "${REVERIFY_DAYS[@]}"; do
    echo "  ${CTL:-footballctl} reverify --from $d --to $d"
  done
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  if [[ -z "$CTL" ]]; then
    echo "HIBA: footballctl nem található; a merge és a reverify nem futtatható" >&2
    exit 1
  fi
  echo "=== 1) csapat-merge: Al Akhdoud -> Al Okhdood ==="
  "$CTL" identity merge-team --from "$MERGE_FROM" --to "$MERGE_TO" --via-alias "$MERGE_EVIDENCE" --apply
  echo
  echo "=== 2) duplikátum-archiválás (apply) ==="
  "$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -v apply=true -f "$SQL"
fi

if [[ -z "$CTL" ]]; then
  echo "HIBA: footballctl nem található; a reverify nem futtatható" >&2
  exit 1
fi

echo "=== 3) kötelező utólépés: reverify ==="
fail=0
for d in "${REVERIFY_DAYS[@]}"; do
  echo "--- reverify $d"
  if ! "$CTL" reverify --from "$d" --to "$d"; then
    echo "HIBA: reverify sikertelen: $d" >&2
    fail=1
  fi
done
if [[ $fail -ne 0 ]]; then
  echo "HIBA: a reverify nem futott le minden napra" >&2
  exit 1
fi

echo "=== utóellenőrzés: a 2 túlélő meccs gate állapota ==="
"$PSQL" "$DATABASE_URL" -X -P pager=off -v ON_ERROR_STOP=1 <<'SQL'
SELECT m.id, to_char(m.kickoff_at, 'YYYY-MM-DD HH24:MI') AS kickoff,
       (SELECT count(*) FROM fact.provenance p
         WHERE p.subject_kind = 'match' AND p.subject_id = m.id) AS provenance,
       (SELECT string_agg(DISTINCT g.state, ', ') FROM ops.publish_gate g
         WHERE g.match_id = m.id) AS gate
  FROM core.match m
 WHERE m.id IN ('01a21285-abc3-700a-8441-9c4049da7271', '01a2125e-f5c7-7719-9c14-92a0328ed016')
 ORDER BY m.kickoff_at;
SQL
