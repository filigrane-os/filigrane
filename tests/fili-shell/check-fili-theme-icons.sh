#!/bin/sh
# fili-theme icons: writes [icons] apps in theme.toml and runs fili-app-icons (a stub here, its drawing has its own cargo
# tests); in "theme" the icons are drawn again at each change of mode.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
export XDG_CONFIG_HOME="$tmp/config" XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data" XDG_DATA_DIRS="$tmp/none"
R=$("$ROOT/tests/fili-shell/theme-resolver.sh" 2>/dev/null) && export FILI_THEME_RESOLVE="$R"
unset WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
fail() { echo "not ok - fili-theme icons: $1"; exit 1; }
printf '#!/bin/sh\necho "$*" >> "%s/calls"\n' "$tmp" > "$tmp/fili-app-icons"
chmod +x "$tmp/fili-app-icons"
export FILI_APP_ICONS="$tmp/fili-app-icons"
theme() { sh "$ROOT/dotfiles/home/.local/bin/fili-theme" "$@"; }
# The redraw after a change of mode runs in the background
called() { for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q -- "$1" "$tmp/calls" 2>/dev/null && return 0; sleep 0.1; done; return 1; }

[ "$(theme icons)" = original ] || fail "not original by default"
theme icons theme || fail "icons theme failed"
[ "$(theme icons)" = theme ] || fail "setting not written"
called '^generate --mode dark ' || fail "icons not drawn"
theme light >/dev/null || fail "light failed"
called '^generate --mode light ' || fail "icons do not follow the mode"
theme icons original || fail "icons original failed"
[ "$(theme icons)" = original ] || fail "setting not removed"
called '^clear$' || fail "themed icons not cleared"
: > "$tmp/calls"
theme dark >/dev/null || fail "dark failed"
sleep 0.3
[ ! -s "$tmp/calls" ] || fail "drawn although the original icons are chosen"
echo "ok - fili-theme icons (setting, redraw on a change of mode)"
