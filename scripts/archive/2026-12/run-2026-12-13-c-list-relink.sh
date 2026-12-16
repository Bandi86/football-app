#!/usr/bin/env bash
# 2026-12-13 — C-lista relink: apply + kötelező utólépés (reverify).
#
# Használat:
#   scripts/archive/2026-12/run-2026-12-13-c-list-relink.sh             # dry-run (csak olvasás)
#   scripts/archive/2026-12/run-2026-12-13-c-list-relink.sh --apply     # írás + automatikus reverify
#   scripts/archive/2026-12/run-2026-12-13-c-list-relink.sh --reverify  # csak az érintett napok reverify-ja + ellenőrzés
#
# Miért kell a reverify: a relink után a relinkelt meccsek publish_gate sora a
# régi csapatokkal számolt blokkolót őrizhette (6 relinkelt meccsen FOREIGN
# blokkoló maradt, amit csak kézi reverify tisztított). A
# `footballctl reverify --from D --to D` a tárolt megfigyelésekből újraszámolja
# a nap meccseit. Az érintett napok az auditból jönnek:
#   policy = 'c-list-relink-2026-12-13', action = match_team_relink / _rollback,
#   nap = (core.match.kickoff_at AT TIME ZONE 'UTC')::date
# (a reverify is UTC-dátum szerint válogat).
#
# A dry-run nem ír és nem futtat reverify-t; csak kiírja az érintett napokat
# és a parancsokat.
#
# Kilépés: 0 = zöld; 1 = hiba (pl. a reverify egy napra nem futott le).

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

SQL="scripts/archive/2026-12/corrections-2026-12-13-c-list-relink.sql"
CHECK="scripts/archive/2026-12/check-2026-12-13-c-list-relink-reverify.sql"
PSQL="${PSQL:-psql}"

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
  -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
  *) echo "HIBA: ismeretlen argumentum: $1 (lásd --help)" >&2; exit 2 ;;
esac

affected_days() {
  "$PSQL" "$DATABASE_URL" -X -A -t -v ON_ERROR_STOP=1 -c "
    SELECT DISTINCT to_char((m.kickoff_at AT TIME ZONE 'UTC')::date, 'YYYY-MM-DD')
      FROM ops.audit_event a
      JOIN core.match m ON m.id = a.subject_id
     WHERE a.action IN ('match_team_relink', 'match_team_relink_rollback')
       AND a.detail->>'policy' = 'c-list-relink-2026-12-13'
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
    echo "nincs érintett nap (az auditban nincs relink bejegyzés)"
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
  echo "HIBA: nincs érintett nap az auditban (policy=c-list-relink-2026-12-13)" >&2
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
  echo "HIBA: a reverify nem futott le minden napra; az ellenőrzés kimarad" >&2
  exit 1
fi

echo "=== utóellenőrzés (withheld/gate állapot) ==="
"$PSQL" "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off -f "$CHECK"
