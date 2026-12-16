#!/usr/bin/env bash
# 2026-12-12 — LaLiga 2 [ES] alatti meccsek dedupe-ja (11 Primera B [CL], 1 Primera Nacional [AR]).
# 2026-12-13: a lista 13 -> 12 sor; a 96f1 (2026-07-12 Linares - Colchagua) kimaradt,
# mert nincs Primera B [CL] párja (részletek a TSV fejlécében).
#
# A 13 LaLiga 2-es sor ugyanaz a fixture, mint egy már létező, helyes versenybeli
# sor: azonos kickoff, azonos csapatpáros, azonos eredmény. A LaLiga 2-es sor
# versenye rossz (ES), státusza canceled; a párja finished, helyes versenyben.
# A javítás: a rossz sor archivált törlése.
#
# Párok: scripts/archive/2026-12/corrections-2026-12-12-laliga2-cl-ar-dedupe-pairs.tsv
# (duplicate = törlendő LaLiga 2-es sor, survivor = megtartott sor).
#
# FONTOS: a `footballctl dedupe pair` alparancsnak NINCS dry-run kapcsolója,
# minden hívás azonnal ír (ops.dedupe_archive + törlés). Ezért ez a script
# alapból csak KIÍRJA a parancsokat; futtatáshoz kell az `--apply` argumentum.
#
# Használat:
#   scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh            # csak kiírás (dry-run)
#   scripts/archive/2026-12/run-2026-12-12-laliga2-cl-ar-dedupe.sh --apply    # végrehajtás
#
# Idempotens: ha a duplikátum vagy a survivor sora már nincs meg (korábbi futás
# törölte), a pár kimarad (SKIP), nem áll meg a futás. A CLI ilyenkor hibázik,
# ezért a lépés előtt a script ellenőrzi mindkét id-t.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TSV="$ROOT/scripts/archive/2026-12/corrections-2026-12-12-laliga2-cl-ar-dedupe-pairs.tsv"
CLI="$ROOT/rust/target/debug/footballctl"
NOTE="LaLiga 2 [ES] alatti sor duplikátuma egy helyes versenybeli sornak (CL Primera B / AR Primera Nacional) — 2026-12-12"

APPLY=0
for arg in "$@"; do
    case "$arg" in
        --apply) APPLY=1 ;;
        *) echo "ismeretlen argumentum: $arg" >&2; exit 2 ;;
    esac
done

[ -x "$CLI" ] || { echo "nincs footballctl: $CLI" >&2; exit 1; }
[ -f "$TSV" ] || { echo "nincs párlista: $TSV" >&2; exit 1; }

PSQL="${PSQL:-psql}"

n=0
skipped=0
while IFS=$'\t' read -r dup surv date home away comp; do
    case "$dup" in ''|'#'*) continue ;; esac
    n=$((n + 1))
    if [ "$APPLY" -eq 1 ]; then
        dup_ok=$("$PSQL" ${DATABASE_URL:+"$DATABASE_URL"} -A -t -c "SELECT count(*) FROM core.match WHERE id = '$dup'")
        surv_ok=$("$PSQL" ${DATABASE_URL:+"$DATABASE_URL"} -A -t -c "SELECT count(*) FROM core.match WHERE id = '$surv'")
        if [ "$dup_ok" = "0" ] || [ "$surv_ok" = "0" ]; then
            skipped=$((skipped + 1))
            echo "# $n  SKIP  $date  $home - $away  (duplicate=$dup_ok survivor=$surv_ok)"
            continue
        fi
        echo "# $n  $date  $home - $away  ($dup -> $surv, $comp)"
        "$CLI" dedupe pair --survivor "$surv" --duplicate "$dup" --note "$NOTE"
    else
        echo "# $n  $date  $home - $away  ($comp)"
        echo "$CLI dedupe pair --survivor $surv --duplicate $dup --note \"$NOTE\""
    fi
done < "$TSV"

if [ "$APPLY" -eq 1 ]; then
    echo "kész: $n pár feldolgozva, $skipped kihagyva"
else
    echo "dry-run: $n pár kiírva, nincs írás (--apply a futtatáshoz)"
fi
