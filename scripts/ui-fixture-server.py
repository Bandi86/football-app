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
from datetime import datetime, timedelta, timezone
from zoneinfo import ZoneInfo


def relative_day_payload(payload: bytes) -> bytes:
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
    parser.add_argument("--search-fixture", help="opcionális globális keresési JSON")
    parser.add_argument("--player-fixture", help="opcionális játékosadatlap JSON")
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

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def do_GET(self):  # noqa: N802 - http.server API
            if self.path.startswith("/v1/day/"):
                body = relative_day_payload(payload) if args.relative_kickoffs else payload
                status = 200
            elif self.path.startswith("/v1/match/") and detail_payload is not None:
                body, status = detail_payload, 200
            elif self.path.startswith("/v1/search") and search_payload is not None:
                body, status = search_payload, 200
            elif self.path.startswith("/v1/player/") and player_payload is not None:
                body, status = player_payload, 200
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
