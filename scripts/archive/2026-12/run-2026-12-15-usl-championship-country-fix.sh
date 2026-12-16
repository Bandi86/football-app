#!/usr/bin/env bash
# 2026-12-15 — USL Championship: a 4 csapat országjavítása + kötelező reverify.
#
# Használat:
#   scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh             # dry-run
#   scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh --apply     # írás + auto reverify
#   scripts/archive/2026-12/run-2026-12-15-usl-championship-country-fix.sh --reverify  # csak reverify + mérés
#
# Terv: docs/superpowers/plans/2026-12-15-usl-championship-23-plan.md
# A dry-run nem ír; csak kiírja az érintett napokat és a parancsokat.
#
# A reverify-napok az auditból jönnek (policy=usl-championship-country-2026-12-15,
# detail.reverify_match_ids): a meccsek UTC kickoff-napja, mert a
# `footballctl reverify` is UTC-dátum szerint válogat.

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

SQL="scripts/archive/2026-12/corrections-2026-12-15-usl-championship-country-fix.sql"
CHECK="scripts/archive/2026-12/check-2026-12-15-usl-championship-foreign.sql"
PSQL="${PSQL:-psql}"
FIX_IDS="'01a2509f-1e19-72bf-8aaf-f4a0cbc02335','01a2509f-1a76-7010-a8aa-114a0268e3fd','01a2509f-3b7d-7139-bc19-d9e1e4d2f966','01a2509f-44bd-72ae-a034-197886d62c6c'"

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

affected_days() {
  "$PSQL" "$DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c "
    SELECT DISTINCT to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD')
      FROM ops.audit_event a,
           LATERAL jsonb_array_elements_text(a.detail->'reverify_match_ids') v
      JOIN core.match m ON m.id = (v)::uuid
     WHERE a.action IN ('team_country_correction', 'team_country_correction_rollback')
       AND a.detail->>'policy' = 'usl-championship-country-2026-12-15'
     ORDER BY 1;"
}

DAYS=()
load_days() {
  local d
  while IFS= read -r d; do
    [ -n "$d" ] && DAYS+=("$d")
  done < <(affected_days)
}

if [[ "$MODE" == "dry-run" ]]; then
  "$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -f "$SQL"
  echo
  echo "=== kötelező utólépés (dry-run: csak kiírás, nincs reverify) ==="
  load_days
  if [[ ${#DAYS[@]} -eq 0 ]]; then
    echo "nincs érintett nap az auditban (még nem futott apply)"
  else
    echo "érintett napok: ${#DAYS[@]}"
    for d in "${DAYS[@]}"; do
      echo "  ${CTL:-footballctl} reverify --from $d --to $d"
    done
  fi
  exit 0
fi

if [[ "$MODE" == "apply" ]]; then
  "$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -v apply=true -f "$SQL"
fi

# Kötelező utólépés: az érintett napok újramérése.
if [[ -z "$CTL" ]]; then
  echo "HIBA: footballctl nem található; a kötelező reverify nem futtatható" >&2
  exit 1
fi
load_days
if [[ ${#DAYS[@]} -eq 0 ]]; then
  echo "HIBA: nincs érintett nap az auditban" >&2
  exit 1
fi

echo "=== kötelező utólépés: reverify ${#DAYS[@]} napra ==="
fail=0
for d in "${DAYS[@]}"; do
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

BAD=$("$PSQL" "$DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c "
  SELECT count(*) FROM core.team tm
    LEFT JOIN core.country c ON c.id = tm.country_id
   WHERE tm.id IN (${FIX_IDS}) AND coalesce(c.code, '') <> 'US';")
if [[ "$BAD" != "0" ]]; then
  echo "HIBA: a 4 csapat országa nem US (eltérés: $BAD)" >&2
  exit 1
fi

echo "=== utóellenőrzés (mérés) ==="
"$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -f "$CHECK"
