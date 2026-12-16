#!/usr/bin/env bash
# 2026-12-12 — LaLiga 2 [ES] alatti uruguayi meccsek dedupe-ja.
#
# 41 LaLiga 2-es sor ugyanaz a fixture, mint egy Segunda División (UY) sor:
# a LaLiga 2-es sor rossz csapatokra mutat (Oriental Lisboa / Colón AR /
# Huracán Ingeniero White), a Segunda Divisións sor a helyes uruguayi
# csapatokra. A javítás: a rossz sor archivált törlése.
#
# Párok: scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-dedupe-pairs.tsv
# (duplicate = törlendő LaLiga 2-es sor, survivor = megtartott Segunda sor).
#
# FONTOS: a `footballctl dedupe pair` alparancsnak NINCS dry-run kapcsolója,
# minden hívás azonnal ír (ops.dedupe_archive + törlés). Ezért ez a script
# alapból csak KIÍRJA a parancsokat; futtatáshoz kell az `--apply` argumentum.
#
# Használat:
#   scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh            # csak kiírás (dry-run)
#   scripts/archive/2026-12/run-2026-12-12-laliga2-uy-dedupe.sh --apply    # végrehajtás
#
# Idempotens: ha a duplikátum vagy a survivor sora már nincs meg (korábbi futás
# törölte, vagy elavult id), a pár kimarad (SKIP), nem áll meg a futás.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TSV="$ROOT/scripts/archive/2026-12/corrections-2026-12-12-laliga2-uy-dedupe-pairs.tsv"
CLI="$ROOT/rust/target/debug/footballctl"
NOTE="azonos fixture a Segunda Divisiónban (UY): a canceled/date_only sor a finished sorral azonos meccs — 2026-12-13"

PSQL="${PSQL:-psql}"

APPLY=0
for arg in "$@"; do
    case "$arg" in
        --apply) APPLY=1 ;;
        *) echo "ismeretlen argumentum: $arg" >&2; exit 2 ;;
    esac
done

[ -x "$CLI" ] || { echo "nincs footballctl: $CLI" >&2; exit 1; }
[ -f "$TSV" ] || { echo "nincs párlista: $TSV" >&2; exit 1; }

n=0
while IFS=$'\t' read -r dup surv date home away; do
    case "$dup" in ''|'#'*) continue ;; esac
    n=$((n + 1))
    if [ "$APPLY" -eq 1 ]; then
        dup_ok=$("$PSQL" ${DATABASE_URL:+"$DATABASE_URL"} -A -t -c "SELECT count(*) FROM core.match WHERE id = '$dup'")
        surv_ok=$("$PSQL" ${DATABASE_URL:+"$DATABASE_URL"} -A -t -c "SELECT count(*) FROM core.match WHERE id = '$surv'")
        if [ "$dup_ok" = "0" ] || [ "$surv_ok" = "0" ]; then
            echo "# $n  SKIP  $date  $home - $away  (duplicate=$dup_ok survivor=$surv_ok)"
            continue
        fi
        echo "# $n  $date  $home - $away  ($dup -> $surv)"
        "$CLI" dedupe pair --survivor "$surv" --duplicate "$dup" --note "$NOTE"
    else
        echo "$CLI dedupe pair --survivor $surv --duplicate $dup --note \"$NOTE\""
    fi
done < "$TSV"

if [ "$APPLY" -eq 1 ]; then
    echo "kész: $n pár feldolgozva"
else
    echo "dry-run: $n pár kiírva, nincs írás (--apply a futtatáshoz)"
fi
