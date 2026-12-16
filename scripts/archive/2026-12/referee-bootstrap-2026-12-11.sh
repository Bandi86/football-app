#!/usr/bin/env bash
# 2026-12-11 — függő játékvezető-review-k létrehozása entitásként.
#
# Csak `entity_kind='referee'` és `status='pending'` sorokat dolgoz fel, tehát
# a többi pending review (csapat, játékos) érintetlen marad. Országot nem
# talál ki: a 4 országos kontextusú sorból a meglévő kódot használja, a többi
# entitás ország nélkül (NULL) jön létre.
#
# 2026-12-12: KIZÁRJA a triázs duplikátum-alakjait. A
# scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv 96 neve a
# referee-canonical batch (scripts/archive/2026-12/run-2026-12-12-referee-canonical.sh)
# feladata: csoportonként egy entitás. Itt nem hozunk létre rájuk külön
# entitást, mert az duplikátum lenne. Ha a lista nem található, a script
# megáll (nem fut kizárás nélkül).
#
# Használat:
#   ./scripts/archive/2026-12/referee-bootstrap-2026-12-11.sh            # dry-run (alap)
#   ./scripts/archive/2026-12/referee-bootstrap-2026-12-11.sh --apply    # írás
#
# Idempotens: a második futás 0 pending sort talál, ezért 0 entitást hoz létre.
# Visszaállítás: lásd docs/superpowers/plans/2026-12-11-referee-bootstrap.md.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env
  set +a
fi
: "${DATABASE_URL:?DATABASE_URL hiányzik a .env-ből}"

MODE="dry-run"
if [[ "${1:-}" == "--apply" ]]; then
  MODE="apply"
fi
NOTE="referee-bootstrap-2026-12-11"
BIN="${FOOTBALLCTL:-rust/target/debug/footballctl}"
EXCLUDE_FILE="scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv"

Q() { psql "$DATABASE_URL" -X -q -tA -c "$1"; }

# Kizárólista: a triázs duplikátum-alakjai (foldolt név egyezés).
if [[ ! -f "$EXCLUDE_FILE" ]]; then
  echo "HIBA: hiányzó kizárólista: $EXCLUDE_FILE" >&2
  echo "Enélkül a bootstrap duplikált entitásokat hozna létre. Kilépés." >&2
  exit 1
fi
EXCLUDE_NAMES="$(tail -n +2 "$EXCLUDE_FILE" | cut -f3 | sed "s/'/''/g" | sed "s/^/'/;s/$/'/" | paste -sd, -)"
EXCLUDE_COUNT="$(tail -n +2 "$EXCLUDE_FILE" | awk -F'\t' '$3!=""' | wc -l | tr -d ' ')"
EXCLUDE_SQL="AND identity.fold_name(q.proposed_name) NOT IN (SELECT identity.fold_name(x) FROM unnest(ARRAY[$EXCLUDE_NAMES]::text[]) AS x)"

PENDING_ALL="$(Q "SELECT count(*) FROM identity.review_queue WHERE entity_kind='referee' AND status='pending';")"
PENDING="$(Q "SELECT count(*) FROM identity.review_queue q WHERE q.entity_kind='referee' AND q.status='pending' $EXCLUDE_SQL;")"
EXCLUDED_ACTIVE="$(Q "SELECT count(*) FROM identity.review_queue q WHERE q.entity_kind='referee' AND q.status='pending' AND NOT (true $EXCLUDE_SQL);")"
COLLISION="$(Q "
  SELECT count(*)
    FROM identity.review_queue q
    JOIN core.entity e ON e.kind='referee'
     AND identity.fold_name(e.canonical_name)=identity.fold_name(q.proposed_name)
   WHERE q.entity_kind='referee' AND q.status='pending' $EXCLUDE_SQL;")"
WITH_CC="$(Q "SELECT count(*) FROM identity.review_queue q WHERE q.entity_kind='referee' AND q.status='pending' AND q.context ? 'country_code' $EXCLUDE_SQL;")"

echo "mód: $MODE"
echo "függő játékvezető review (összes): $PENDING_ALL"
echo "kizárt duplikátum-alak (triázs lista): $EXCLUDE_COUNT sor, ebből most is pending: $EXCLUDED_ACTIVE"
echo "bootstrap hatókör (maradó sor): $PENDING"
echo "azonos nevű létező játékvezető a hatókörben: $COLLISION (elvárt: 1: 'A. Chilowicz' = 'A Chilowicz ')"
echo "országgal rendelkező sor a hatókörben: $WITH_CC"
echo "létrehozandó entitás: $PENDING (országpótlás nélkül)"

if [[ "$MODE" == "dry-run" ]]; then
  echo
  echo "első 5 sor:"
  Q "SELECT proposed_name FROM identity.review_queue q
      WHERE entity_kind='referee' AND status='pending' $EXCLUDE_SQL
      ORDER BY proposed_name LIMIT 5;"
  echo
  echo "dry-run: nincs írás (--apply a létrehozáshoz)"
  exit 0
fi

if [[ ! -x "$BIN" ]]; then
  echo "HIBA: nem található futtatható footballctl: $BIN" >&2
  exit 1
fi

IDS="$(Q "SELECT id FROM identity.review_queue q
           WHERE q.entity_kind='referee' AND q.status='pending' $EXCLUDE_SQL
           ORDER BY q.proposed_name;")"

ok=0
fail=0
while IFS= read -r id; do
  [[ -z "$id" ]] && continue
  if "$BIN" identity approve-create "$id" --note "$NOTE" >/dev/null 2>&1; then
    ok=$((ok + 1))
  else
    fail=$((fail + 1))
    echo "FAIL $id" >&2
  fi
done <<< "$IDS"

echo "létrehozva: $ok, hiba: $fail"

REMAIN="$(Q "SELECT count(*) FROM identity.review_queue q WHERE q.entity_kind='referee' AND q.status='pending' $EXCLUDE_SQL;")"
REMAIN_EXCLUDED="$(Q "SELECT count(*) FROM identity.review_queue q WHERE q.entity_kind='referee' AND q.status='pending' AND NOT (true $EXCLUDE_SQL);")"
AUDIT="$(Q "SELECT count(*) FROM ops.audit_event
             WHERE action='identity_approve_create'
               AND detail->>'note'='$NOTE';")"
NO_COUNTRY="$(Q "
  SELECT count(*)
    FROM ops.audit_event a
    JOIN core.entity e ON e.id=(a.detail->>'entity_id')::uuid
   WHERE a.action='identity_approve_create' AND a.detail->>'note'='$NOTE'
     AND e.kind='referee' AND e.country_id IS NULL;")"

echo "maradt pending a hatókörben: $REMAIN (elvárt: 0)"
echo "pending, kizárt duplikátum-alak (a canonical batch dolga): $REMAIN_EXCLUDED"
echo "audit sor: $AUDIT (elvárt: $ok)"
echo "ország nélküli új entitás: $NO_COUNTRY"
