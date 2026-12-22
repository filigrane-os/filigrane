#!/bin/sh
# fili-bar CLI (list, enable, disable, move, new, check, install) in an isolated config and data directory
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FB="$ROOT/dotfiles/home/.local/bin/fili-bar"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME="$T/cfg" XDG_DATA_HOME="$T/data"
mkdir -p "$XDG_CONFIG_HOME/quickshell/bar" "$XDG_CONFIG_HOME/filigrane"
cp -r "$ROOT/dotfiles/config/quickshell/bar/modules" "$XDG_CONFIG_HOME/quickshell/bar/modules"
fail=0
check() { if eval "$2"; then echo "ok - fili-bar: $1"; else echo "not ok - fili-bar: $1"; fail=1; fi; }

# The shipped fili-bar.toml keeps the default rows: an explicit list without "..." hid every other module (network,
# display, tray, application modules) on a fresh install
check "the distribution leaves the rows to the manifests" '! grep -E "^(left|right) *=" "$ROOT/dotfiles/config/filigrane/fili-bar.toml" | grep -vq "\"\.\.\.\""'
check "list shows the manifests by side and order" '"$FB" list | awk "\$2 == \"right\" { print \$1 }" | head -n 2 | tr "\n" " " | grep -q "^status tray "'
"$FB" disable clock > /dev/null
check "disable writes enabled = false" 'grep -q "^enabled = false" "$XDG_CONFIG_HOME/filigrane/fili-bar.toml" && "$FB" list | grep "^clock" | grep -q " off "'
"$FB" enable clock > /dev/null
check "enable removes it" '! grep -q "enabled" "$XDG_CONFIG_HOME/filigrane/fili-bar.toml"'
"$FB" move power left 5 > /dev/null
check "move sets side and order" '"$FB" list | grep "^power" | grep -q "left *5 "'
check "move refuses a bad side" '! "$FB" move power up 2> /dev/null'
# For Réglages (shell/settings/passerelle.toml): the modules as JSON, one place up or down, to the other side
check "list --json has every module, by side then order" '[ "$("$FB" list --json | jq length)" = "$("$FB" list | tail -n +2 | wc -l)" ] && "$FB" list --json | jq -e ".[0].id == \"power\" and .[0].on == true" > /dev/null'
first="$("$FB" list | awk '$2 == "right" { print $1 }' | head -n 1)"; second="$("$FB" list | awk '$2 == "right" { print $1 }' | sed -n 2p)"
"$FB" step "$second" -1 > /dev/null
check "step -1 swaps a module with the one above it" '[ "$("$FB" list | awk "\$2 == \"right\" { print \$1 }" | head -n 1)" = "$second" ]'
"$FB" step "$second" 1 > /dev/null
check "step 1 puts it back" '[ "$("$FB" list | awk "\$2 == \"right\" { print \$1 }" | head -n 1)" = "$first" ]'
check "step refuses a bad direction" '! "$FB" step "$first" 2 2> /dev/null'
"$FB" flip "$first" > /dev/null
check "flip moves it to the end of the other row" '[ "$("$FB" list | awk "\$2 == \"left\" { print \$1 }" | tail -n 1)" = "$first" ]'
"$FB" flip "$first" > /dev/null
"$FB" taskbar scale 140 > /dev/null
check "taskbar KEY prints its value" '[ "$("$FB" taskbar scale)" = 140 ] && [ "$("$FB" taskbar enabled)" = true ]'
"$FB" new hello > /dev/null
check "new makes a script plugin that passes check" '"$FB" check hello > /dev/null && [ -L "$XDG_CONFIG_HOME/quickshell/bar/modules/hello" ]'
"$FB" new qq --qml > /dev/null
check "new --qml makes a QML plugin that passes check" '"$FB" check qq > /dev/null'
printf 'side = "middle"\ncmd = "./nope.sh"\n' > "$T/data/filigrane/bar/plugins/hello/module.toml"
check "check fails on a bad manifest" '! "$FB" check hello > /dev/null'
R="$T/src/ext"; mkdir -p "$R"
(cd "$R" && git init -q && printf 'title = "Ext"\napi = 1\ncmd = "./e.sh"\n' > module.toml && printf '#!/bin/sh\necho "{}"\n' > e.sh && chmod +x e.sh && git add . && git -c user.name=t -c user.email=t@t commit -qm i)
check "install shows the manifest and installs nothing without --yes" '[ "$("$FB" install "$R" > /dev/null; echo $?)" = 2 ] && [ ! -e "$T/data/filigrane/bar/plugins/ext" ]'
"$FB" install "$R" --yes > /dev/null
check "install --yes clones, links and pins the commit" '[ -L "$XDG_CONFIG_HOME/quickshell/bar/modules/ext" ] && grep -q "^ext = " "$XDG_CONFIG_HOME/filigrane/bar-plugins.toml"'
rm -rf "$T/data/filigrane/bar/plugins/ext" "$XDG_CONFIG_HOME/quickshell/bar/modules/ext"
"$FB" sync > /dev/null
check "sync clones the pinned plugins again" '[ -f "$T/data/filigrane/bar/plugins/ext/module.toml" ]'
printf '[bar]\nedge = "left"   # sidebar\n' > "$XDG_CONFIG_HOME/filigrane/fili-bar.toml"
check "edge ignores an inline comment" '[ "$("$FB" edge)" = left ]'
"$FB" edge bottom > /dev/null
check "edge writes [bar] edge" '[ "$("$FB" edge)" = bottom ]'
check "edge refuses a bad value" '! "$FB" edge middle 2> /dev/null'
"$FB" screens DP-6 HDMI-A-1 > /dev/null
check "screens writes a list" '[ "$("$FB" screens)" = "[\"DP-6\", \"HDMI-A-1\"]" ]'
check "screens refuses a bad name" '! "$FB" screens "a b" 2> /dev/null'
R2="$T/src/fili-bar-pfx"; mkdir -p "$R2"
(cd "$R2" && git init -q && printf 'title = "Pfx"\napi = 1\ncmd = "./e.sh"\n' > module.toml && printf '#!/bin/sh\necho "{}"\n' > e.sh && chmod +x e.sh && git add . && git -c user.name=t -c user.email=t@t commit -qm i)
"$FB" install "$R2" --yes > /dev/null
check "install strips the fili-bar- prefix of the repository name" '[ -L "$XDG_CONFIG_HOME/quickshell/bar/modules/pfx" ]'
R3="$T/src/fili-bar-hook"; mkdir -p "$R3"
(cd "$R3" && git init -q && printf 'title = "Hook"\napi = 1\ncmd = "./e.sh"\n' > module.toml && printf '#!/bin/sh\necho "{}"\n' > e.sh && chmod +x e.sh && printf '#!/bin/sh\necho x >> "$FILI_BAR_OPTIONS.ran"\n' > install.sh && git add . && git -c user.name=t -c user.email=t@t commit -qm i)
export FILI_BAR_OPTIONS="$T/hook.toml"
check "install without --yes shows install.sh and runs nothing" '"$FB" install "$R3" 2> /dev/null | grep -q "echo x" && [ ! -e "$T/hook.toml.ran" ]'
"$FB" install "$R3" --yes > /dev/null
check "install --yes runs install.sh once" '[ "$(wc -l < "$T/hook.toml.ran")" = 1 ]'
"$FB" setup hook > /dev/null
check "setup runs install.sh again" '[ "$(wc -l < "$T/hook.toml.ran")" = 2 ]'
check "setup refuses an unknown plugin" '! "$FB" setup nope 2> /dev/null'
rm -rf "$T/data/filigrane/bar/plugins/hook"; "$FB" sync > /dev/null
check "sync runs install.sh of a plugin it clones" '[ "$(wc -l < "$T/hook.toml.ran")" = 3 ]'
unset FILI_BAR_OPTIONS
R4="$T/src/fili-bar-auto"; mkdir -p "$R4"
(cd "$R4" && git init -q && printf 'title = "Auto"\napi = 1\ncmd = "./e.sh"\nautostart = ["echo a >> $T_AUTO", "echo \\"b\\" >> $T_AUTO"]\n' > module.toml && printf '#!/bin/sh\necho "{}"\n' > e.sh && chmod +x e.sh && git add . && git -c user.name=t -c user.email=t@t commit -qm i)
"$FB" install "$R4" --yes > /dev/null
export T_AUTO="$T/auto.out" XDG_RUNTIME_DIR="$T/run"; mkdir -p "$XDG_RUNTIME_DIR"
export NIRI_SOCKET="$XDG_RUNTIME_DIR/niri.wayland-1.100.sock"
"$FB" autostart > /dev/null; sleep 0.5
check "autostart runs each command of an enabled plugin" '[ "$(sort "$T_AUTO" | tr -d "\n")" = ab ]'
"$FB" autostart > /dev/null; sleep 0.3
check "autostart runs once per session" '[ "$(wc -l < "$T_AUTO")" = 2 ]'
"$FB" disable auto > /dev/null; rm -f "$XDG_RUNTIME_DIR"/fili-bar-autostart*.done; "$FB" autostart > /dev/null; sleep 0.3
check "autostart skips a disabled plugin" '[ "$(wc -l < "$T_AUTO")" = 2 ]'
"$FB" enable auto > /dev/null; "$FB" autostart --force > /dev/null; sleep 0.5
check "autostart --force runs again" '[ "$(wc -l < "$T_AUTO")" = 4 ]'
NIRI_SOCKET="$XDG_RUNTIME_DIR/niri.wayland-1.200.sock" "$FB" autostart > /dev/null; sleep 0.5
check "autostart runs again after a niri restart in the same session" '[ "$(wc -l < "$T_AUTO")" = 6 ]'
unset T_AUTO
R5="$T/src/fili-bar-pkgs"; mkdir -p "$R5" "$T/stub"
printf '#!/bin/sh\n[ "$1" = have ]\n' > "$T/stub/xbps-query"; printf '#!/bin/sh\necho "sudo $*" >> %s\n' "$T/sudo.log" > "$T/stub/sudo"; chmod +x "$T/stub/xbps-query" "$T/stub/sudo"
(cd "$R5" && git init -q && printf 'title = "Pk"\napi = 1\ncmd = "./e.sh"\npackages = ["have", "need-a", "need-b"]\n' > module.toml && printf '#!/bin/sh\necho "{}"\n' > e.sh && chmod +x e.sh && git add . && git -c user.name=t -c user.email=t@t commit -qm i)
check "install shows the packages and only the missing ones to install" 'out="$(PATH="$T/stub:$PATH" "$FB" install "$R5" 2> /dev/null)"; echo "$out" | grep -q "packages: have need-a need-b" && echo "$out" | grep -q "to install with xbps (sudo): need-a need-b" && [ ! -e "$T/sudo.log" ]'
PATH="$T/stub:$PATH" "$FB" install "$R5" --yes > /dev/null
check "install --yes installs the missing packages with xbps" 'grep -qx "sudo xbps-install -y need-a need-b" "$T/sudo.log"'
rm -f "$T/sudo.log"; PATH="$T/stub:$PATH" "$FB" setup pkgs > /dev/null
check "setup installs the missing packages again" 'grep -qx "sudo xbps-install -y need-a need-b" "$T/sudo.log"'
R6="$T/src/fili-bar-xtra"; mkdir -p "$R6/extras/config/menu/entries.d" "$R6/extras/config/filigrane/appmenu"
printf 'Ext tool | run | true\n' > "$R6/extras/config/menu/entries.d/ext"; printf '{}\n' > "$R6/extras/config/filigrane/appmenu/ext.json"
(cd "$R6" && git init -q && printf 'title = "Ext"\napi = 1\ncmd = "./e.sh"\n' > module.toml && printf '#!/bin/sh\necho "{}"\n' > e.sh && chmod +x e.sh && git add . && git -c user.name=t -c user.email=t@t commit -qm i)
check "install lists the extras and installs nothing without --yes" 'out="$("$FB" install "$R6" 2> /dev/null)"; echo "$out" | grep -q "menu/entries.d/ext" && [ ! -e "$XDG_CONFIG_HOME/menu/entries.d/ext" ]'
mkdir -p "$XDG_CONFIG_HOME/filigrane/appmenu"; echo mine > "$XDG_CONFIG_HOME/filigrane/appmenu/ext.json"
"$FB" install "$R6" --yes > /dev/null 2>&1
check "install --yes links the extras into the config directory" '[ -L "$XDG_CONFIG_HOME/menu/entries.d/ext" ] && grep -q "Ext tool" "$XDG_CONFIG_HOME/menu/entries.d/ext"'
check "an extra never replaces a file of the user" '[ ! -L "$XDG_CONFIG_HOME/filigrane/appmenu/ext.json" ] && [ "$(cat "$XDG_CONFIG_HOME/filigrane/appmenu/ext.json")" = mine ]'
rm -f "$XDG_CONFIG_HOME/filigrane/appmenu/ext.json"; rm -rf "$T/data/filigrane/bar/plugins/xtra" "$XDG_CONFIG_HOME/menu/entries.d/ext"
"$FB" install "$R6" --yes > /dev/null 2>&1
rm -rf "$XDG_CONFIG_HOME/menu/entries.d"; "$FB" sync > /dev/null 2>&1
check "sync links the extras again" '[ -L "$XDG_CONFIG_HOME/menu/entries.d/ext" ]'
"$FB" remove xtra > /dev/null 2>&1
check "remove unlinks the extras and keeps the files of the user" '[ ! -e "$XDG_CONFIG_HOME/menu/entries.d/ext" ] && [ ! -e "$XDG_CONFIG_HOME/filigrane/appmenu/ext.json" ]'
# What the packages of the applications ship: share/filigrane/shell/fili-bar/NAME/ and appmenu/APP_ID.json
SH="$T/shell"; export FILI_SHELL_DIRS="$SH"
mkdir -p "$SH/fili-bar/shipped" "$SH/appmenu"
printf 'title = "Shipped"\napi = 1\nside = "right"\n' > "$SH/fili-bar/shipped/module.toml"
printf '{"menus":[]}\n' > "$SH/appmenu/shipped.json"
"$FB" link-system
check "link-system links a module folder and a fallback menu" '[ "$(readlink "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped")" = "$SH/fili-bar/shipped" ] && [ "$(readlink "$XDG_CONFIG_HOME/filigrane/appmenu/shipped.json")" = "$SH/appmenu/shipped.json" ]'
check "list marks it as shipped by an application" '"$FB" list | grep "^shipped" | grep -q "(app)"'
mkdir -p "$SH/fili-bar/clock"; printf 'title = "Other clock"\n' > "$SH/fili-bar/clock/module.toml"
printf '{"menus":["mine"]}\n' > "$XDG_CONFIG_HOME/filigrane/appmenu/own.json"; printf '{"menus":["shipped"]}\n' > "$SH/appmenu/own.json"
"$FB" link-system
check "link-system never replaces a module of the repository" '[ -d "$XDG_CONFIG_HOME/quickshell/bar/modules/clock" ] && [ ! -L "$XDG_CONFIG_HOME/quickshell/bar/modules/clock" ]'
check "link-system never replaces a file of the user" '[ ! -L "$XDG_CONFIG_HOME/filigrane/appmenu/own.json" ] && grep -q mine "$XDG_CONFIG_HOME/filigrane/appmenu/own.json"'
rm -rf "$SH/fili-bar/shipped" "$SH/appmenu/shipped.json"
"$FB" link-system
check "link-system forgets what a package no longer ships" '[ ! -e "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped" ] && [ ! -L "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped" ] && [ ! -L "$XDG_CONFIG_HOME/filigrane/appmenu/shipped.json" ]'
# An empty folder (what is left when the files of a module moved to a package) must not block the link of that module
mkdir -p "$SH/fili-bar/shipped2" "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped2"
printf 'title = "Shipped 2"\napi = 1\nside = "right"\n' > "$SH/fili-bar/shipped2/module.toml"
"$FB" link-system
check "link-system replaces an empty folder left in the modules" '[ "$(readlink "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped2")" = "$SH/fili-bar/shipped2" ]'
# ...but never a folder that holds something
mkdir -p "$SH/fili-bar/shipped3" "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped3"
printf 'title = "Shipped 3"\n' > "$SH/fili-bar/shipped3/module.toml"; : > "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped3/Mine.qml"
"$FB" link-system
check "link-system leaves a folder that holds files" '[ -d "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped3" ] && [ ! -L "$XDG_CONFIG_HOME/quickshell/bar/modules/shipped3" ]'
# Two shell folders (/usr/share and ~/.local/share) that ship the same module, as a package and a build from source do: the
# fallback menus of the second are linked too (checking the link of that module once left the loop on the first folder, so
# the menu of an application built from source never reached the bar)
SH2="$T/shell2"; export FILI_SHELL_DIRS="$SH:$SH2"
mkdir -p "$SH2/appmenu" "$SH2/fili-bar/shipped2"; printf '{"menus":[]}\n' > "$SH2/appmenu/second.json"
printf 'title = "Shipped 2"\napi = 1\nside = "right"\n' > "$SH2/fili-bar/shipped2/module.toml"
"$FB" link-system
check "link-system links the fallback menus of every shell folder" '[ "$(readlink "$XDG_CONFIG_HOME/filigrane/appmenu/second.json")" = "$SH2/appmenu/second.json" ]'
unset FILI_SHELL_DIRS
rm -f "$XDG_CONFIG_HOME/filigrane/fili-bar.toml"
exit "$fail"
