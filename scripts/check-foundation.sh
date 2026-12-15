#!/usr/bin/env bash
set -euo pipefail

if ! command -v cargo >/dev/null 2>&1 && [ -f "$HOME/.cargo/env" ]; then
  . "$HOME/.cargo/env"
fi

if [ -f .env ]; then
  set -a
  . ./.env
  set +a
fi

./scripts/db-check.sh

# Napi kapu (S289): aktív match-ref olyan meccsre, amely nem létezik —
# kemény integritási hiba. A célzott parancs ugyanazt a storage-kódot hívja,
# mint a `footballctl integrity` `active_match_refs_without_match` mutatója;
# nem 0 esetén a parancs hibával áll meg, és a `set -e` miatt a kapu is.
cargo run --quiet --manifest-path rust/Cargo.toml -p footballctl -- \
  integrity-check match-refs

cd rust
cargo fmt --all --check
# A storage-integrációs tesztek közös teszt-DB-t használnak (TRUNCATE a
# test_pool elején), ezért egy szálon futnak — párhuzamosan versenyhelyzet.
cargo test -p football-domain -p football-storage -- --test-threads=1
cargo clippy -p football-domain -p football-storage --all-targets -- -D warnings
