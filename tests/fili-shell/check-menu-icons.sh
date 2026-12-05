#!/bin/sh
# The single list of `menu` (Mod+Space) shows the icon of each application, as `menu apps` does; an application
# without an icon, the categories and the actions keep their glyph.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/menu-icons.XXXXXX")"
trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/.local/bin" "$T/.local/share/applications"
# Stub of the launcher: keeps the entries, picks nothing
printf '#!/bin/sh\ncat > "$HOME/entries"\n' > "$T/.local/bin/fili-shell"
chmod +x "$T/.local/bin/fili-shell"
app() { printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\n%s\n' "$1" "$2" "$3" > "$T/.local/share/applications/$2.desktop"; }
app 'Zz With Icon' zz-with 'Icon=zz-theme-icon'
app 'Zz No Icon' zz-without ''

HOME="$T" XDG_CONFIG_HOME="$T/.config" XDG_STATE_HOME="$T/state" LANG=C.UTF-8 LC_ALL= LC_MESSAGES= \
    "$ROOT/dotfiles/home/.local/bin/menu" >/dev/null

# NUL and unit separator made visible
out="$(tr '\000\037' '@%' < "$T/entries")"
tab="$(printf '\t')"
fail() { echo "not ok - menu icons: $1"; printf '%s\n' "$out" | grep -a 'Zz \|Applications' >&2; exit 1; }
printf '%s\n' "$out" | grep -aq "^Zz With Icon${tab}Zz With Icon${tab}.*@icon%zz-theme-icon\$" || fail "the icon replaces the glyph and ends the line"
line="$(printf '%s\n' "$out" | grep -a "${tab}Zz No Icon${tab}")" || fail "app without an icon missing"
case "$line" in "Zz No Icon"* | *@icon%*) fail "an app without an icon keeps its glyph" ;; esac
line="$(printf '%s\n' "$out" | grep -a "${tab}Applications ›${tab}")" || fail "category missing"
case "$line" in "Applications"* | *@icon%*) fail "a category keeps its glyph" ;; esac
echo "ok - menu: application icons in the single list"
