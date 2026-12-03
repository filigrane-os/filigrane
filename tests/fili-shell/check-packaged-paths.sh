#!/bin/sh
# The applications come from packages (/usr/bin): the shell calls them through PATH (FiliTheme.tool), never from
# ~/.local/bin (FiliTheme.bin), where there is nothing once no development copy is left.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
apps=$(ls "$ROOT/apps" | while read -r a; do [ -f "$ROOT/apps/$a/upstream" ] && printf '%s|' "$a"; done)
bad=$(grep -rnE "FiliTheme\.bin \+ \"/(${apps%|})\b" "$ROOT/dotfiles/config/quickshell")
[ -z "$bad" ] || { echo "not ok - an application is called from ~/.local/bin:"; echo "$bad"; exit 1; }
echo "ok - packaged applications are called through PATH"
