#!/usr/bin/env bash
# display-save against a fake niri: save, status, update, remove and reset, in a throwaway HOME
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
tool="$root/dotfiles/home/.local/bin/display-save"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home"
printf '#!/bin/sh\nif [ "$2" = output ]; then echo "$*" >>"%s/moved"; else cat "%s/outputs.json"; fi\n' "$tmp" "$tmp" >"$tmp/bin/niri"
for c in pkill notify-send; do printf '#!/bin/sh\n' >"$tmp/bin/$c"; done
printf '#!/bin/sh\nmv "$2" "%s/trashed"\n' "$tmp" >"$tmp/bin/gio"
chmod +x "$tmp"/bin/*
outputs() {
    cat >"$tmp/outputs.json" <<J
{"A-1": {"name": "A-1", "make": "Maker", "model": "Panel", "serial": "S1", "current_mode": 0,
  "modes": [{"width": 1920, "height": 1080, "refresh_rate": 60000}],
  "logical": {"x": 0, "y": 0, "width": 1920, "height": 1080, "scale": $1, "transform": "Normal"}}}
J
}
run() { HOME="$tmp/home" PATH="$tmp/bin:$PATH" python3 -I "$tool" "$@"; }
field() { run status | python3 -I -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
expect() { [ "$1" = "$2" ] || { echo "check-display-save: $3: got '$1', want '$2'" >&2; exit 1; }; }

outputs 1
expect "$(field 'd["state"]')" unsaved "before saving"
run update
expect "$(field 'len(d["profiles"])')" 0 "update never creates a profile"
run >/dev/null
expect "$(field 'd["state"]')" saved "after saving"
expect "$(field 'd["profiles"][0]["screens"][0] + "/" + str(d["profiles"][0]["current"])')" "Maker Panel/True" "listed without the serial"
outputs 1.5
expect "$(field 'd["state"]')" changed "after a change"
run update
expect "$(field 'd["state"]')" saved "after update"
file="$(field 'd["profiles"][0]["file"]')"
run remove "../$file" 2>/dev/null && { echo "check-display-save: removed outside the folder" >&2; exit 1; }
run remove "$file"
expect "$(field 'd["state"] + " " + str(len(d["profiles"]))')" "unsaved 0" "after removal"
# A file written by hand: named when it wins over the profile, listed, never removed
printf 'profile desk {\n    output "Maker Panel S1" position 0,0\n}\n' >"$tmp/home/.config/kanshi/profiles.d/10-desk.conf"
run >/dev/null
expect "$(field 'd["state"] + " " + d["manual"]')" "manual 10-desk.conf" "hand-written profile read first"
expect "$(field '[p["manual"] for p in d["profiles"]]')" "[True, False]" "hand-written file marked"
expect "$(field '[(l["name"], [(s["label"], s["x"], s["w"], s["h"]) for s in l["screens"]]) for l in d["profiles"][0]["layouts"]]')" \
    "[('desk', [('Panel', 0, 1920, 1080)])]" "layout of a line without a mode"
expect "$(field '[(l["name"], [(s["serial"], s["w"], s["h"]) for s in l["screens"]]) for l in d["profiles"][1]["layouts"]]')" \
    "[('', [('S1', $(field 'd["profiles"][1]["layouts"][0]["screens"][0]["w"]'), $(field 'd["profiles"][1]["layouts"][0]["screens"][0]["h"]'))])]" "layout of a saved profile"
printf 'profile desk {\n    output eDP-9 disable\n    output "A B SERIAL12345" mode 2560x1440@60 position 100,0 scale 2 transform 90\n}\n' >"$tmp/home/.config/kanshi/profiles.d/05-turned.conf"
expect "$(field '[(s["serial"], s["x"], s["w"], s["h"]) for s in d["profiles"][0]["layouts"][0]["screens"]]')" \
    "[('12345', 100, 720, 1280)]" "mode, scale, rotation and a disabled screen"
rm "$tmp/home/.config/kanshi/profiles.d/05-turned.conf"
run remove 10-desk.conf 2>/dev/null && { echo "check-display-save: removed a hand-written file" >&2; exit 1; }
printf 'profile other {\n    output eDP-9 disable\n}\n' >"$tmp/home/.config/kanshi/profiles.d/10-desk.conf"
expect "$(field 'd["state"]')" saved "a hand-written profile for other screens"
# Reset: the screens that are on side by side, the built-in one first, a screen that is off left alone
cat >"$tmp/outputs.json" <<J
{"HDMI-A-1": {"name": "HDMI-A-1", "logical": {"x": 0, "y": 500, "width": 2560, "height": 1440}},
 "DP-2": {"name": "DP-2", "logical": null},
 "eDP-1": {"name": "eDP-1", "logical": {"x": 2560, "y": 0, "width": 1280, "height": 800}}}
J
run reset
expect "$(tr '\n' ';' <"$tmp/moved")" "msg output eDP-1 position set 0 0;msg output HDMI-A-1 position set 1280 0;" "reset side by side"
echo "ok - display-save"
