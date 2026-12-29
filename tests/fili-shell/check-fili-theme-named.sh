#!/bin/sh
# Named themes (docs/themes.md): the distribution's themes pass `fili-theme check`, a bad one fails; `fili-theme use`
# writes [theme] base and regenerates foot, niri and GTK from the theme while the user's own tweaks stay on top;
# next/prev/current/list/new/reset; the event theme.changed; the resolver and a switch stay fast.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
R=$("$ROOT/tests/fili-shell/theme-resolver.sh") || { echo "not ok - named themes: no fili-theme-resolve (cargo missing?)"; exit 1; }
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
export XDG_CONFIG_HOME="$tmp/config" XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data" XDG_DATA_DIRS="$tmp/none" \
    XDG_RUNTIME_DIR="$tmp/run" FILI_THEME_RESOLVE="$R"
unset WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS
mkdir -p "$XDG_CONFIG_HOME/filigrane" "$XDG_DATA_HOME/filigrane" "$XDG_RUNTIME_DIR"
ln -s "$ROOT/themes" "$XDG_DATA_HOME/filigrane/themes"
G="$XDG_CONFIG_HOME/filigrane/theme.toml"
S="$ROOT/dotfiles/home/.local/bin/fili-theme"
# The tools fili-theme calls (fili-event) come from the repository: the CI has none installed
PATH="$ROOT/dotfiles/home/.local/bin:$PATH"
ft() { sh "$S" "$@"; }
fail() { echo "not ok - named themes: $1"; exit 1; }

# The distribution's themes are valid (format, WCAG AA contrast of each mode they draw)
for f in "$ROOT"/themes/*.toml "$ROOT"/themes/*/theme.toml; do
    [ -e "$f" ] || continue
    out=$(ft check "$f") || fail "$(basename "$f") does not pass fili-theme check: $out"
done
printf '[meta]\nmodes = ["dark"]\n[theme.dark]\nbackground = "#1c222b"\ntext = "#2a2f36"\n' > "$tmp/bad.toml"
ft check "$tmp/bad.toml" >/dev/null && fail "a theme with unreadable text passes check"

[ "$(ft current)" = filigrane ] || fail "the reference theme is not the default"
ft list | grep -q '^\* filigrane' || fail "list does not mark the theme in use"

# The user's tweak, written before the switch, must survive it
printf '# mine\n[theme.dark]\nbackground = "#101010"\n\n[window]\nheader = false\n' > "$G"
ft accent default >/dev/null
ft use graphite >/dev/null || fail "use graphite failed"
grep -q '^base = "graphite"$' "$G" || fail "use does not write [theme] base"
grep -q '^background = "#101010"$' "$G" || fail "use lost the user's tweak"
[ "$(ft current)" = graphite ] || fail "current is not graphite"
grep -q 'active-color "#8ab4f899"' "$XDG_CONFIG_HOME/niri/theme.kdl" || fail "niri does not take the theme's default accent"
grep -q '^background=1e1f22$' "$XDG_CONFIG_HOME/foot/theme.ini" || fail "foot does not take the theme's terminal"
grep -q 'theme_selected_fg_color #101010' "$XDG_CONFIG_HOME/gtk-3.0/theme.css" || fail "the user's background does not win over the theme"
W="$XDG_DATA_HOME/themes/Filigrane-graphite-dark/gtk-3.0/gtk.css"
grep -q '^.background { background-color: #101010;' "$W" || fail "no GTK3 theme in the colours in use"
grep -q 'theme_bg_color #101010' "$XDG_CONFIG_HOME/gtk-3.0/theme.css" || fail "the static GTK colours are not redefined"
ls "$XDG_RUNTIME_DIR"/fili/events/*theme.changed.json >/dev/null 2>&1 || fail "no theme.changed event"
ft accent sauge 2>/dev/null && fail "an accent of another theme is accepted"
ft use luxe >/dev/null
[ "$("$R" accents | tr '\n' ' ')" = "default argent cuivre or " ] || fail "luxe does not offer its own accents only"
ft accent argent >/dev/null || fail "an accent of the theme is refused"
grep -q 'active-color "#b8bbbe99"' "$XDG_CONFIG_HOME/niri/theme.kdl" || fail "a chosen accent does not win over the theme's"
ft use graphite >/dev/null
grep -q 'active-color "#8ab4f899"' "$XDG_CONFIG_HOME/niri/theme.kdl" || fail "choosing a theme does not bring its accent back"
# A theme changed by hand: the accent it does not offer is forgotten
printf 'argent\n' > "$XDG_STATE_HOME/filigrane/accent"
ft apply >/dev/null
[ "$(ft accent)" = default ] || fail "an accent of another theme is kept"

# The terminal of each theme uses its hues
for f in "$ROOT"/themes/*.toml "$ROOT"/themes/*/theme.toml; do
    python3 -I - "$f" <<'PY' || fail "$f: the terminal palette does not use the hues of the theme"
import sys, tomllib
t = tomllib.load(open(sys.argv[1], "rb"))
for mode in ("dark", "light"):
    h, p = t["theme"][mode], t["terminal"][mode]["palette"]
    assert p[1:7] == [h[n] for n in ("red", "green", "yellow", "blue", "magenta", "cyan")], (mode, p[1:7])
PY
done

ft use nope 2>/dev/null; [ $? = 2 ] || fail "an unknown theme is not refused"
[ "$(ft current)" = graphite ] || fail "an unknown theme changed the theme"
[ "$(ft next)" = luxe ] || fail "next does not step in id order"
[ "$(ft prev)" = graphite ] || fail "prev does not step back"

# A theme that frames the windows ([decor]): niri leaves theirs to the applications, and takes it back afterwards
ft use noel >/dev/null || fail "use noel failed"
grep -q 'match app-id="^fili-"' "$XDG_CONFIG_HOME/niri/theme.kdl" || fail "niri still frames the windows of a theme with [decor] window_frame"
for m in 'match app-id="^bar-tui$"' 'exclude app-id="^fili-(ai|photocraft|video)$"'; do
    grep -qF "$m" "$XDG_CONFIG_HOME/niri/theme.kdl" || fail "the rule of the framed windows misses $m"
done
grep -q 'geometry-corner-radius 26' "$XDG_CONFIG_HOME/niri/theme.kdl" || fail "[niri] corner_radius is not applied"
grep -A1 '^    border {' "$XDG_CONFIG_HOME/niri/theme.kdl" | grep -q 'width 4$' || fail "the outline of the windows does not take focus_ring_width"
ft use graphite >/dev/null
grep -A1 '^    border {' "$XDG_CONFIG_HOME/niri/theme.kdl" | grep -q 'width 1$' || fail "the default outline of the windows is not 1 px"
awk '/^    border \{/{b=1} b&&/^        on$/{f=1} b&&/^    \}/{exit} END{exit !f}' "$ROOT/dotfiles/config/niri/config.kdl" || fail "config.kdl does not outline the inactive windows"
grep -q 'window-rule' "$XDG_CONFIG_HOME/niri/theme.kdl" && fail "the window rules of a theme stay after it"

# A theme of the user: a copy to edit, found first, valid
p=$(ft new mine --from graphite) || fail "new failed"
[ "$p" = "$XDG_CONFIG_HOME/filigrane/themes/mine.toml" ] || fail "new wrote $p"
grep -q '^name = "mine"$' "$p" || fail "new does not rename the copy"
ft check mine >/dev/null || fail "the copy does not pass check"
ft new mine 2>/dev/null && fail "new overwrites an existing theme"
ft use mine >/dev/null || fail "use mine failed"
ft list | grep -q '^\* mine .*(yours)' || fail "list does not show the user's theme"

# Reset: the tweaks go, the theme and the window options stay
ft reset
grep -q '#101010' "$G" && fail "reset kept the tweak"
grep -q '^base = "mine"$' "$G" && grep -q '^header = false$' "$G" || fail "reset removed the theme or [window]"

# Back to the reference: no base left
ft use filigrane >/dev/null
grep -q '^base' "$G" && fail "use filigrane left a base"

# Cost: one resolution well under 50 ms, a whole switch under 500 ms (generators included)
t0=$(date +%s%N); i=0; while [ $i -lt 10 ]; do "$R" json --app fili-file >/dev/null; i=$((i + 1)); done; t1=$(date +%s%N)
[ $(((t1 - t0) / 10000000)) -lt 50 ] || fail "fili-theme-resolve takes $(((t1 - t0) / 10000000)) ms"
t0=$(date +%s%N); ft use graphite >/dev/null; t1=$(date +%s%N)
[ $(((t1 - t0) / 1000000)) -lt 500 ] || fail "a switch takes $(((t1 - t0) / 1000000)) ms"
echo "ok - named themes (check, use, next/prev, new, reset, user's tweaks on top, event, cost $(((t1 - t0) / 1000000)) ms per switch)"
