#!/usr/bin/env bash
# 2026-12-02 — a Coventry placeholder + 11 League Two pár meccs-merge-ének
# idempotens újrajátszása.
#
# Háttér: 2026-12-02-én 12 kanonikus meccs-pár merge-e történt a
# `footballctl dedupe pair` paranccsal (a `date_only` placeholder az `exact`,
# eredményes sor javára). Minden merge bejegyzést írt az
# `ops.dedupe_archive`-ba (teljes sor-payload + visszaállítási út) és az
# `ops.audit_event`-be (`match_dedupe_merge`).
#
# Ez a script a 12 párt fix manifestként tartalmazza (az archív bejegyzésekből
# generálva), és a merge-eket a meglévő, auditált storage-rutinnal játssza újra.
# Idempotens: az `ops.dedupe_archive` bejegyzés megléte + az áldozat sor
# hiánya = kész, kihagyás; csak a hiányzó (PENDING) párokat futtatja.
#
# Használat:
#   DATABASE_URL=... scripts/archive/2026-12/replay-2026-12-02-dedupe-12.sh            # dry-run
#   DATABASE_URL=... scripts/archive/2026-12/replay-2026-12-02-dedupe-12.sh --apply    # végrehajtás
#
# Előfeltétel: a migrációk futottak (ops.dedupe_archive, ops.audit_event,
# core.match), és a `footballctl` bináris elérhető (FOOTBALLCTL env vagy
# rust/target/debug/footballctl).
#
# Visszaállás: minden áldozat teljes sora az `ops.dedupe_archive.payload`-ban
# van (match, gate, result, provenance, odds_*, stats, match_insight,
# source_ref); a visszajátszás az archív payloadból kézi, ellenőrzött INSERT.
# A merge-ek auditja: `ops.audit_event` (action = 'match_dedupe_merge').

set -euo pipefail

DB_URL="${DATABASE_URL:?DATABASE_URL kötelező}"
CTL="${FOOTBALLCTL:-$(cd "$(dirname "$0")/.." && pwd)/rust/target/debug/footballctl}"
NOTE='2026-12-02: azonos verseny+csapatpar, a date_only sor duplikatuma a pontos (exact) sornak; a pontos kickoff es a lezart eredmeny egy sorba kerul'
POLICY='replay-2026-12-02-dedupe-12'

MODE="${1:---dry-run}"
case "$MODE" in
  --dry-run) APPLY=0 ;;
  --apply)   APPLY=1 ;;
  *) echo "használat: $0 [--dry-run|--apply]" >&2; exit 2 ;;
esac

# survivor duplicate (az ops.dedupe_archive 2026-12-02-i 12 bejegyzéséből)
PAIRS=$(cat <<'EOF'
01a2304e-98f5-7729-a22b-da93515244a0 01a1e9ed-6179-72bc-8650-33d0fb12751f
01a2304e-990e-7337-88ff-683a69c64f9f 01a1e9ed-617a-7010-89db-b6718b1bb73c
01a2304e-98fe-768c-9fad-7cf2dfcc7bac 01a1e9ed-617b-7151-99b5-d54ca0c57bcb
01a2304e-9906-730b-abc6-e3020c1ed885 01a1e9ed-617e-720f-b494-91beb500a7ac
01a2304e-9936-7000-8021-926369586d13 01a1e9ed-617e-720f-b494-91bf97c72a41
01a2304d-628b-7012-b02d-bc5c22cedef1 01a1e9e7-724c-731e-92c3-af242a8c5ce8
01a2304e-9917-7095-a131-bb0b74799b8a 01a1e9ed-617c-7220-8c7c-c377ed5929be
01a2304e-991e-7053-bd8e-4e578cdc6357 01a1e9ed-617c-7220-8c7c-c37891153b2d
01a2304e-9923-72a1-8f55-a3ae7b7c85cf 01a1e9ed-617a-7010-89db-b6700eec6b03
01a2304e-9929-7324-b916-2eb3421cb2e2 01a1e9ed-617b-7151-99b5-d54d5ecdfa37
01a2304e-9930-7641-8384-38496530e44d 01a1e9ed-617d-770e-869d-7941beb5eef1
01a2304e-993c-75cf-8a78-bac9cee1b438 01a1e9ed-617d-770e-869d-7940772c4e59
EOF
)

sql() { psql "$DB_URL" -At -v ON_ERROR_STOP=1 -c "$1"; }

count=$(printf '%s\n' "$PAIRS" | grep -c '[^[:space:]]')
if [ "$count" -ne 12 ]; then
  echo "HIBA: a manifest 12 párt vár, talált: $count" >&2
  exit 2
fi
if [ "$APPLY" -eq 1 ] && [ ! -x "$CTL" ]; then
  echo "HIBA: a footballctl nem futtatható: $CTL" >&2
  exit 2
fi

pending=0; done_already=0; broken=0; applied=0; failed=0

echo "mód: $MODE | párok: $count"
while read -r survivor duplicate; do
  [ -z "${survivor:-}" ] && continue
  archived=$(sql "SELECT count(*) FROM ops.dedupe_archive WHERE survivor_id='$survivor' AND duplicate_id='$duplicate'")
  s=$(sql "SELECT count(*) FROM core.match WHERE id='$survivor'")
  d=$(sql "SELECT count(*) FROM core.match WHERE id='$duplicate'")

  if [ "$archived" -ge 1 ] && [ "$d" -eq 0 ] && [ "$s" -eq 1 ]; then
    echo "SKIP    $survivor <- $duplicate (már merge-elve, archívban)"
    done_already=$((done_already + 1))
  elif [ "$archived" -eq 0 ] && [ "$s" -eq 1 ] && [ "$d" -eq 1 ]; then
    echo "PENDING $survivor <- $duplicate"
    pending=$((pending + 1))
    if [ "$APPLY" -eq 1 ]; then
      if "$CTL" dedupe pair --survivor "$survivor" --duplicate "$duplicate" --note "$NOTE"; then
        a=$(sql "SELECT count(*) FROM ops.dedupe_archive WHERE survivor_id='$survivor' AND duplicate_id='$duplicate'")
        d2=$(sql "SELECT count(*) FROM core.match WHERE id='$duplicate'")
        if [ "$a" -ge 1 ] && [ "$d2" -eq 0 ]; then
          echo "OK      $survivor <- $duplicate (archiválva, áldozat törölve)"
          applied=$((applied + 1))
        else
          echo "HIBA: a merge lefutott, de az utóellenőrzés nem: archive=$a duplicate=$d2" >&2
          failed=$((failed + 1))
        fi
      else
        echo "HIBA: a merge parancs sikertelen: $survivor <- $duplicate" >&2
        failed=$((failed + 1))
      fi
    fi
  else
    echo "BROKEN  $survivor <- $duplicate (archived=$archived survivor=$s duplicate=$d) — kézi vizsgálat kell" >&2
    broken=$((broken + 1))
  fi
done <<< "$PAIRS"

echo "összegzés: kész=$done_already, függő=$pending, alkalmazva=$applied, hiba=$failed, broken=$broken"
if [ "$APPLY" -eq 1 ] && [ $((applied + failed)) -gt 0 ]; then
  sql "INSERT INTO ops.audit_event (id, actor, action, subject_kind, subject_id, detail)
       VALUES (gen_random_uuid(), 'cli', 'dedupe_replay', 'batch', gen_random_uuid(),
               jsonb_build_object('policy', '$POLICY', 'applied', $applied, 'skipped', $done_already,
                                  'failed', $failed, 'broken', $broken))" >/dev/null
  echo "audit: ops.audit_event (action=dedupe_replay, policy=$POLICY)"
fi

if [ "$broken" -gt 0 ] || [ "$failed" -gt 0 ]; then
  exit 1
fi
