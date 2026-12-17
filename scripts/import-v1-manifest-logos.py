#!/usr/bin/env python3
"""Hiányzó csapatlogók importja a v1 assets-manifest JSON-ekből (pontos név).

A v1 adatbázis (football_app) nélkül is elérhető a v1 megapack és manifest
leltár: a fájlok a ../football-app/dist alatt vannak. Illesztés csak ékezet-
és zajszó-foldolt pontos névvel, azonos korosztály-jelöléssel; ha a v2-ben
ugyanaz a név több aktív csapaton él, csak ország-egyezés esetén fogadunk el.
Alapból dry-run.
"""
from __future__ import annotations
import argparse, hashlib, json, os, re, subprocess, sys, unicodedata, uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT.parent / "football-app" / "dist"
MANIFESTS = [
    ROOT.parent / "football-app" / "assets-manifest" / "manifest.json",
    ROOT.parent / "football-app" / "assets-manifest" / "megapack-tcm26.json",
]
LEAGUE_MANIFEST = ROOT.parent / "football-app" / "assets-manifest" / "league-logos.json"
NOISE = re.compile(r"\b(fc|cf|sc|afc|ac|as|ss|us|ca|fk|sk|bk|if|club|calcio|cfc|cd|ud|sd)\b")
AGE = re.compile(r"\b(u\s?\d{2}|reserves?|youth)\b")

def fold(name: str) -> str:
    text = unicodedata.normalize("NFKD", name or "")
    text = "".join(ch for ch in text if not unicodedata.combining(ch)).lower()
    text = text.replace("&", " and ")
    text = re.sub(r"[^a-z0-9]+", " ", text)
    return " ".join(NOISE.sub(" ", text).split())

def age_bucket(folded: str) -> str:
    return " ".join(m.group(0).replace(" ", "") for m in AGE.finditer(folded))

def psql(url: str, sql: str) -> list[list[str]]:
    out = subprocess.run(["psql", url, "-tAF", "\t", "-c", sql], capture_output=True, text=True, check=True).stdout
    return [line.split("\t") for line in out.split("\n") if line.strip()]

def import_competitions(url: str, dry_run: bool) -> int:
    if not LEAGUE_MANIFEST.exists():
        print("hiányzó league manifest:", LEAGUE_MANIFEST, file=sys.stderr)
        return 0
    rows = psql(url, "SELECT c.entity_id::text, c.name, EXISTS (SELECT 1 FROM ops.asset a WHERE a.entity_kind='competition' AND a.kind='logo' AND a.entity_id=c.entity_id) FROM core.competition c")
    by: dict[str, list[dict]] = {}
    for cid, name, has in rows:
        by.setdefault(fold(name), []).append({"id": cid, "name": name, "has": has == "t"})
    d = json.load(open(LEAGUE_MANIFEST))
    candidates = []
    for key, v in d.items():
        rel = v.get("path") or ""
        src = DIST / rel
        if not src.is_file():
            continue
        matches = by.get(fold(v.get("core_name") or "")) or []
        if len(matches) == 1 and not matches[0]["has"]:
            candidates.append((matches[0], src, v.get("source") or "league-logos", key))
    print(f"versenyjelölt: {len(candidates)}")
    for t, src, source, key in candidates[:15]:
        print(" ", t["name"], "->", src.relative_to(DIST))
    if dry_run or not candidates:
        return 0
    agent_root = Path.home() / "Library" / "Application Support" / "FootballAppV2" / "agent" / "data" / "raw"
    repo_root = ROOT / "data" / "raw"
    statements = []
    for t, src, source, key in candidates:
        data = src.read_bytes()
        sha = hashlib.sha256(data).hexdigest()
        ext = src.suffix.lower() or ".webp"
        rel = Path("assets") / sha[:2] / sha[2:4] / (sha + ext)
        for base in (agent_root, repo_root):
            dst = base / rel
            if not dst.exists():
                dst.parent.mkdir(parents=True, exist_ok=True)
                dst.write_bytes(data)
        attribution = f"v1 league manifest ({source}); licence unknown"
        statements.append(
            "INSERT INTO ops.asset (id, entity_kind, entity_id, kind, storage_key, url, source, licence, licence_status, attribution, captured_at) VALUES ("
            f"'{uuid.uuid4()}', 'competition', '{t['id']}', 'logo', '{rel.as_posix()}', '/v1/asset/{rel.as_posix()}', 'v1-league-manifest', 'v1 legacy asset', 'unknown', "
            f"'{attribution.replace(chr(39), chr(39)*2)}', now());"
        )
    with open("/tmp/v1_league_logos.sql", "w") as fh:
        fh.write("\n".join(statements))
    subprocess.run(["psql", url, "-v", "ON_ERROR_STOP=1", "-At", "-f", "/tmp/v1_league_logos.sql"], check=True)
    print("kész; írt versenylogó:", len(statements))
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    args = ap.parse_args()
    url = os.environ.get("DATABASE_URL")
    if not url:
        print("DATABASE_URL hiányzik", file=sys.stderr); return 2
    rows = psql(url, "SELECT t.id::text, t.name, coalesce(c.code,''), coalesce(c.name,''), "
                     "EXISTS (SELECT 1 FROM ops.asset a WHERE a.entity_kind='team' AND a.kind='logo' AND a.entity_id=t.id) "
                     "FROM core.team t LEFT JOIN core.country c ON c.id=t.country_id WHERE t.active")
    teams = []
    for tid, name, code, cname, has_logo in rows:
        teams.append({"id": tid, "name": name, "code": code, "cname": cname, "fold": fold(name), "age": age_bucket(fold(name)), "has": has_logo == "t"})
    by_name: dict[str, list[dict]] = {}
    for t in teams:
        by_name.setdefault(t["fold"], []).append(t)
    candidates = []
    seen = set()
    seen_team = set()
    for path in MANIFESTS:
        if not path.exists():
            print("hiányzó manifest:", path, file=sys.stderr); continue
        d = json.load(open(path))
        for key, v in d.items():
            if not (key.startswith("team|") or key.startswith("nation|")):
                continue
            names = {v.get("core_name"), v.get("sofascore_name")}
            rel = v.get("path") or ""
            src = DIST / rel
            if not src.is_file():
                continue
            country = (v.get("country") or "").strip()
            for nm in names:
                if not nm:
                    continue
                f = fold(nm)
                matches = by_name.get(f) or []
                if age_bucket(f) != (age_bucket(matches[0]["fold"]) if len(matches) == 1 else age_bucket(f)):
                    continue
                if country:
                    matches = [t for t in matches if fold(t["cname"]) == fold(country)]
                elif len(matches) != 1:
                    # ország nélkül csak akkor biztonságos, ha összesen egy aktív csapat viseli a nevet
                    if len(matches) != 1:
                        continue
                if len(matches) != 1:
                    continue
                t = matches[0]
                if t["has"] or t["id"] in seen_team:
                    continue
                seen_team.add(t["id"])
                candidates.append((t, src, v.get("source") or path.stem, key))
    if args.limit:
        candidates = candidates[:args.limit]
    print(f"v2 aktív csapat: {len(teams)}, logó nélküli: {sum(1 for t in teams if not t['has'])}, jelölt: {len(candidates)}")
    for t, src, source, key in candidates[:15]:
        print(" ", t["name"], "->", src.relative_to(DIST))
    if args.dry_run:
        return 0
    agent_root = Path.home() / "Library" / "Application Support" / "FootballAppV2" / "agent" / "data" / "raw"
    repo_root = ROOT / "data" / "raw"
    statements = []
    for t, src, source, key in candidates:
        data = src.read_bytes()
        sha = hashlib.sha256(data).hexdigest()
        rel = Path("assets") / sha[:2] / sha[2:4] / (sha + ".webp")
        for base in (agent_root, repo_root):
            dst = base / rel
            if not dst.exists():
                dst.parent.mkdir(parents=True, exist_ok=True)
                dst.write_bytes(data)
        attribution = f"v1 megapack/assets manifest ({source}); licence unknown"
        statements.append(
            "INSERT INTO ops.asset (id, entity_kind, entity_id, kind, storage_key, url, source, licence, licence_status, attribution, captured_at) VALUES ("
            f"'{uuid.uuid4()}', 'team', '{t['id']}', 'logo', '{rel.as_posix()}', '/v1/asset/{rel.as_posix()}', 'v1-megapack', 'v1 legacy asset', 'unknown', "
            f"'{attribution.replace(chr(39), chr(39)*2)}', now());"
        )
    if statements:
        with open("/tmp/v1_manifest_logos.sql", "w") as fh:
            fh.write("\n".join(statements))
        subprocess.run(["psql", url, "-v", "ON_ERROR_STOP=1", "-At", "-f", "/tmp/v1_manifest_logos.sql"], check=True)
    print("kész; írt logó:", len(statements))
    return import_competitions(url, args.dry_run)

if __name__ == "__main__":
    sys.exit(main())
