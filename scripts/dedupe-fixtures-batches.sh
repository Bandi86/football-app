#!/usr/bin/env bash
# 2026-12-16 — fixture-szintű duplikátumok kötegelt rendezése a beépített
# őrökkel (auto-merge csak azonos orientáció + egyező/egyoldalú eredmény).
#
# Használat:
#   scripts/dedupe-fixtures-batches.sh --from 2026-07-01 --to 2026-12-31 [--limit 150]
#   scripts/dedupe-fixtures-batches.sh --from 2026-07-01 --to 2026-12-31 --dry-run
set -euo pipefail
cd "$(dirname "$0")/.."
set -a; . ./.env; set +a

FROM=""; TO=""; LIMIT=150; DRY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --from) FROM="$2"; shift 2;;
    --to) TO="$2"; shift 2;;
    --limit) LIMIT="$2"; shift 2;;
    --dry-run) DRY=1; shift;;
    *) echo "ismeretlen kapcsolo: $1" >&2; exit 2;;
  esac
done
[ -n "$FROM" ] && [ -n "$TO" ] || { echo "--from es --to kotelezo" >&2; exit 2; }

BIN="rust/target/debug/footballctl"
KOR=0
while :; do
  KOR=$((KOR+1))
  echo "=== $KOR. kor ($FROM .. $TO, limit $LIMIT) ==="
  if [ "$DRY" -eq 1 ]; then
    "$BIN" dedupe fixtures --from "$FROM" --to "$TO" 2>&1 | tail -1
    break
  fi
  OUT=$("$BIN" dedupe fixtures --from "$FROM" --to "$TO" --apply --limit "$LIMIT" 2>&1 | tail -1)
  echo "$OUT"
  MERGE=$(echo "$OUT" | sed -n 's/.*merge-ek: \([0-9]*\).*/\1/p')
  echo "--- integritas ---"
  "$BIN" integrity 2>&1 | grep -E 'duplikalt kickoff|duplikalt fixture|verdict'
  if [ "${MERGE:-0}" -eq 0 ]; then
    echo "nincs tobb auto-merge ebben az ablakban"
    break
  fi
done