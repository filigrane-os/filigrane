#!/bin/sh
# fili-workspace against a fake niri: never to an empty workspace nor to "minimized".
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/niri" <<'EOF'
#!/bin/sh
case "$*" in
    "msg -j workspaces") cat "$T/ws" ;;
    "msg -j focused-window") cat "$T/win" ;;
    "msg action focus-window-"*) [ -f "$T/below" ] && echo '{"id":2}' > "$T/win"; : ;;
    "msg action "*) shift 2; echo "$*" >> "$T/log" ;;
esac
EOF
chmod +x "$T/niri"
export T PATH="$T:$PATH"
fail=0
one() { printf '{"idx":%s,"name":%s,"output":"%s","is_focused":%s,"active_window_id":%s}' "$@"; }
state() { # focused idx, output of the last workspace
    f() { [ "$1" = "$at" ] && echo true || echo false; }
    at="$1"
    echo "[$(one 1 '"minimized"' A "$(f 1)" null),$(one 2 '"1"' A "$(f 2)" 1),$(one 3 '"2"' A "$(f 3)" 3),$(one 4 null "${2:-A}" "$(f 4)" null)]" > "$T/ws"
}
check() { # label, expected actions, arguments
    label="$1"; want="$2"; shift 2
    echo '{"id":1}' > "$T/win"; : > "$T/log"
    "$ROOT/dotfiles/home/.local/bin/fili-workspace" "$@"
    got="$(cat "$T/log")"
    [ "$got" = "$want" ] || { echo "not ok - fili-workspace: $label (got '$got')"; fail=1; }
}
state 2; check "down goes to the next one in use" "focus-workspace 3" down
state 3; check "down stops before the empty one at the bottom" "" down
state 2; check "up does not reach minimized" "" up
state 3; check "up goes to the previous one" "focus-workspace 2" up window
touch "$T/below"; state 2; check "a window below in the column comes first" "" down window; rm "$T/below"
state 2 B; check "several screens: minimized still skipped" "" up
exit $fail
