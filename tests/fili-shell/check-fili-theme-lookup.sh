#!/bin/sh
# The shell finds the file of a named theme ([theme] base) and follows each switch: the real FiliTheme.qml, offscreen,
# with its own XDG folders. (The QML tests inject the parsed theme, they do not go through the search.)
command -v quickshell >/dev/null || { echo "ok - named theme lookup of the shell # SKIP quickshell not installed"; exit 0; }
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d) || exit 1
QS=
trap '[ -n "$QS" ] && kill "$QS" 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/shell" "$T/config/filigrane" "$T/state/filigrane" "$T/data/filigrane/themes" "$T/run"
chmod 700 "$T/run"
cp "$ROOT/dotfiles/config/quickshell/FiliTheme.qml" "$T/shell/"
cp "$ROOT"/themes/*.toml "$T/data/filigrane/themes/"
# A theme in a folder, with an ornament
mkdir "$T/data/filigrane/themes/snowy"
printf '[meta]\nname = "Snowy"\n[theme.dark]\nbackground = "#102030"\n[decor]\nbar = "decor/bar.png"\n' > "$T/data/filigrane/themes/snowy/theme.toml"
cat > "$T/shell/shell.qml" <<'Q'
import QtQuick
import Quickshell
ShellRoot {
    Connections {
        target: FiliTheme
        function onDecorChanged() { if (FiliTheme.decor.bar) console.log("DECOR " + FiliTheme.decor.bar + " .") }
    }
    Timer { interval: 100; running: true; repeat: true
        onTriggered: console.log("STATE " + FiliTheme.baseId + " " + FiliTheme.baseFound + " " + FiliTheme.nuit + " .") }
}
Q
printf '[theme]\n' > "$T/config/filigrane/theme.toml"
env -u WAYLAND_DISPLAY XDG_CONFIG_HOME="$T/config" XDG_STATE_HOME="$T/state" XDG_DATA_HOME="$T/data" \
    XDG_DATA_DIRS="$T/none" XDG_RUNTIME_DIR="$T/run" QT_QPA_PLATFORM=offscreen quickshell -p "$T/shell" > "$T/log" 2>&1 &
QS=$!
expect() { # <theme> <found> <background>
    printf '[theme]\nbase = "%s"\n' "$1" > "$T/config/filigrane/theme.new"
    mv "$T/config/filigrane/theme.new" "$T/config/filigrane/theme.toml"
    i=0
    while [ $i -lt 50 ]; do
        grep STATE "$T/log" | tail -n 1 | grep -qF "STATE $1 $2 $3 ." && return 0
        i=$((i + 1)); sleep 0.1
    done
    echo "not ok - named theme lookup of the shell: expected $1 $2 $3, got: $(grep STATE "$T/log" | tail -n 1)"
    exit 1
}
sleep 1
expect luxe true '#15110f'
expect graphite true '#1e1f22'
expect filigrane true '#1c222b'
expect contraste true '#000000'
expect nope false '#1c222b'
expect luxe true '#15110f'
expect snowy true '#102030'
expect graphite true '#1e1f22'
expect snowy true '#102030'
expect nope false '#1c222b'
# The ornaments are only ever asked in the folder of their theme (they were in every folder of the search: hundreds of
# failed loads at each switch)
want="file://$T/data/filigrane/themes/snowy/decor/bar.png ."
grep -qF "DECOR $want" "$T/log" || { echo "not ok - named theme lookup of the shell: no ornament"; exit 1; }
wrong=$(grep DECOR "$T/log" | grep -vF "DECOR $want" | head -n 1)
[ -z "$wrong" ] || { echo "not ok - named theme lookup of the shell: ornament asked elsewhere: $wrong"; exit 1; }
echo "ok - named theme lookup of the shell (switches followed, unknown theme reported)"
