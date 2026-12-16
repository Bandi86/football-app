#!/usr/bin/env bash
# 2026-12-15 — Police United 2 CAF-meccs: Kenya Police merge + meccs-átírás.
#
# Használat:
#   scripts/archive/2026-12/run-2026-12-15-kenya-police-caf.sh             # dry-run (nem ír)
#   scripts/archive/2026-12/run-2026-12-15-kenya-police-caf.sh --apply     # végrehajtás + auto reverify
#   scripts/archive/2026-12/run-2026-12-15-kenya-police-caf.sh --reverify  # csak a 2 nap reverify-ja
#
# Terv: docs/superpowers/plans/2026-12-15-open-decisions-closeout.md
# Lépések (apply):
#   1) footballctl identity merge-team: Police FC (AX15Kdd9) -> Kenya Police
#   2) psql corrections-2026-12-15-kenya-police-caf-relink.sql (2 meccs oldala)
#   3) footballctl reverify: 2025-10-17, 2025-10-24 (UTC nap)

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

SQL="scripts/archive/2026-12/corrections-2026-12-15-kenya-police-caf-relink.sql"
PSQL="${PSQL:-psql}"
REVERIFY_DAYS=(2025-10-17 2025-10-24)
MERGE_FROM="01a1fdc9-31fe-7120-a2ac-71be38c24add"   # Police FC (0 meccs, AX15Kdd9)
MERGE_TO="01a1fa06-71ae-7144-841d-e027ab419ada"     # Kenya Police (7 meccs)
MERGE_EVIDENCE="Police FC (AX15Kdd9) = Kenya Police FC (2025/26 CAF CL selejtezo, Nairobi; CAF, Wikipedia)"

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
  -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
  *) echo "HIBA: ismeretlen argumentum: $1 (lásd --help)" >&2; exit 2 ;;
esac

if [[ "$MODE" == "dry-run" ]]; then
  echo "=== 1) csapat-merge dry-run: Police FC -> Kenya Police ==="
  if [[ -n "$CTL" ]]; then
    "$CTL" identity merge-team --from "$MERGE_FROM" --to "$MERGE_TO" --via-alias "$MERGE_EVIDENCE" || true
  else
    echo "(footballctl nem található: a merge preview kimarad)"
  fi
  echo
  echo "=== 2) meccs-átírás dry-run ==="
  "$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -f "$SQL"
  echo
  echo "=== 3) utólépés (dry-run: csak kiírás) ==="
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
  echo "=== 1) csapat-merge: Police FC -> Kenya Police ==="
  "$CTL" identity merge-team --from "$MERGE_FROM" --to "$MERGE_TO" --via-alias "$MERGE_EVIDENCE" --apply
  echo
  echo "=== 2) meccs-átírás (apply) ==="
  "$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -v apply=true -f "$SQL"
fi

if [[ -z "$CTL" ]]; then
  echo "HIBA: footballctl nem található; a reverify nem futtatható" >&2
  exit 1
fi

echo "=== 3) utólépés: reverify ==="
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

echo "=== utóellenőrzés: a 2 meccs oldalai ==="
"$PSQL" "$DATABASE_URL" -X -P pager=off -v ON_ERROR_STOP=1 <<'SQL'
SELECT m.id, to_char(m.kickoff_at, 'YYYY-MM-DD HH24:MI') AS nap,
       ht.name AS home, at.name AS away,
       (SELECT string_agg(DISTINCT g.state, ', ') FROM ops.publish_gate g
         WHERE g.match_id = m.id) AS gate
  FROM core.match m
  JOIN core.team ht ON ht.id = m.home_team_id
  JOIN core.team at ON at.id = m.away_team_id
 WHERE m.id IN ('01a255d7-8b5f-73e0-a7b0-2ca1dd4020b8', '01a255d7-8cc9-749f-8488-67fe7a5162c7')
 ORDER BY m.kickoff_at;
SQL
