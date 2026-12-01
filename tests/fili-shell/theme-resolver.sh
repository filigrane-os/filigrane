#!/bin/sh
# Path of a fili-theme-resolve binary for the tests: $FILI_APPS (build in progress), ~/.local/bin, /usr/bin, else built from
# apps/fili-theme-resolve into the cache bootstrap.sh uses. Prints nothing and fails when cargo is missing.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
for d in "${FILI_APPS:-$HOME/.local/bin}" /usr/bin; do
    [ -x "$d/fili-theme-resolve" ] && { echo "$d/fili-theme-resolve"; exit 0; }
done
command -v cargo >/dev/null || exit 1
target=${XDG_CACHE_HOME:-$HOME/.cache}/filigrane-apps
CARGO_TARGET_DIR="$target" cargo build -q --release --locked --manifest-path "$ROOT/apps/fili-theme-resolve/Cargo.toml" >&2 || exit 1
echo "$target/release/fili-theme-resolve"
