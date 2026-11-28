#!/usr/bin/env python3
"""Hiányzó csapat-/versenylogók pótlása a Wikipédia pageimages API-ból.

A FotMob CDN 403-at ad, a v1 megapack pedig nem tartalmazza az összes klubot
(afrikai, dél-amerikai alsóbb ligák, Tajvan). A Wikipédia viszont ad
thumbnailt azokra a lapokra, ahol a kép szabad/licencelt.

A kliens `LogoStore`-ja a `http(s)://` URL-t közvetlenül tölti, ezért nem kell
bájtot másolni: az `ops.asset` sor `url` mezőjébe kerül a thumbnail, a
`storage_key` NULL marad.

Precizitás (inkább semmi, mint rossz logó):
  * pontos címkeresés (redirects=1), egyértelműsítő lap kizárva;
  * szezon-oldal (`2026–27 …`) kizárva;
  * keresésnél a név minden érdemi tokenje szerepeljen a címben, és a top-3
    találat közül pontosan egy ilyen legyen;
  * csak akkor ír, ha van thumbnail.

Használat:
    set -a && source "$HOME/Library/Application Support/FootballAppV2/agent/env" && set +a
    python3 scripts/import-wikipedia-logos-remote.py --kind team --days 2
    python3 scripts/import-wikipedia-logos-remote.py --kind competition --days 2 --apply
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
import uuid

API = "https://en.wikipedia.org/w/api.php"
UA = "football-app-v2-logo-importer/1.0 (local dev)"
STOP = {
    "fc", "cf", "sc", "afc", "ac", "club", "the", "and", "de", "del", "la", "cd",
    "ud", "sd", "ca", "as", "ss", "us", "fk", "sk", "bk", "if", "calcio", "cfc",
    "city", "town", "united", "sport", "sports", "team", "national",
}
GROUP_SUFFIX = re.compile(
    r"\s*[-–:]\s*(?:grp\.?|group|csoport)?\s*[a-h]\s*$"
    r"|\s*(?:[-–]\s*)?(?:qualification|selejtez[őo]|preliminary round|play[- ]?offs?)\s*$"
    r"|\s*(?:[-–]\s*)?(?:east|west|kelet|nyugat)\s*$",
    re.IGNORECASE,
)
SEASON_PAGE = re.compile(r"^\d{4}")


def env(key: str) -> str:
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
    text = re.sub(r"[^a-z0-9]+", " ", text)
    return " ".join(text.split())


def tokens(name: str) -> set[str]:
    return {t for t in fold(name).split() if len(t) >= 4 and t not in STOP and not t.isdigit()}


def api_get(params: dict[str, str], attempts: int = 4) -> dict:
    query = urllib.parse.urlencode({**params, "format": "json"})
    request = urllib.request.Request(f"{API}?{query}", headers={"User-Agent": UA})
    for attempt in range(attempts):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            if error.code == 429 and attempt < attempts - 1:
                time.sleep(5 * (attempt + 1))
                continue
            raise
    return {}


def thumbnail_for(title: str, size: int = 200) -> tuple[str, str] | None:
    data = api_get(
        {
            "action": "query",
            "prop": "pageimages|pageprops",
            "piprop": "thumbnail",
            "pithumbsize": str(size),
            "redirects": "1",
            "titles": title,
        }
    )
    pages = list(data.get("query", {}).get("pages", {}).values())
    if not pages or "missing" in pages[0]:
        return None
    page = pages[0]
    if "disambiguation" in (page.get("pageprops") or {}):
        return None
    thumb = (page.get("thumbnail") or {}).get("source")
    if not thumb:
        return None
    resolved = str(page.get("title", title))
    return thumb, "https://en.wikipedia.org/wiki/" + urllib.parse.quote(resolved.replace(" ", "_"))


def is_specific(base: str) -> bool:
    """Elég egyedi-e a név a Wikipédia-egyeztetéshez?

    A `Cup`, `Super Cup`, `Challenge Cup` típusú nevek pontos címként egy
    MÁS sporthoz/országhoz tartozó lapot adnak (pl. a rögbi Challenge Cupot),
    ezért ezeket kihagyjuk: legalább 2 érdemi token vagy 14+ karakter kell.
    """
    return len(tokens(base)) >= 2 or len(fold(base)) >= 14


def find(name: str, kind: str) -> tuple[str, str, str] | None:
    """(thumbnail, page_url, page_title) vagy None."""
    base = GROUP_SUFFIX.sub("", name).strip() if kind == "competition" else name.strip()
    if not is_specific(base):
        return None
    exact = thumbnail_for(base)
    if exact:
        return exact[0], exact[1], base
    wanted = tokens(base)
    if not wanted:
        return None
    try:
        search = api_get(
            {"action": "query", "list": "search", "srsearch": f"{base} football", "srlimit": "3"}
        )
    except urllib.error.HTTPError:
        return None
    accepted: list[str] = []
    for hit in search.get("query", {}).get("search", []):
        title = hit.get("title", "")
        if SEASON_PAGE.match(title) or "–" in title:
            continue
        if wanted <= tokens(title) or fold(base) in fold(title):
            accepted.append(title)
    if len(accepted) != 1:
        return None
    found = thumbnail_for(accepted[0])
    if not found:
        return None
    return found[0], found[1], accepted[0]


def targets(url: str, kind: str, days: int) -> list[tuple[str, str, str]]:
    if kind == "team":
        sql = (
            "SELECT DISTINCT t.entity_id::text, t.name, coalesce(co.code,'') "
            "FROM core.match m "
            "JOIN core.team t ON t.id IN (m.home_team_id, m.away_team_id) "
            "LEFT JOIN core.country co ON co.id = t.country_id "
            f"WHERE m.kickoff_at > now() - interval '{days} days' "
            "AND m.kickoff_at < now() + interval '2 days' "
            "AND NOT EXISTS (SELECT 1 FROM ops.asset a WHERE a.entity_kind='team' "
            "AND a.kind='logo' AND a.entity_id=t.entity_id) "
            "ORDER BY t.name"
        )
    else:
        sql = (
            "SELECT DISTINCT c.entity_id::text, c.name, coalesce(co.code,'') "
            "FROM core.match m JOIN core.competition c ON c.id = m.competition_id "
            "LEFT JOIN core.country co ON co.id = c.country_id "
            f"WHERE m.kickoff_at > now() - interval '{days} days' "
            "AND m.kickoff_at < now() + interval '2 days' "
            "AND NOT EXISTS (SELECT 1 FROM ops.asset a WHERE a.entity_kind='competition' "
            "AND a.kind='logo' AND a.entity_id=c.entity_id) "
            "ORDER BY c.name"
        )
    return [(row[0], row[1], row[2]) for row in psql(url, sql)]


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--kind", choices=["team", "competition", "all"], default="all")
    parser.add_argument("--days", type=int, default=2)
    parser.add_argument("--limit", type=int, default=200)
    parser.add_argument("--delay", type=float, default=1.0)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    url = env("DATABASE_URL")

    kinds = ["competition", "team"] if args.kind == "all" else [args.kind]
    for kind in kinds:
        rows = targets(url, kind, args.days)[: args.limit]
        entity_kind = "competition" if kind == "competition" else "team"
        print(f"=== {kind}: {len(rows)} logó nélküli entitás ===")
        found = 0
        statements: list[str] = []
        for entity_id, name, code in rows:
            try:
                hit = find(name, kind)
            except Exception as error:  # hálózat/parse: ne álljon meg a kör
                print(f"  ! {name}: {error}")
                hit = None
            if hit:
                thumb, page_url, page_title = hit
                found += 1
                print(f"  + {name} ({code}) -> {page_title}")
                statements.append(
                    "INSERT INTO ops.asset (id, entity_kind, entity_id, kind, url, storage_key, "
                    "source, licence, licence_status, attribution, captured_at) VALUES ("
                    f"'{uuid.uuid4()}', '{entity_kind}', '{entity_id}', 'logo', "
                    f"'{thumb.replace(chr(39), chr(39) * 2)}', NULL, 'wikipedia', "
                    f"'Wikipedia page image', 'unknown', "
                    f"'{page_url.replace(chr(39), chr(39) * 2)}', now());"
                )
            time.sleep(args.delay)
        print(f"talált logó: {found} / {len(rows)}")
        if args.apply and statements:
            result = subprocess.run(
                ["psql", url, "-v", "ON_ERROR_STOP=1", "-At", "-c", "\n".join(statements)],
                capture_output=True,
                text=True,
            )
            if result.returncode != 0:
                sys.exit(f"psql hiba: {result.stderr.strip()}")
            print(f"  írva: {len(statements)}")
        elif statements:
            print("  (dry-run: nincs írás, --apply a végrehajtáshoz)")


if __name__ == "__main__":
    main()
