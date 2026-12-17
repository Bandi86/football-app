#!/usr/bin/env python3
"""Determinisztikus fixture HTTP-szerver az S30h automata UI-teszthez.

A tesztek nem indíthatnak saját socketet (a macOS UI-test runner sandboxja
EPERM-mel tiltja), ezért a fixture-adatot ez a folyamat szolgálja ki.

Használat: ui-fixture-server.py --port 18080 --fixture tests/fixtures/ui/loaded-day.json
"""
import argparse
import http.server
import json
import sys
import threading
import urllib.parse
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo


def relative_day_payload(payload: bytes) -> bytes:
    """A `kickoff_offset_seconds` értékeket a kérés pillanatához igazítja.

    A becsült óra tesztje így determinisztikusan kap „épp most kezdődött" és
    „jövőbeli" meccseket anélkül, hogy a fixture-t minden futás előtt át kellene
    írni.
    """
    document = json.loads(payload)
    now = datetime.now(timezone.utc)
    for match in document["matches"]:
        offset = match.pop("kickoff_offset_seconds", None)
        if offset is not None:
            kickoff = now + timedelta(seconds=offset)
            match["kickoff_at"] = kickoff.isoformat(timespec="seconds").replace("+00:00", "Z")
    document["date"] = datetime.now(ZoneInfo("Europe/Budapest")).date().isoformat()
    document["refreshed_at"] = now.isoformat(timespec="seconds").replace("+00:00", "Z")
    return json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--fixture", required=True)
    parser.add_argument("--detail-fixture", help="opcionális meccs-részletező JSON")
    parser.add_argument("--detail-map-fixture", help="UUID szerinti meccs-részletező JSON-térkép")
    parser.add_argument("--search-fixture", help="opcionális globális keresési JSON")
    parser.add_argument("--player-fixture", help="opcionális játékosadatlap JSON")
    parser.add_argument(
        "--match-micro-fixture",
        help="opcionális meccs-mikro JSON (lineups/player_stats/shots kulcsokkal)",
    )
    parser.add_argument("--team-fixture", help="opcionális csapatadatlap JSON")
    parser.add_argument("--competition-fixture", help="opcionális versenyadatlap JSON")
    parser.add_argument("--ops-status-fixture", help="opcionális üzemeltetési állapot JSON")
    parser.add_argument("--issues-fixture", help="opcionális hiányjel-listája JSON")
    parser.add_argument("--issues-next-fixture", help="opcionális következő lap JSON (cursor lapozáshoz)")
    parser.add_argument("--ops-sources-fixture", help="opcionális gazdag forrás-egészség JSON")
    parser.add_argument("--history-fixture", help="opcionális meccs-idővonal JSON")
    parser.add_argument("--notes-fixture", help="opcionális meccsjegyzetek JSON")
    parser.add_argument("--ops-summary-fixture", help="opcionális napi összefoglaló JSON")
    parser.add_argument("--markets-fixture", help="opcionális részletes odds-piacok JSON")
    parser.add_argument("--prediction-fixture", help="opcionális shadow predikció JSON")
    parser.add_argument("--ops-audit-fixture", help="opcionális globális audit JSON")
    parser.add_argument("--kittibot-day-fixture", help="opcionális Kitti Bot napi JSON")
    parser.add_argument("--kittibot-rules-fixture", help="opcionális Kitti Bot szabályok JSON")
    parser.add_argument("--kittibot-stats-fixture", help="opcionális Kitti Bot téma-statisztika JSON")
    parser.add_argument("--kittibot-overlap-fixture", help="opcionális Kitti Bot átfedés JSON")
    parser.add_argument("--relative-kickoffs", action="store_true",
                        help="a fixture kickoff_offset_seconds értékeit a kérés időpontjához igazítja")
    args = parser.parse_args()

    with open(args.fixture, "rb") as handle:
        payload = handle.read()
    json.loads(payload)

    detail_payload = None
    if args.detail_fixture:
        with open(args.detail_fixture, "rb") as handle:
            detail_payload = handle.read()
        json.loads(detail_payload)

    detail_map = {}
    if args.detail_map_fixture:
        with open(args.detail_map_fixture, "rb") as handle:
            detail_map = json.load(handle)
        if not isinstance(detail_map, dict):
            raise ValueError("--detail-map-fixture must contain a JSON object")

    search_payload = None
    if args.search_fixture:
        with open(args.search_fixture, "rb") as handle:
            search_payload = handle.read()
        json.loads(search_payload)

    player_payload = None
    if args.player_fixture:
        with open(args.player_fixture, "rb") as handle:
            player_payload = handle.read()
        json.loads(player_payload)

    def read_fixture(path):
        if not path:
            return None
        with open(path, "rb") as handle:
            content = handle.read()
        json.loads(content)
        return content

    micro_payload = read_fixture(args.match_micro_fixture)
    ops_status_payload = read_fixture(args.ops_status_fixture)
    issues_payload = read_fixture(args.issues_fixture)
    issues_next_payload = read_fixture(args.issues_next_fixture)
    ops_sources_payload = read_fixture(args.ops_sources_fixture)
    history_payload = read_fixture(args.history_fixture)
    notes_payload = read_fixture(args.notes_fixture)
    summary_payload = read_fixture(args.ops_summary_fixture)
    audit_payload = read_fixture(args.ops_audit_fixture)
    team_payload = read_fixture(args.team_fixture)
    competition_payload = read_fixture(args.competition_fixture)
    markets_payload = read_fixture(args.markets_fixture)
    prediction_payload = read_fixture(args.prediction_fixture)
    kittibot_day_payload = read_fixture(args.kittibot_day_fixture)
    kittibot_rules_payload = read_fixture(args.kittibot_rules_fixture)
    kittibot_stats_payload = read_fixture(args.kittibot_stats_fixture)
    kittibot_overlap_payload = read_fixture(args.kittibot_overlap_fixture)

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_GET(self):  # noqa: N802 - http.server API
            path = self.path.split("?", 1)[0]
            if path.startswith("/v1/day/"):
                body = relative_day_payload(payload) if args.relative_kickoffs else payload
                status = 200
            elif path == "/v1/ops/status" and ops_status_payload is not None:
                body, status = ops_status_payload, 200
            elif path == "/v1/ops/sources" and ops_sources_payload is not None:
                body, status = ops_sources_payload, 200
            elif path == "/v1/issues" and issues_payload is not None:
                query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
                if query.get("cursor") and issues_next_payload is not None:
                    body, status = issues_next_payload, 200
                elif any(key in query for key in ("q", "code", "severity", "subject_kind")) and issues_payload is not None:
                    document = json.loads(issues_payload)
                    items = document.get("issues", [])
                    q = (query.get("q") or [""])[0].strip().lower()
                    code = (query.get("code") or [""])[0]
                    severity = (query.get("severity") or [""])[0]
                    kind = (query.get("subject_kind") or [""])[0]

                    def matches(item):
                        if code and item.get("code") != code:
                            return False
                        if severity and item.get("severity") != severity:
                            return False
                        if kind and item.get("subject_kind") != kind:
                            return False
                        if q:
                            haystack = " ".join([
                                str(item.get("subject_label") or ""),
                                str(item.get("code") or ""),
                            ]).lower()
                            if q not in haystack:
                                return False
                        return True

                    filtered = [item for item in items if matches(item)]
                    document["issues"] = filtered
                    document["count"] = len(filtered)
                    document["total"] = len(filtered)
                    document["has_more"] = False
                    document["next_cursor"] = None

                    def facet(key):
                        counts = {}
                        for item in filtered:
                            value = str(item.get(key) or "")
                            counts[value] = counts.get(value, 0) + 1
                        return [{"key": k, "count": v} for k, v in sorted(counts.items())]

                    document["facets"] = {
                        "by_code": facet("code"),
                        "by_severity": facet("severity"),
                        "by_source": facet("source"),
                    }
                    body = json.dumps(document, ensure_ascii=False).encode("utf-8")
                    status = 200
                else:
                    body, status = issues_payload, 200
            elif path == "/v1/ops/summary" and summary_payload is not None:
                body, status = summary_payload, 200
            elif path == "/v1/ops/audit" and audit_payload is not None:
                body, status = audit_payload, 200
            elif path.endswith("/history") and path.startswith("/v1/match/") and history_payload is not None:
                body, status = history_payload, 200
            elif path.endswith("/notes") and path.startswith("/v1/match/") and notes_payload is not None:
                body, status = notes_payload, 200
            elif path.endswith("/markets") and path.startswith("/v1/match/") and markets_payload is not None:
                body, status = markets_payload, 200
            elif path.endswith("/prediction") and path.startswith("/v1/match/") and prediction_payload is not None:
                body, status = prediction_payload, 200
            elif micro_payload is not None and path.startswith("/v1/match/") and any(
                path.endswith(suffix) for suffix in ("/lineups", "/player-stats", "/shots")
            ):
                key = path.rsplit("/", 1)[-1]
                key = "player_stats" if key == "player-stats" else key
                document = json.loads(micro_payload)
                body = json.dumps(document[key], ensure_ascii=False).encode("utf-8")
                status = 200
            elif path.startswith("/v1/match/"):
                match_id = path.removeprefix("/v1/match/").lower()
                if match_id in detail_map:
                    body = json.dumps(detail_map[match_id], ensure_ascii=False).encode("utf-8")
                    status = 200
                elif detail_payload is not None:
                    body, status = detail_payload, 200
                else:
                    body, status = b'{"error":"not found"}', 404
            elif self.path.startswith("/v1/search") and search_payload is not None:
                body, status = search_payload, 200
            elif self.path.startswith("/v1/player/") and player_payload is not None:
                body, status = player_payload, 200
            elif path.startswith("/v1/team/") and team_payload is not None:
                body, status = team_payload, 200
            elif path.startswith("/v1/competition/") and competition_payload is not None:
                body, status = competition_payload, 200
            elif path.startswith("/v1/kittibot/day/") and kittibot_day_payload is not None:
                body, status = kittibot_day_payload, 200
            elif path == "/v1/kittibot/rules" and kittibot_rules_payload is not None:
                body, status = kittibot_rules_payload, 200
            elif path == "/v1/kittibot/stats" and kittibot_stats_payload is not None:
                body, status = kittibot_stats_payload, 200
            elif path == "/v1/kittibot/theme-overlap" and kittibot_overlap_payload is not None:
                body, status = kittibot_overlap_payload, 200
            elif self.path == "/v1/health":
                body, status = b'{"status":"ok","service":"footballd"}', 200
            else:
                body, status = b'{"error":"not found"}', 404
            self.send_response(status)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, fmt, *args):  # csendes napló
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"ui-fixture-server listening on 127.0.0.1:{args.port}", flush=True)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        threading.Event().wait()
    except KeyboardInterrupt:
        pass
    finally:
        server.shutdown()
    return 0


if __name__ == "__main__":
    sys.exit(main())
