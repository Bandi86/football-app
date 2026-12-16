#!/usr/bin/env bash
# v2 offline importok (match-insight, player) — a worker UTAN, automatikusan.
#
# Miért kell: a worker (research discovery job) csak a nyers observationöket
# irja be (match_core, match_stats, match_events, match_odds, ...). A
# fact.match_insight, fact.match_lineups, fact.match_player_stats,
# fact.match_shots NEM a worker-uton jonnek, hanem ket kulon CLI-bol:
#   footballctl match-insight-import --apply
#   footballctl player-import --apply
# 2026-12-16-ig egyik sem volt cronban (csak a kezi backfill-day.sh hivta),
# ezert a napi automata ut 2026-12-03 ota nem toltotte oket.
#
# Hasznalat: scripts/v2-imports.sh [YYYY-MM-DD ...]   (alap: ma es tegnap)
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
set -a
# shellcheck disable=SC1091
. ./.env
set +a
: "${DATABASE_URL:?DATABASE_URL hianyzik a .env-bol}"

CTL=""
for c in "$ROOT/rust/target/debug/footballctl" \
         "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl"; do
  if [[ -x "$c" ]]; then CTL="$c"; break; fi
done
[[ -n "$CTL" ]] || CTL="$(command -v footballctl || true)"
[[ -n "$CTL" ]] || { echo "[v2-imports] HIBA: nincs footballctl" >&2; exit 1; }

LOG="$HOME/Library/Logs/FootballAppV2/v2-imports.log"
mkdir -p "$(dirname "$LOG")"
log() { printf '[%s] %s\n' "$(date '+%F %H:%M:%S')" "$*" | tee -a "$LOG"; }

if [[ $# -eq 0 ]]; then
  set -- "$(date +%F)" "$(date -v-1d +%F 2>/dev/null || date -d 'yesterday' +%F)"
fi

rc=0
for DATE in "$@"; do
  log "import $DATE"
  "$CTL" match-insight-import --from "$DATE" --to "$DATE" --apply >>"$LOG" 2>&1 \
    || { log "  ! match-insight-import hiba ($DATE)"; rc=1; }
  "$CTL" player-import --from "$DATE" --to "$DATE" --apply >>"$LOG" 2>&1 \
    || { log "  ! player-import hiba ($DATE)"; rc=1; }
done

# Kapu: a friss napnak legyen legalabb valamennyi insight/lineup/player sor,
# ha a nap le van zarva es van finished meccs. Ha nem, jelez.
log "gate"
if ! psql "$DATABASE_URL" -X -q -tA -v ON_ERROR_STOP=1 >/dev/null <<'SQL'
DO $$
DECLARE
  d date := current_date - 1;
  fin int; ins int; lu int; pst int;
BEGIN
  SELECT count(*) INTO fin FROM core.match
   WHERE kickoff_at::date = d AND status='finished';
  IF fin = 0 THEN RETURN; END IF;
  SELECT count(*) INTO ins FROM fact.match_insight i JOIN core.match m ON m.id=i.match_id
   WHERE m.kickoff_at::date = d;
  SELECT count(*) INTO lu FROM fact.match_lineups l JOIN core.match m ON m.id=l.match_id
   WHERE m.kickoff_at::date = d;
  SELECT count(*) INTO pst FROM fact.match_player_stats p JOIN core.match m ON m.id=p.match_id
   WHERE m.kickoff_at::date = d;
  RAISE NOTICE 'gate % : finished=% insight=% lineup=% player_stats=%', d, fin, ins, lu, pst;
  IF ins = 0 THEN RAISE WARNING 'nincs match_insight sor a napra: %', d; END IF;
  IF lu = 0 THEN RAISE WARNING 'nincs match_lineups sor a napra: %', d; END IF;
  IF pst = 0 THEN RAISE WARNING 'nincs match_player_stats sor a napra: %', d; END IF;
END $$;
SQL
then
  log "  ! gate SQL hiba"; rc=1
fi
log "kesz (rc=$rc)"
exit "$rc"
