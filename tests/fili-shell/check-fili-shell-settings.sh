#!/bin/sh
# fili-shell settings [PAGE]: Réglages (fili-settings --pane PAGE), the shell has no settings window of its own; without
# Réglages it says what to install and opens nothing. `fili-shell lock-setup`: the window of the shell that draws the sign
# and adds a finger (a line on its pipe), which the Lock Screen pane of Réglages opens. Also `fili-shell identify`, which
# Réglages runs for Displays > Identify.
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
[ "$(ran)" = "--pane files" ] || fail "the pages the shell window had go to Réglages too (files: the pane of Casier)"
shell "$tmp/none" power 2> "$tmp/err" && fail "without Réglages, it fails"
/usr/bin/grep -q 'fili-settings' "$tmp/err" || fail "without Réglages, it names the package"
printf 'none\n' >&4
[ "$(line)" = "none" ] || fail "without Réglages, nothing is sent to the shell"
XDG_RUNTIME_DIR="$tmp/run" PATH="$tmp/none" /bin/sh "$ROOT/dotfiles/home/.local/bin/fili-shell" lock-setup
[ "$(line)" = "settings lock" ] || fail "lock-setup opens the lock screen setup window of the shell"
XDG_RUNTIME_DIR="$tmp/run" PATH="$tmp/none" /bin/sh "$ROOT/dotfiles/home/.local/bin/fili-shell" identify
[ "$(line)" = "identify" ] || fail "identify goes to the shell (the names on the screens)"
# The shell has no settings window of its own: Réglages is pinned and required by the fili-apps meta-package
[ -f "$ROOT/apps/fili-settings/upstream" ] || fail "Réglages is pinned (apps/fili-settings/upstream)"
! /usr/bin/grep -q '^DISTRO_OPTIONAL_APPS=.*fili-settings' "$ROOT/distro/distro.env" || fail "Réglages is not an optional application"
echo "ok - fili-shell settings (Réglages, its package named without it; lock-setup in the shell)"
