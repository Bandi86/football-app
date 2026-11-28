#!/usr/bin/env python3
"""Verseny-logók pótlása a Wikipédia API-ból (URL-referencia).

A FotMob `leaguelogo` CDN 403-at ad (S-forrás kiesett), ezért a hiányzó
verseny-logókhoz a Wikipédia oldalképét (`prop=pageimages`) használjuk: a
`thumb.wikimedia.org` képet URL-ként írjuk az `ops.asset` táblába (a v1 is
Wikimedia-képeket használt csapatokhoz).

Illesztés: a verseny nevére keresünk (`list=search`), és csak akkor fogadunk
el találatot, ha a cikk címe megoszt egy legalább 4 karakteres, ékezet nélküli
tokenet a verseny nevével — így nem kerül rossz logó egy ligára.

Használat:
    python3 scripts/import-wikipedia-competition-logos.py                 # dry-run
    python3 scripts/import-wikipedia-competition-logos.py --apply --days 7
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
import re
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

API = "https://en.wikipedia.org/w/api.php"
UA = "football-app-v2-logo-importer/1.0 (local development; contact: owner)"
THUMB_SIZE = 200
MIN_TOKEN = 4

STOPWORDS = {
    "the", "and", "cup", "copa", "league", "liga", "division", "primera",
    "serie", "premier", "super", "stage", "group", "round", "final", "playoff",
    "play", "off", "play-off", "qualification", "championship", "trophy",
}


def fold(text: str) -> str:
    normalized = unicodedata.normalize("NFKD", text)
    stripped = "".join(c for c in normalized if not unicodedata.combining(c))
    return "".join(c.lower() if (c.isalnum() or c.isspace()) else " " for c in stripped)


def tokens(text: str) -> set[str]:
    return {t for t in fold(text).split() if len(t) >= MIN_TOKEN and t not in STOPWORDS}


def psql(dsn: str, sql: str) -> list[list[str]]:
    result = subprocess.run(
        ["psql", dsn, "-tAF", "\t", "-c", sql], capture_output=True, text=True, check=True
    )
    # Csak valódi sorvégre bontunk (a splitlines() a nevekben levő vezérlő
    # karakterekre is vágna, pl. form feed).
    return [line.split("\t") for line in result.stdout.split("\n") if line.strip()]


def api_get(params: dict[str, str], attempts: int = 4) -> dict:
    query = urllib.parse.urlencode({**params, "format": "json"})
    request = urllib.request.Request(f"{API}?{query}", headers={"User-Agent": UA})
    for attempt in range(attempts):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            # A Wikipédia a gyors kéréseket 429-cel bünteti: hátrálunk és újra.
            if error.code == 429 and attempt < attempts - 1:
                time.sleep(5 * (attempt + 1))
                continue
            raise


GROUP_SUFFIX = re.compile(r"\s*[-–:]\s*(?:grp\.?\s*)?[A-H]$|\s*[-–]\s*(?:group|csoport)\s+[A-H]$", re.IGNORECASE)
SEASON_PAGE = re.compile(r"^\d{4}")


def is_season_page(title: str) -> bool:
    """Szezon-cikk (pl. `2026–27 Serie B`): nem a verseny főlapja, kihagyjuk."""
    return bool(SEASON_PAGE.match(title)) or "–" in title


def find_logo(name: str) -> tuple[str, str] | None:
    """(thumbnail_url, page_url) vagy None.

    Csak egyértelmű találatot fogadunk el: a verseny nevének minden érdemi
    tokenje szerepel a cikk címében (vagy a teljes név részszöveg), ÉS a
    top-3 találat közül pontosan egy ilyen van. Így nem kerül rossz logó.
    """
    base = GROUP_SUFFIX.sub("", name).strip()
    # 1) Pontos címkeresés: a verseny neve gyakran maga a szócikk címe
    #    („AFC Champions League Two”). Csak akkor, ha a név egyedi a DB-ben
    #    (a hívó szűri) és nem egyértelműsítő lap.
    exact = api_get(
        {
            "action": "query",
            "prop": "pageimages|pageprops",
            "piprop": "thumbnail",
            "pithumbsize": str(THUMB_SIZE),
            "redirects": "1",
            "titles": base,
        }
    )
    exact_pages = list(exact.get("query", {}).get("pages", {}).values())
    if exact_pages and "missing" not in exact_pages[0]:
        page = exact_pages[0]
        props = page.get("pageprops") or {}
        thumb = page.get("thumbnail", {}).get("source")
        if thumb and "disambiguation" not in props:
            page_url = "https://en.wikipedia.org/wiki/" + urllib.parse.quote(
                str(page.get("title", base)).replace(" ", "_")
            )
            return thumb, page_url

    wanted = tokens(base)
    if not wanted:
        # Csak generikus szavakból álló név („Serie B”, „A-League”): kihagyjuk.
        return None
    search = api_get(
        {
            "action": "query",
            "list": "search",
            "srsearch": f"{base} football",
            "srlimit": "3",
        }
    )
    accepted: list[str] = []
    for hit in search.get("query", {}).get("search", []):
        title = hit.get("title", "")
        if is_season_page(title):
            continue
        if not (wanted <= tokens(title) or fold(base) in fold(title)):
            continue
        accepted.append(title)
    if len(accepted) != 1:
        return None
    for title in accepted:
        page = api_get(
            {
                "action": "query",
                "prop": "pageimages",
                "piprop": "thumbnail",
                "pithumbsize": str(THUMB_SIZE),
                "titles": title,
            }
        )
        pages = list(page.get("query", {}).get("pages", {}).values())
        if not pages:
            continue
        thumb = pages[0].get("thumbnail", {}).get("source")
        if thumb:
            page_url = "https://en.wikipedia.org/wiki/" + urllib.parse.quote(title.replace(" ", "_"))
            return thumb, page_url
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--days", type=int, default=7)
    parser.add_argument("--limit", type=int, default=200)
    parser.add_argument("--delay", type=float, default=1.2)
    args = parser.parse_args()

    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        print("DATABASE_URL hiányzik", file=sys.stderr)
        return 2

    rows = psql(
        dsn,
        f"""SELECT c.entity_id, c.name
              FROM core.competition c
             WHERE NOT EXISTS (
                       SELECT 1 FROM ops.asset a
                        WHERE a.entity_kind = 'competition' AND a.kind = 'logo'
                          AND a.entity_id = c.entity_id)
               AND EXISTS (
                       SELECT 1 FROM core.match m
                        WHERE m.competition_id = c.id
                          AND m.kickoff_at > now() - interval '{args.days} days')
               -- Csak egyedi nevű versenyek: azonos nevű, más országú ligánál
               -- a Wikipédia-főlap rossz logót adna.
               AND (SELECT count(*) FROM core.competition c2 WHERE c2.name = c.name) = 1
             ORDER BY c.name
             LIMIT {args.limit}""",
    )
    print(f"logó nélküli verseny az elmúlt {args.days} napból: {len(rows)}")

    found: list[tuple[str, str, str, str]] = []
    for entity_id, name in rows:
        try:
            hit = find_logo(name)
        except Exception as error:  # hálózati hiba: kihagyjuk, nem állunk meg
            print(f"  ! {name}: {error}", file=sys.stderr)
            continue
        if hit:
            thumb, page_url = hit
            found.append((entity_id, name, thumb, page_url))
            print(f"  + {name} → {page_url}")
        time.sleep(args.delay)

    print(f"talált logó: {len(found)} / {len(rows)}")
    if not args.apply or not found:
        if found and not args.apply:
            print("dry-run: nincs írás (--apply a végrehajtáshoz)")
        return 0

    def esc(value: str) -> str:
        return value.replace("'", "''")

    values = ",\n".join(
        "("
        f"gen_random_uuid(),'competition','{entity_id}','logo',NULL,"
        f"'{esc(thumb)}','wikipedia','wikimedia','unknown',"
        f"'{esc(page_url)}',now())"
        for entity_id, _name, thumb, page_url in found
    )
    psql(
        dsn,
        "INSERT INTO ops.asset (id, entity_kind, entity_id, kind, storage_key, url, "
        "source, licence, licence_status, attribution, captured_at) VALUES "
        + values
        + " ON CONFLICT DO NOTHING",
    )
    total = psql(
        dsn,
        "SELECT count(*) FROM ops.asset WHERE entity_kind='competition' AND kind='logo'",
    )
    print(f"kész; verseny-logo asset sorok: {total[0][0]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
