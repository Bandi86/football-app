#!/usr/bin/env python3
"""Logó másolása testvér entitásról (ligacsalád / duplikált csapatsor).

Két eset van, amit a forrás-importok nem tudnak megoldani:

1. Verseny-csoportok. A forrás a kupát csoportonként külön versenyként hozza
   (`AFC Challenge League Grp. A`, `... Two - B`, `Asian Games Grp. C`), és
   csak a főlapon van logó. A csoport ugyanahhoz a sorozathoz tartozik, ezért
   a főlap logója helyes ott is.

2. Duplikált csapatsorok. Ugyanaz a klub több soron él (pl. `Stoke` GB és
   `Stoke City` XX, mert a fixture-út és a research más országkóddal hozta
   létre). Az egyik kapott logót, a másik nem — pedig ugyanaz a címer.

A script csak olvas a forrásból, és `--apply` nélkül semmit nem ír.
Az `ops.asset` sort másolja (url + storage_key), tehát a kliens ugyanazt a
fájlt tölti, mint a testvérnél.

Használat:
    set -a && source "$HOME/Library/Application Support/FootballAppV2/agent/env" && set +a
    python3 scripts/copy-sibling-logos.py --dry-run
    python3 scripts/copy-sibling-logos.py --apply
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
import unicodedata
import uuid

GROUP_SUFFIX = re.compile(
    r"\s*(?:[-–:]\s*(?:grp\.?|group|csoport)?\s*[a-h]"
    r"|\s*(?:[-–]\s*)?(?:qualification|selejtez[őo]|preliminary round|play[- ]?offs?)\b"
    r"|\s+(?:grp\.?|group|csoport)\s+[a-h]\b"
    r"|\s*(?:[-–]\s*)?(?:east|west|kelet|nyugat)\b"
    r")\s*$",
    re.IGNORECASE,
)
NOISE = re.compile(r"\b(fc|cf|sc|afc|ac|as|ss|us|ca|fk|sk|bk|if|club|calcio|cfc|cd|ud|sd)\b")
GB_FAMILY = {"GB", "GB-ENG", "GB-SCT", "GB-WLS", "GB-NIR", "ENG", "SCO", "WAL", "NIR"}


def env(key: str) -> str:
    import os

    value = os.environ.get(key)
    if not value:
        sys.exit(f"Hiányzó környezeti változó: {key}")
    return value


def psql(url: str, sql: str) -> list[list[str]]:
    result = subprocess.run(
        ["psql", url, "-At", "-F", "\x1f", "-c", sql], capture_output=True, text=True
    )
    if result.returncode != 0:
        sys.exit(f"psql hiba: {result.stderr.strip()}")
    return [line.split("\x1f") for line in result.stdout.split("\n") if line]


def fold(name: str) -> str:
    text = unicodedata.normalize("NFKD", name or "")
    text = "".join(ch for ch in text if not unicodedata.combining(ch)).lower()
    text = text.replace("&", " and ")
    text = re.sub(r"[^a-z0-9]+", " ", text)
    text = NOISE.sub(" ", text)
    return " ".join(text.split())


def family(code: str) -> str:
    code = (code or "").upper()
    if code.startswith("GB") or code in {"ENG", "SCO", "WAL", "NIR"}:
        return "GB"
    if code in {"", "XX", "INT", "UNK", "ZZ"}:
        return "XX"
    return code


AGE_GROUP = re.compile(r"\b(u\s?\d{2}|reserves?|youth)\b")


def age_bucket(folded: str) -> str:
    return " ".join(m.group(0).replace(" ", "") for m in AGE_GROUP.finditer(folded))


def tokens_subset(a: str, b: str) -> bool:
    ta, tb = sorted(a.split()), sorted(b.split())
    if not ta or not tb or len(ta) > len(tb) or len(tb) - len(ta) > 2:
        return False
    pool = list(tb)
    for x in ta:
        hit = None
        for i, y in enumerate(pool):
            if x == y or (min(len(x), len(y)) >= 3 and (x.startswith(y) or y.startswith(x))):
                hit = i
                break
        if hit is None:
            return False
        pool.pop(hit)
    return True


def load(url: str, kind: str) -> list[dict]:
    if kind == "team":
        sql = (
            "SELECT t.id::text, t.name, coalesce(co.code,''), "
            "(SELECT count(*) FROM ops.asset a WHERE a.entity_kind='team' "
            " AND a.kind='logo' AND a.entity_id=t.entity_id) "
            "FROM core.team t LEFT JOIN core.country co ON co.id=t.country_id"
        )
    else:
        sql = (
            "SELECT c.id::text, c.name, coalesce(co.code,''), "
            "(SELECT count(*) FROM ops.asset a WHERE a.entity_kind='competition' "
            " AND a.kind='logo' AND a.entity_id=c.entity_id) "
            "FROM core.competition c LEFT JOIN core.country co ON co.id=c.country_id"
        )
    return [
        {"id": row[0], "name": row[1], "code": row[2], "logos": int(row[3] or 0)}
        for row in psql(url, sql)
    ]


def logo_identity(url: str, entity_id: str) -> str:
    """A legfrissebb logó azonosítója (storage_key vagy url) — a donorok
    összevonásához, hogy az East/West páros egy logónak számítson."""
    rows = psql(
        url,
        "SELECT coalesce(a.storage_key, a.url, '') FROM ops.asset a "
        f"WHERE a.entity_kind IN ('competition','team') AND a.kind='logo' "
        f"AND a.entity_id='{entity_id}' "
        "ORDER BY (a.storage_key IS NULL), a.captured_at DESC LIMIT 1",
    )
    return rows[0][0] if rows else entity_id


def competition_key(name: str) -> str:
    base = name
    for _ in range(4):
        stripped = GROUP_SUFFIX.sub("", base).strip()
        if stripped == base:
            break
        base = stripped
    return fold(base)


def pick_targets(rows: list[dict], kind: str, url: str) -> list[tuple[dict, dict]]:
    """(hiányos, forrás) párok — csak egyértelmű testvérnél."""
    if kind == "competition":
        groups: dict[tuple[str, str], list[dict]] = {}
        for row in rows:
            groups.setdefault((competition_key(row["name"]), family(row["code"])), []).append(row)
        pairs: list[tuple[dict, dict]] = []
        for members in groups.values():
            donors = [m for m in members if m["logos"] > 0]
            # Több donor is jó, ha ugyanazt a logót hordozza (Elite East/West).
            distinct = {logo_identity(url, m["id"]) for m in donors}
            if len(distinct) != 1:
                continue
            donor = donors[0]
            for member in members:
                if member["logos"] == 0:
                    pairs.append((member, donor))
        return pairs

    # Csapat: csak akkor, ha a név-kapcsolat egyértelmű, és a család GB vagy
    # ismeretlen — más országokban az azonos rövid név más klubot jelenthet.
    donors = [r for r in rows if r["logos"] > 0]
    by_fold: dict[str, list[dict]] = {}
    for row in donors:
        by_fold.setdefault(fold(row["name"]), []).append(row)
    pairs = []
    for row in rows:
        if row["logos"] > 0:
            continue
        fam = family(row["code"])
        if fam not in {"GB", "XX"}:
            continue
        folded = fold(row["name"])
        if not folded:
            continue
        candidates: dict[str, list[dict]] = {}
        for donor_fold, members in by_fold.items():
            if age_bucket(donor_fold) != age_bucket(folded):
                continue
            if donor_fold == folded:
                candidates[donor_fold] = members
            elif tokens_subset(folded, donor_fold) and fam in {"GB", "XX"}:
                if family(members[0]["code"]) in {"GB", "XX"}:
                    candidates[donor_fold] = members
        if len(candidates) != 1:
            continue
        members = next(iter(candidates.values()))
        pairs.append((row, members[0]))
    return pairs


def apply_pairs(url: str, kind: str, pairs: list[tuple[dict, dict]]) -> int:
    statements = []
    for missing, donor in pairs:
        kind_sql = "team" if kind == "team" else "competition"
        statements.append(
            "INSERT INTO ops.asset (id, entity_kind, entity_id, kind, url, storage_key, "
            "source, licence, licence_status, attribution, captured_at) "
            "SELECT "
            f"'{uuid.uuid4()}', '{kind_sql}', '{missing['id']}', src.kind, src.url, "
            "src.storage_key, src.source, src.licence, src.licence_status, "
            f"'testvér-másolat: {donor['name'].replace(chr(39), chr(39) * 2)}', src.captured_at "
            "FROM ops.asset src "
            f"WHERE src.entity_kind='{kind_sql}' AND src.kind='logo' "
            f"AND src.entity_id='{donor['id']}' "
            "ORDER BY (src.storage_key IS NULL), src.captured_at DESC LIMIT 1;"
        )
    if not statements:
        return 0
    script = "\n".join(statements)
    result = subprocess.run(
        ["psql", url, "-v", "ON_ERROR_STOP=1", "-At", "-c", script],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        sys.exit(f"psql hiba: {result.stderr.strip()}")
    return len(statements)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--kind", choices=["competition", "team", "all"], default="all")
    args = parser.parse_args()
    url = env("DATABASE_URL")

    kinds = ["competition", "team"] if args.kind == "all" else [args.kind]
    for kind in kinds:
        rows = load(url, kind)
        pairs = pick_targets(rows, kind, url)
        label = "verseny" if kind == "competition" else "csapat"
        print(f"{label}: {len(pairs)} másolható logó")
        for missing, donor in pairs[:25]:
            print(f"  + {missing['name']} <- {donor['name']}")
        if len(pairs) > 25:
            print(f"  … és {len(pairs) - 25} további")
        if args.apply:
            written = apply_pairs(url, kind, pairs)
            print(f"  írva: {written}")
        else:
            print("  (dry-run: nincs írás, --apply a végrehajtáshoz)")


if __name__ == "__main__":
    main()
