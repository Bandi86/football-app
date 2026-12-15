#!/usr/bin/env bash
set -euo pipefail

# A Swift-teszthez teljes Xcode kell (XCTest modul); a sima CommandLineTools
# nem tartalmazza. Ha a xcode-select CLT-re mutat, de van /Applications/Xcode*.app,
# a script a DEVELOPER_DIR-t állítja be anélkül, hogy a gépi beállítást módosítaná.
if [ -z "${DEVELOPER_DIR:-}" ]; then
  developer_dir="$(xcode-select -p 2>/dev/null || true)"
  if [[ "$developer_dir" != *".app/Contents/Developer" ]]; then
    candidate="$(find /Applications -maxdepth 1 -name 'Xcode*.app' -type d | sort | tail -1 || true)"
    if [ -n "$candidate" ] && [ -d "$candidate/Contents/Developer" ]; then
      export DEVELOPER_DIR="$candidate/Contents/Developer"
    fi
  fi
fi

if [ -z "${DEVELOPER_DIR:-}" ] && [[ "$(xcode-select -p 2>/dev/null || true)" != *".app/Contents/Developer" ]]; then
  printf 'HIBA: a Swift-teszthez teljes Xcode kell (xcode-select -s /Applications/Xcode.app/Contents/Developer).\n' >&2
  exit 1
fi

swift test --package-path apps/FootballAppCore "$@"
