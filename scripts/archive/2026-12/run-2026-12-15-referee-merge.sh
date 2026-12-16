#!/usr/bin/env bash
# 2026-12-15 — a referee-kanonizáló 47 csoport entitás-merge-e (auditált, idempotens).
#
# Bemenet: scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv
# Terv:    docs/superpowers/plans/2026-12-15-referee-merge-47-groups.md
# Eszköz:  footballctl identity merge-referee (egy tranzakció: archívum +
#          aliasok + refek + meccs-hivatkozások + merged_into_id + audit).
#
# Használat:
#   ./scripts/archive/2026-12/run-2026-12-15-referee-merge.sh                  # dry-run, mind a 47 csoport
#   ./scripts/archive/2026-12/run-2026-12-15-referee-merge.sh --group G44      # dry-run, csak a G44
#   ./scripts/archive/2026-12/run-2026-12-15-referee-merge.sh --apply          # írás (merge)
#   ./scripts/archive/2026-12/run-2026-12-15-referee-merge.sh --rollback       # rollback terv (dry-run)
#   ./scripts/archive/2026-12/run-2026-12-15-referee-merge.sh --rollback --apply [--group G44]
#
# Alapból DRY-RUN: nem ír semmit (sem merge, sem rollback).
#
# Csoport-feloldás: a TSV `canonical` sora a túlélő, a `variant` sorai az
# áldozatok. Az entitást a review_queue → aktív `identity.source_entity_ref`
# adja (nem a név alapján). Már merge-elt csoport/áldozat SKIP (idempotens):
# a futás nem hoz létre új archív/audit sort.
#
# Meccs-hivatkozás ellenőrzés: ha az áldozatra `core.match.referee_entity_id`
# mutat, a script FAIL-t ad és nem merge-el (nincs néma meccs-átmozgatás).
#
# Rollback: csoportonként/archív soronként a
# scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql scriptet hívja az
# archív `id`-jával; a már visszaállított sor SKIP.
#
# Záró ellenőrzés (read-only):
#   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
#     -f scripts/archive/2026-12/check-2026-12-15-referee-merge-all.sql
#   psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -P pager=off \
#     -f scripts/archive/2026-12/check-2026-12-12-referee-canonical.sql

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

TSV="scripts/archive/2026-12/corrections-2026-12-12-referee-canonical-groups.tsv"
CHECK="scripts/archive/2026-12/check-2026-12-15-referee-merge-all.sql"
ROLLBACK_SQL="scripts/archive/2026-12/rollback-2026-12-15-referee-entity-merge.sql"
BIN="${FOOTBALLCTL:-rust/target/debug/footballctl}"
NOTE="referee-canonical-2026-12-12"

APPLY=0
ROLLBACK=0
GROUP_CODES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --apply) APPLY=1; shift ;;
    --rollback) ROLLBACK=1; shift ;;
    --group)
      [[ $# -ge 2 ]] || { echo "HIBA: a --group után csoport-kód kell (pl. G44)" >&2; exit 2; }
      GROUP_CODES+=("$2"); shift 2 ;;
    -h|--help) sed -n '2,40p' "$0"; exit 0 ;;
    *) echo "HIBA: ismeretlen argumentum: $1 (lásd --help)" >&2; exit 2 ;;
  esac
done

if [[ ${#GROUP_CODES[@]} -gt 0 ]]; then
  for g in "${GROUP_CODES[@]}"; do
    [[ "$g" =~ ^G[0-9]{2}$ ]] || { echo "HIBA: érvénytelen csoport-kód: $g (pl. G44)" >&2; exit 2; }
  done
fi

if [[ "$ROLLBACK" -eq 1 ]]; then
  if [[ "$APPLY" -eq 1 ]]; then MODE="rollback-apply"; else MODE="rollback-dry-run"; fi
elif [[ "$APPLY" -eq 1 ]]; then
  MODE="apply"
else
  MODE="dry-run"
fi

echo "mód: $MODE"
if [[ ${#GROUP_CODES[@]} -gt 0 ]]; then
  echo "csoport-szűrő: ${GROUP_CODES[*]}"
else
  echo "csoport-szűrő: mind a 47 csoport"
fi
echo

# ---------------------------------------------------------------------------
# Rollback mód
# ---------------------------------------------------------------------------
if [[ "$ROLLBACK" -eq 1 ]]; then
  [[ -f "$ROLLBACK_SQL" ]] || { echo "HIBA: hiányzó rollback script: $ROLLBACK_SQL" >&2; exit 1; }
  NOTE_FILTER=""
  for g in "${GROUP_CODES[@]:-}"; do
    [[ -z "${g:-}" ]] && continue
    NOTE_FILTER+=" OR a.note LIKE '${NOTE} ${g}%'"
  done

  WORK="$(mktemp)"
  trap 'rm -f "$WORK"' EXIT
  psql "$DATABASE_URL" -X -q -tA -F $'\t' -v ON_ERROR_STOP=1 > "$WORK" <<SQL
SELECT a.id, a.survivor_entity_id, a.duplicate_entity_id, a.note,
       CASE WHEN e.merged_into_id = a.survivor_entity_id THEN 'merged' ELSE 'restored' END
  FROM ops.entity_merge_archive a
  JOIN core.entity e ON e.id = a.duplicate_entity_id
 WHERE a.payload->>'kind' = 'referee'
   AND a.note LIKE '${NOTE}%'
   ${NOTE_FILTER:+AND (0=1 ${NOTE_FILTER})}
 ORDER BY a.merged_at, a.id;
SQL

  ok=0; skip=0; fail=0
  while IFS=$'\t' read -r aid surv dup note state; do
    [[ "$aid" =~ ^[0-9a-f-]{36}$ ]] || continue
    if [[ "$state" != "merged" ]]; then
      echo "SKIP archív ${aid}: ${note} (már visszaállítva)"
      skip=$((skip + 1))
      continue
    fi
    echo "archív ${aid}: áldozat ${dup} ← túlélő ${surv} | ${note}"
    if [[ "$APPLY" -eq 0 ]]; then
      echo "   rollback terv: psql \"\$DATABASE_URL\" -v archive_id=${aid} -f ${ROLLBACK_SQL}"
      ok=$((ok + 1))
    else
      if ! psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 -P pager=off \
             -v archive_id="$aid" -f "$ROLLBACK_SQL" >/dev/null 2>&1; then
        echo "FAIL rollback ${aid}"
        fail=$((fail + 1))
        continue
      fi
      state_now="$(psql "$DATABASE_URL" -X -q -tA -P pager=off \
        -c "SELECT COALESCE(merged_into_id::text, '') FROM core.entity WHERE id = '${dup}'")"
      if [[ -z "$state_now" ]]; then
        echo "   ellenőrzés: áldozat merged_into_id = NULL (visszaállítva)"
        ok=$((ok + 1))
      else
        echo "FAIL rollback ${aid}: áldozat merged_into_id továbbra is ${state_now}"
        fail=$((fail + 1))
      fi
    fi
  done < "$WORK"

  echo
  if [[ "$APPLY" -eq 0 ]]; then
    echo "rollback dry-run összesítő: visszaállítandó archív: $ok, kihagyott (már visszaállítva): $skip, hiba: $fail — nincs írás (--apply a rollbackhez)"
  else
    echo "rollback apply összesítő: visszaállítva: $ok, kihagyott: $skip, hiba: $fail"
  fi
  [[ "$fail" -eq 0 ]] || exit 1
  exit 0
fi

# ---------------------------------------------------------------------------
# Merge mód
# ---------------------------------------------------------------------------
[[ -f "$TSV" ]] || { echo "HIBA: hiányzó csoportlista: $TSV" >&2; exit 1; }
[[ -x "$BIN" ]] || { echo "HIBA: nem található futtatható footballctl: $BIN" >&2; exit 1; }

GROUP_FILTER=""
if [[ ${#GROUP_CODES[@]} -gt 0 ]]; then
  LIST=""
  for g in "${GROUP_CODES[@]}"; do LIST+="${LIST:+,}'$g'"; done
  GROUP_FILTER=" AND c.group_id IN ($LIST)"
fi

WORK="$(mktemp)"
trap 'rm -f "$WORK"' EXIT

psql "$DATABASE_URL" -X -q -tA -F $'\t' -v ON_ERROR_STOP=1 > "$WORK" <<SQL
CREATE TEMP TABLE g (
  group_id         text,
  canonical_name   text,
  variant_name     text,
  role             text,
  rule             text,
  review_queue_id  uuid
);
\copy g FROM '${TSV}' WITH (FORMAT csv, DELIMITER E'\t', HEADER true, QUOTE E'\b')

WITH ent AS (
  SELECT g.group_id, g.role, g.variant_name, g.rule,
         r.entity_id AS entity_id
    FROM g
    JOIN identity.review_queue q ON q.id = g.review_queue_id
    LEFT JOIN identity.source_entity_ref r
           ON r.source_id = q.source_id
          AND r.entity_kind = 'referee'
          AND r.source_entity_id = q.source_entity_id
          AND r.status = 'active'
)
SELECT c.group_id,
       c.entity_id,
       ce.canonical_name,
       v.entity_id,
       ve.canonical_name,
       c.rule,
       COALESCE(ve.merged_into_id::text, '-'),
       (SELECT count(*) FROM core.match m WHERE m.referee_entity_id = v.entity_id),
       (SELECT count(*) FROM identity.source_entity_ref r WHERE r.entity_id = v.entity_id),
       (SELECT count(*) FROM identity.alias a WHERE a.entity_id = v.entity_id)
  FROM ent c
  JOIN ent v  ON v.group_id = c.group_id AND v.role = 'variant'
  JOIN core.entity ce ON ce.id = c.entity_id
  JOIN core.entity ve ON ve.id = v.entity_id
 WHERE c.role = 'canonical'
   AND c.entity_id IS NOT NULL
   AND v.entity_id IS NOT NULL
   ${GROUP_FILTER}
 ORDER BY c.group_id, v.variant_name;
SQL

ok=0; skip=0; fail=0

while IFS=$'\t' read -r gid surv surv_name vict vict_name rule merged matches refs aliases; do
  [[ "$gid" =~ ^G[0-9]{2}$ ]] || continue

  if [[ "$vict" == "$surv" || "$merged" == "$surv" ]]; then
    echo "SKIP ${gid}: ${vict_name} már a túlélőbe merge-elve (${surv_name})"
    skip=$((skip + 1))
    continue
  fi
  if [[ "$merged" != "-" ]]; then
    echo "FAIL ${gid}: ${vict_name} más entitásba merge-ölve (${merged})"
    fail=$((fail + 1))
    continue
  fi
  if [[ "$matches" -gt 0 ]]; then
    echo "FAIL ${gid}: ${vict_name} meccs-hivatkozás: ${matches} (core.match.referee_entity_id) — nem merge-elhető automatikusan"
    fail=$((fail + 1))
    continue
  fi

  echo "-- ${gid}: ${surv_name} ← ${vict_name} | meccs-hivatkozás: 0 | ref: ${refs} | alias: ${aliases} | bizonyíték: ${rule}"
  EV="${rule} (${NOTE})"

  if [[ "$APPLY" -eq 0 ]]; then
    if ! "$BIN" identity merge-referee --from "$vict" --to "$surv" \
           --note "${NOTE} ${gid}" --via-alias "$EV" 2>&1 | sed 's/^/   /'; then
      echo "FAIL ${gid}: dry-run hiba"
      fail=$((fail + 1))
      continue
    fi
    ok=$((ok + 1))
  else
    if ! out="$("$BIN" identity merge-referee --from "$vict" --to "$surv" \
                  --note "${NOTE} ${gid}" --via-alias "$EV" --apply 2>&1)"; then
      echo "FAIL ${gid}: ${out}"
      fail=$((fail + 1))
      continue
    fi
    echo "$out" | sed 's/^/   /'
    if ! grep -q "referee merge kész" <<<"$out"; then
      echo "FAIL ${gid}: nincs 'referee merge kész' a kimenetben"
      fail=$((fail + 1))
      continue
    fi
    # Utóellenőrzés: merged_into_id + áldozat ref/alias/meccs=0 együtt.
    verify="$(psql "$DATABASE_URL" -X -q -tA -F '|' -P pager=off -c "
      SELECT (SELECT merged_into_id FROM core.entity WHERE id = '${vict}') = '${surv}',
             (SELECT count(*) FROM identity.source_entity_ref WHERE entity_id = '${vict}'),
             (SELECT count(*) FROM identity.alias WHERE entity_id = '${vict}'),
             (SELECT count(*) FROM core.match WHERE referee_entity_id = '${vict}')")"
    IFS='|' read -r v_merged v_refs v_aliases v_matches <<<"$verify"
    if [[ "$v_merged" == "t" && "$v_refs" == "0" && "$v_aliases" == "0" && "$v_matches" == "0" ]]; then
      echo "   ellenőrzés: merged_into_id=t | áldozat ref=0 | áldozat alias=0 | áldozat meccs=0"
      ok=$((ok + 1))
    else
      echo "FAIL ${gid}: utóellenőrzés: merged=${v_merged} ref=${v_refs} alias=${v_aliases} meccs=${v_matches}"
      fail=$((fail + 1))
    fi
  fi

done < "$WORK"

echo
if [[ "$APPLY" -eq 0 ]]; then
  echo "dry-run összesítő: rendben: ${ok}, kihagyott (már merge-elve): ${skip}, hiba: ${fail} — nincs írás (--apply a merge-hez)"
else
  echo "apply összesítő: merge-elve: ${ok}, kihagyott: ${skip}, hiba: ${fail}"
fi
echo "záró ellenőrzés: psql \"\$DATABASE_URL\" -X -v ON_ERROR_STOP=1 -P pager=off -f ${CHECK}"
[[ "$fail" -eq 0 ]] || exit 1
