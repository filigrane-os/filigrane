#!/bin/sh
# The panes the fili-shell and the pinned applications declare to Réglages (shell/settings/<id>.toml, docs/api.md
# "Settings"): each follows the format (fili-settings-lint, a copy of the one of fili-settings), and every `get` and `items`
# of the shell's own manifests answers in an isolated config (what Réglages reads).
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LINT="$ROOT/tests/fili-shell/fili-settings-lint"
OWN="$ROOT/dotfiles/home/.local/share/filigrane/shell/settings"
fail=0
check() { if eval "$2"; then echo "ok - settings manifests: $1"; else echo "not ok - settings manifests: $1"; fail=1; fi; }

check "the shell's manifests follow the format" 'python3 -I "$LINT" "$OWN"/*.toml'
all="$OWN/*.toml"
for pin in "$ROOT"/apps/*/upstream; do
    [ -f "$pin" ] || continue
    app="$(basename "$(dirname "$pin")")"
    src="$("$ROOT/scripts/upstream-dir" "$app" 2>/dev/null)" || continue
    ls "$src"/shell/settings/*.toml > /dev/null 2>&1 || continue
    all="$all $src/shell/settings/*.toml"
    check "$app: its manifests follow the format" 'python3 -I "$LINT" --app "$src"'
done
# Two manifests of one id: the user's file would win over both, one of them would be lost
check "no id is declared twice" '[ -z "$(ls $all | xargs -n1 basename | sort | uniq -d)" ]'

# What Réglages runs for the shell's own panes: each read answers, the list is JSON
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export XDG_CONFIG_HOME="$T/cfg" XDG_DATA_HOME="$T/data" PATH="$ROOT/dotfiles/home/.local/bin:$PATH"
mkdir -p "$XDG_CONFIG_HOME/quickshell/bar" "$XDG_CONFIG_HOME/filigrane"
cp -r "$ROOT/dotfiles/config/quickshell/bar/modules" "$XDG_CONFIG_HOME/quickshell/bar/modules"
for cmd in $(sed -n 's/^\(get\|items\) = "\(.*\)"$/\2/p' "$OWN"/*.toml | sort -u | tr ' ' '+'); do
    cmd="$(printf '%s' "$cmd" | tr '+' ' ')"
    # shellcheck disable=SC2086
    check "$cmd answers" '[ -n "$($cmd 2> /dev/null)" ]'
done
check "the modules are a JSON list" 'fili-bar list --json | jq -e "type == \"array\" and length > 3" > /dev/null'
exit "$fail"
