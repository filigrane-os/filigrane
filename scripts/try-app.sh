#!/usr/bin/env bash
# Build an application of a working copy and open it in the session, to be tried before it is released.
#
#   scripts/try-app.sh [--keep] APP [DIR]
#
# APP: fili-file, fili-mail... DIR: the working copy (default $FILI_PROJECTS/APP, $FILI_PROJECTS being ~/Projects).
# The windows of the running version are asked to close first, since the applications are single-instance and a second one
# would only hand over to the first; --keep leaves them. Those of the terminal (fili-term) are never closed: they hold
# running programs. The QML of the fili-ui kit is the one of the pinned crate (FILI_UI overrides it). Log:
# ~/.local/state/filigrane/try/APP.log
set -euo pipefail

keep=0
[ "${1:-}" = --keep ] && { keep=1; shift; }
app="${1:?usage: try-app.sh [--keep] APP [DIR]}"
dir="$(cd "${2:-${FILI_PROJECTS:-$HOME/Projects}/$app}" && pwd)"
[ "$app" = fili-term ] && keep=1
export QMAKE="${QMAKE:-/usr/lib/qt6/bin/qmake6}"
cd "$dir"

# Conversations runs its debug build, next to its connectors; the others their fast profile
if sed -n '/^run:/,/^$/p' Makefile | grep -q 'target/debug'; then make build; else make dev; fi

if [ "$keep" = 0 ] && command -v niri >/dev/null 2>&1; then
    niri msg -j windows | python3 -I -c 'import json, sys
for w in json.load(sys.stdin):
    if w.get("app_id") == sys.argv[1]:
        print(w["id"])' "$app" | while read -r id; do niri msg action close-window --id "$id"; done
    sleep 1
fi

if [ -z "${FILI_UI:-}" ]; then
    kit="$(cargo metadata --format-version 1 --locked 2>/dev/null | python3 -I -c 'import json, os, sys
print(next((os.path.dirname(p["manifest_path"]) for p in json.load(sys.stdin)["packages"] if p["name"] == "fili-ui"), ""))' || true)"
    [ -z "$kit" ] || export FILI_UI="$kit"
fi

log="${XDG_STATE_HOME:-$HOME/.local/state}/filigrane/try/$app.log"
mkdir -p "$(dirname "$log")"
setsid -f make run >"$log" 2>&1 </dev/null
sleep 4

errors="$(grep -E 'TypeError|ReferenceError|SyntaxError|is not a function|Cannot assign|is not installed|panicked' "$log" || true)"
if ! pgrep -f "target/(fast|debug)/$app( |\$)" >/dev/null; then
    echo "not running: it stopped, or handed over to an instance that was already there (log: $log)" >&2
    exit 1
fi
echo "running from $dir (log: $log)"
[ -z "$errors" ] || { echo "errors in the log:"; printf '%s\n' "$errors" | head -10; exit 1; }
