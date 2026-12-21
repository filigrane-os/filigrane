#!/bin/sh
# fili-shell settings [PAGE]: Réglages (fili-settings --pane PAGE) when it is installed, else the Settings window of the shell
# (a line on its pipe); the pages only the shell window has go to the shell window even with Réglages installed. Also
# `fili-shell identify`, which Réglages runs for Displays > Identify.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
fail() { echo "not ok - fili-shell settings: $1"; exit 1; }
mkdir "$tmp/run" "$tmp/app" "$tmp/none"
mkfifo "$tmp/run/fili-shell"
exec 4<>"$tmp/run/fili-shell"
printf '#!/bin/sh\necho "$*" > "%s/ran"\n' "$tmp" > "$tmp/app/fili-settings"
chmod +x "$tmp/app/fili-settings"
shell() { XDG_RUNTIME_DIR="$tmp/run" PATH="$1" /bin/sh "$ROOT/dotfiles/home/.local/bin/fili-shell" settings ${2:+"$2"}; }
line() { read -r l <&4; printf '%s' "$l"; }
ran() { r="$(/bin/cat "$tmp/ran" 2>/dev/null)"; /bin/rm -f "$tmp/ran"; printf '%s' "$r"; }

shell "$tmp/app" display
[ "$(ran)" = "--pane display" ] || fail "with Réglages, a page opens its pane"
shell "$tmp/app"
[ -e "$tmp/ran" ] && [ -z "$(ran)" ] || fail "with Réglages and no page, the window opens on its grid"
shell "$tmp/app" files
[ "$(line)" = "settings files" ] && [ -z "$(ran)" ] || fail "a page only the shell has stays in the shell window"
shell "$tmp/none" power
[ "$(line)" = "settings power" ] || fail "without Réglages, the shell window opens"
shell "$tmp/none"
[ "$(line)" = "settings" ] || fail "without Réglages and no page, the shell window opens"
XDG_RUNTIME_DIR="$tmp/run" PATH="$tmp/none" /bin/sh "$ROOT/dotfiles/home/.local/bin/fili-shell" identify
[ "$(line)" = "identify" ] || fail "identify goes to the shell (the names on the screens)"
echo "ok - fili-shell settings (Réglages when installed, the shell window without it or for its own pages)"
