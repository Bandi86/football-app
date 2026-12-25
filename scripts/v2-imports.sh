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
# Kimenet: CSENDEs, kivéve ha (a) valami hiba történt, vagy (b) a mai/tegnapi
# napra MOST töltődött be új sor (tehát nem no-op). Igy az óránkénti cron
# nem spam-el, de az uj adat megjelenik.
#
# Használat: scripts/v2-imports.sh [YYYY-MM-DD ...]   (alap: ma es tegnap)
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
set -a
# shellcheck disable=SC1091
. ./.env
set +a
: "${DATABASE_URL:?DATABASE_URL hianyzik a .env-bol}"

# A TELEPITETT binaris az elsodleges (a cron is azt futtatja); a debug csak
# ha a telepített nincs meg. 2026-12-16: a debug build ~30 perccel frissebb
# volt, a cron meg a regi telepítettet hasznalta -> a fix nem hatott.
CTL=""
for c in "$HOME/Library/Application Support/FootballAppV2/agent/bin/footballctl" \
         "$ROOT/rust/target/debug/footballctl"; do
  if [[ -x "$c" ]]; then CTL="$c"; break; fi
done
[[ -n "$CTL" ]] || CTL="$(command -v footballctl || true)"
[[ -n "$CTL" ]] || { echo "[v2-imports] HIBA: nincs footballctl" >&2; exit 1; }

LOG="$HOME/Library/Logs/FootballAppV2/v2-imports.log"
mkdir -p "$(dirname "$LOG")"
log() { printf '[%s] %s\n' "$(date '+%F %H:%M:%S')" "$*" >> "$LOG"; }

if [[ $# -eq 0 ]]; then
  set -- "$(date +%F)" "$(date -v-1d +%F 2>/dev/null || date -d 'yesterday' +%F)"
fi

counts() {
  psql "$DATABASE_URL" -X -q -tA -c "
    SELECT (SELECT count(*) FROM fact.match_insight i JOIN core.match m ON m.id=i.match_id WHERE m.kickoff_at::date='$1')
        || '|' || (SELECT count(*) FROM fact.match_player_stats p JOIN core.match m ON m.id=p.match_id WHERE m.kickoff_at::date='$1')"
}

rc=0
events=""
for DATE in "$@"; do
  before="$(counts "$DATE" 2>/dev/null || echo '0|0')"
  log "import $DATE"
  out_i="$("$CTL" match-insight-import --from "$DATE" --to "$DATE" --apply 2>&1)" \
    || { log "  ! match-insight-import hiba ($DATE): $out_i"; events+="HIBA: match-insight-import ($DATE)"$'\n'; rc=1; }
  log "  $out_i"
  out_p="$("$CTL" player-import --from "$DATE" --to "$DATE" --apply 2>&1)" \
    || { log "  ! player-import hiba ($DATE): $out_p"; events+="HIBA: player-import ($DATE)"$'\n'; rc=1; }
  log "  $out_p"
  # statsinfo enrichment (xG + 24-33 csapatstat, a meglévő kanonikus meccsekhez).
  # A feed a helyi (CET) napot fedi, ezért a tegnap Fedi a teljes napot reggel.
  out_s="$("$CTL" statsinfo-import --from "$DATE" --to "$DATE" --apply 2>&1)" \
    || { log "  ! statsinfo-import hiba ($DATE): $out_s"; events+="HIBA: statsinfo-import ($DATE)"$'\n'; rc=1; }
  log "  $out_s"
  after="$(counts "$DATE" 2>/dev/null || echo '0|0')"
  if [[ "$before" != "$after" ]]; then
    events+="uj sor $DATE: insight+player $before -> $after"$'\n'
  fi
done

# A statsinfo feed VISSZAMENŐLEG állítja FT-re a meccseket (a meccs napján még
# „-”). Ezért a lezárt napokra is újra kell futtatni: a statsinfo-import a
# cache-elt feedet naponta egyszer frissíti, ha még van benne nyitott meccs
# (`.refreshed-<date>` jelző), utána magától leáll. Így a tegnapinál régebbi
# napok is beérnek, amikor a forrás végre lezárja őket.
for BACK in 1 2 3 4 5; do
  BDATE="$(date -v-${BACK}d +%F 2>/dev/null || date -d "-${BACK} days" +%F)"
  out_b="$("$CTL" statsinfo-import --from "$BDATE" --to "$BDATE" --apply 2>&1)" \
    || { log "  ! statsinfo-import hiba ($BDATE): $out_b"; events+="HIBA: statsinfo-import ($BDATE)"$'\n'; rc=1; }
  log "  $out_b"
  if ! printf '%s' "$out_b" | grep -q "0 befejezett"; then
    events+="statsinfo potlas $BDATE: $(printf '%s' "$out_b" | head -1)"$'\n'
  fi
done

# Kapu: a tegnapi lezart napnak legyen insight/lineup/player sora.
gate_out="$(psql "$DATABASE_URL" -X -q -tA -v ON_ERROR_STOP=1 2>&1 <<'SQL'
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
  IF ins = 0 THEN RAISE WARNING 'nincs match_insight sor a napra: %', d; END IF;
  IF lu = 0 THEN RAISE WARNING 'nincs match_lineups sor a napra: %', d; END IF;
  IF pst = 0 THEN RAISE WARNING 'nincs match_player_stats sor a napra: %', d; END IF;
END $$;
SQL
)"
rc_gate=$?
if [[ $rc_gate -ne 0 ]]; then
  log "  ! gate SQL hiba: $gate_out"
  events+="HIBA: gate SQL"$'\n'
  rc=1
fi
printf '%s' "$gate_out" | grep -q "WARNING" && { log "  $gate_out"; rc=0; }
log "kesz (rc=$rc)"
printf '%s' "$events"
exit "$rc"
