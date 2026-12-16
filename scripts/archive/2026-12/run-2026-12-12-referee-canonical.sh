#!/usr/bin/env bash
# 2026-12-12 — játékvezető-duplikátumok: csoportonként EGY kanonikus entitás.
#
# Bemenet: scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv
# Terv:    docs/superpowers/plans/2026-12-12-referee-canonical-duplicates.md
#
# Csoportonként:
#   A) canonical sor  -> identity approve-create  (új referee entitás + alias + ref)
#   B) variant sorok  -> identity approve         (kézi ref + reviewed alias a javasolt névre)
#   C) kanonikus átnevezés -> audited alias a nyers és a javított alakra
#      (a variant alias külön SQL-je 2026-12-13 óta felesleges: az approve
#       maga írja a reviewed aliast)
#   D) név-eltérés    -> audited canonical_name átnevezés (G22 dupla szóköz)
#
# A HOLD sorokat (role=hold) a script nem érinti: pending marad.
#
# Használat:
#   ./scripts/archive/2026-12/run-2026-12-12-referee-canonical.sh            # dry-run (alap)
#   ./scripts/archive/2026-12/run-2026-12-12-referee-canonical.sh --apply    # írás
#
# Idempotens: csak `status='pending'` review-sort dolgoz fel, az alias INSERT
# ON CONFLICT DO NOTHING, az audit csak tényleges beszúráskor keletkezik.
# Visszaállítás: scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-rollback.sql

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

NOTE="referee-canonical-2026-12-12"
TSV="scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv"
CHECK="scripts/archive/2026-12/check-2026-12-12-referee-canonical.sql"
BIN="${FOOTBALLCTL:-rust/target/debug/footballctl}"

[[ -f "$TSV" ]] || { echo "HIBA: hiányzó csoportlista: $TSV" >&2; exit 1; }

Q() { psql "$DATABASE_URL" -X -q -tA -F'|#|' -c "$1"; }

TOTAL="$(tail -n +2 "$TSV" | wc -l | tr -d ' ')"
CANON="$(tail -n +2 "$TSV" | awk -F'\t' '$4=="canonical"' | wc -l | tr -d ' ')"
VAR="$(tail -n +2 "$TSV" | awk -F'\t' '$4=="variant"' | wc -l | tr -d ' ')"
HOLD="$(tail -n +2 "$TSV" | awk -F'\t' '$4=="hold"' | wc -l | tr -d ' ')"

echo "mód: $MODE"
echo "csoportlista: $TOTAL név / $CANON csoport / $VAR variáns / $HOLD HOLD sor"

echo
echo "--- előzetes mérés (read-only) ---"
psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -P pager=off -c "
SELECT count(*) AS referee_entitas FROM core.entity WHERE kind='referee' AND merged_into_id IS NULL;
SELECT count(*) AS pending_referee FROM identity.review_queue WHERE entity_kind='referee' AND status='pending';
"
psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -P pager=off -f "$CHECK"

if [[ "$MODE" == "dry-run" ]]; then
  echo
  echo "--- tervezett műveletek (nincs írás) ---"
  echo "A) létrehozandó referee entitás: $CANON"
  echo "B) approve hívás variánsokra:   $VAR (reviewed aliast is ír)"
  echo
  echo "első 5 csoport:"
  tail -n +2 "$TSV" | awk -F'\t' '$4=="canonical"{printf "  %s  %-30s (%s)\n", $1, $2, $6}' | head -5
  echo
  echo "HOLD (nem érintett):"
  tail -n +2 "$TSV" | awk -F'\t' '$4=="hold"{printf "  %s  %s\n", $1, $3}'
  echo
  echo "dry-run: nincs írás (--apply a végrehajtáshoz)"
  exit 0
fi

[[ -x "$BIN" ]] || { echo "HIBA: nem található futtatható footballctl: $BIN" >&2; exit 1; }

ok_groups=0
skip_groups=0
fail_groups=0

# psql segédek a C/D lépéshez (auditált, idempotens).
alias_sql() { # $1 entity, $2 alias, $3 review_id
  psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 \
    -v eid="$1" -v al="$2" -v rq="$3" -v note="$NOTE" <<'SQL'
WITH ins AS (
  INSERT INTO identity.alias (id, entity_id, alias, lang, status, method, reviewed_by, reviewed_at)
  VALUES (gen_random_uuid(), :'eid'::uuid, :'al', 'und', 'reviewed', 'manual_review', :'note', now())
  ON CONFLICT DO NOTHING
  RETURNING id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), :'note', 'referee_canonical_alias', 'review_queue', :'rq'::uuid,
       jsonb_build_object('queue_id', :'rq', 'entity_id', :'eid', 'alias', :'al', 'note', :'note')
 WHERE EXISTS (SELECT 1 FROM ins);
SQL
}

rename_sql() { # $1 entity, $2 new_name, $3 old_name, $4 review_id
  psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 \
    -v eid="$1" -v new="$2" -v old="$3" -v rq="$4" -v note="$NOTE" <<'SQL'
WITH upd AS (
  UPDATE core.entity SET canonical_name = :'new'
   WHERE id = :'eid'::uuid AND canonical_name <> :'new'
  RETURNING id
)
INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
SELECT gen_random_uuid(), :'note', 'referee_canonical_rename', 'review_queue', :'rq'::uuid,
       jsonb_build_object('queue_id', :'rq', 'entity_id', :'eid',
                          'old_name', :'old', 'new_name', :'new', 'note', :'note')
 WHERE EXISTS (SELECT 1 FROM upd);
SQL
}

# Csoportonként feldolgozás (csoportok sorrendje a TSV-ből).
GROUP_IDS="$(tail -n +2 "$TSV" | awk -F'\t' '$4!="hold"{print $1}' | sort -u)"

for gid in $GROUP_IDS; do
  C_NAME="$(tail -n +2 "$TSV" | awk -F'\t' -v g="$gid" '$1==g && $4=="canonical"{print $2; exit}')"
  C_RQ="$(tail -n +2 "$TSV" | awk -F'\t' -v g="$gid" '$1==g && $4=="canonical"{print $6; exit}')"
  C_PROPOSED="$(tail -n +2 "$TSV" | awk -F'\t' -v g="$gid" '$1==g && $4=="canonical"{print $3; exit}')"
  VARIANTS="$(tail -n +2 "$TSV" | awk -F'\t' -v g="$gid" '$1==g && $4=="variant"{print $6"\t"$3}')"

  if [[ -z "$C_RQ" ]]; then
    echo "SKIP $gid: nincs canonical review-id" >&2
    skip_groups=$((skip_groups + 1))
    continue
  fi

  STATUS="$(Q "SELECT status FROM identity.review_queue WHERE id='$C_RQ';")"
  if [[ "$STATUS" != "pending" ]]; then
    echo "SKIP $gid: canonical review már '$STATUS'"
    skip_groups=$((skip_groups + 1))
    continue
  fi

  if ! "$BIN" identity approve-create "$C_RQ" --note "$NOTE" >/dev/null 2>&1; then
    echo "FAIL $gid: approve-create $C_RQ" >&2
    fail_groups=$((fail_groups + 1))
    continue
  fi

  EID="$(Q "SELECT detail->>'entity_id' FROM ops.audit_event
             WHERE action='identity_approve_create' AND detail->>'note'='$NOTE'
               AND detail->>'queue_id'='$C_RQ'
             ORDER BY created_at DESC LIMIT 1;")"
  if [[ -z "$EID" ]]; then
    echo "FAIL $gid: nincs audit entity_id ($C_RQ)" >&2
    fail_groups=$((fail_groups + 1))
    continue
  fi

  if [[ -n "$C_NAME" && "$C_NAME" != "$C_PROPOSED" ]]; then
    rename_sql "$EID" "$C_NAME" "$C_PROPOSED" "$C_RQ"
    alias_sql "$EID" "$C_PROPOSED" "$C_RQ"   # a nyers forrás-alak
    alias_sql "$EID" "$C_NAME" "$C_RQ"       # a javított kanonikus alak
  fi

  group_fail=0
  while IFS=$'\t' read -r vrq vname; do
    [[ -z "${vrq:-}" ]] && continue
    # A reviewed aliast az approve írja (2026-12-13 óta), a $vname itt csak a
    # hibaüzenethez kell.
    if ! "$BIN" identity approve "$vrq" --entity "$EID" --note "$NOTE" >/dev/null 2>&1; then
      echo "FAIL $gid: approve $vrq ($vname)" >&2
      group_fail=$((group_fail + 1))
      continue
    fi
  done <<< "$VARIANTS"

  if [[ "$group_fail" -eq 0 ]]; then
    echo "OK   $gid -> $EID ($C_NAME)"
    ok_groups=$((ok_groups + 1))
  else
    echo "WARN $gid: $group_fail hiba"
    fail_groups=$((fail_groups + 1))
  fi
done

echo
echo "kész csoport: $ok_groups, kihagyott: $skip_groups, hibás: $fail_groups"

echo
echo "--- utómérés ---"
psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -P pager=off -f "$CHECK"
