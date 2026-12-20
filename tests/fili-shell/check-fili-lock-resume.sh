#!/bin/sh
# fili-lock keeps the sign grid (SignPad) up to date while the session stays locked, in a headless niri (no window):
# - a `fili-lock-auth status` that fails (cut by a suspend) is read again, and the grid shows;
# - a new screen (docked after a resume) reads the state again, on every screen (the state used to be read once,
#   when the lock started: the grid stayed hidden after a resume);
# - a suspend (the process stopped longer than 15 s: the wall clock jumps) reads the state again.
# fili-lock-auth is a fake that prints $HOME/status; the config is a copy of dotfiles/config/fili-lock with a probe that
# logs, every 300 ms and per screen (its width), whether the grid is visible.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - fili-lock resume: $1"; }
ko() { echo "not ok - fili-lock resume: $1"; fail=1; }

if ! command -v niri >/dev/null || ! command -v quickshell >/dev/null; then
    echo "ok - fili-lock resume: skipped (no niri or quickshell)"
    exit 0
fi
kit="$HOME/.local/share/fili-ui"
[ -d "$kit/qml/Fili/UI" ] || kit=$("$ROOT/scripts/upstream-dir" fili-ui) || { ko "fili-ui kit not found"; exit 1; }

tmp=$(mktemp -d)
nest=
qs=
cleanup() {
    [ -n "$qs" ] && kill -CONT "$qs" 2>/dev/null
    [ -n "$nest" ] && kill "$nest" 2>/dev/null
    pkill -f "quickshell -p $tmp/" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT

H=$tmp/home
mkdir -p "$H/.config" "$H/.local/share" "$H/.local/bin" "$H/run" "$H/state"
chmod 700 "$H/run"
cp -r "$ROOT/dotfiles/config/fili-lock" "$H/.config/fili-lock"
ln -s "$kit" "$H/.local/share/fili-ui"
cat > "$H/.local/bin/fili-lock-auth" <<'EOF'
#!/bin/sh
[ "$1" = status ] && cat "$HOME/status"
exit 0
EOF
chmod +x "$H/.local/bin/fili-lock-auth"
python3 -I - "$H" <<'EOF'
import sys
p = sys.argv[1] + "/.config/fili-lock/LockSurface.qml"
s = open(p).read()
probe = ("    Timer { interval: 300; running: true; repeat: true; onTriggered: console.warn('PROBE',"
         " surface.width, 'pad', pad.visible) }\n")
anchor = "    Connections {\n        target: LockState\n"
assert anchor in s
s = s.replace(anchor, probe + anchor, 1)
open(p, "w").write(s)
EOF
allowed='{"sign":{"enabled":true,"set":true},"fingerprint":{"enabled":false,"pam":false},"password":"","failures":0}'
required='{"sign":{"enabled":true,"set":true},"fingerprint":{"enabled":false,"pam":false},"password":"time","failures":0}'

printf 'hotkey-overlay { skip-at-startup; }\n' > "$tmp/niri.kdl"
NIRI_BACKEND=headless niri -c "$tmp/niri.kdl" > "$tmp/niri.log" 2>&1 &
nest=$!
i=0
while [ $i -lt 50 ]; do
    sock=$(ls "$XDG_RUNTIME_DIR" 2>/dev/null | grep "^niri\.wayland-[0-9]*\.$nest\.sock$")
    [ -n "$sock" ] && break
    sleep 0.1; i=$((i + 1))
done
[ -n "$sock" ] || { ko "headless niri did not start"; exit 1; }
disp=$(echo "$sock" | sed 's/^niri\.\(wayland-[0-9]*\)\..*/\1/')
export WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$disp" NIRI_SOCKET="$XDG_RUNTIME_DIR/$sock"
# Logical width of an output (the headless one is 1920 px wide here, but its scale differs between niri builds: 926 in
# the CI), as the lock surface sees it
width_of() {
    niri msg -j outputs 2>/dev/null | python3 -Ic 'import json,sys
o = json.load(sys.stdin)
n = sys.argv[1]
w = [v["logical"]["width"] for k, v in o.items() if v.get("logical") and (n == "*" or k == n)]
print(w[0] if w else "")' "$1"
}
W=$(width_of '*')
[ -n "$W" ] || { ko "no output in the headless niri"; exit 1; }

fake=$tmp/bin
mkdir -p "$fake"
printf '#!/bin/sh\necho swaylock >> "%s/swaylock-ran"\n' "$tmp" > "$fake/swaylock"
printf '#!/bin/sh\nexit 0\n' > "$fake/swayidle"
chmod +x "$fake/"*

# Latest probe of each screen: "1920 true" lines
probes() {
    log=$(ls -d "$H/run/quickshell/by-id/"*/log.qslog 2>/dev/null | head -1)
    [ -n "$log" ] || return
    quickshell log "$log" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -o 'PROBE .*' | tail -n 40 \
        | awk '{ last[$2] = $4 } END { for (s in last) print s, last[s] }' | sort
}
# wait_pad WANT SECONDS: until every probe line equals WANT (e.g. "1920 true")
wait_pad() {
    j=0
    while [ $j -lt $(($2 * 5)) ]; do
        [ "$(probes | tr '\n' ' ')" = "$1 " ] && return 0
        sleep 0.2; j=$((j + 1))
    done
    echo "# probes: $(probes | tr '\n' ' ')"
    return 1
}

# 1. The first reads fail (garbage), then the state comes: the grid shows without a new lock
echo "not json" > "$H/status"
HOME="$H" XDG_RUNTIME_DIR="$H/run" XDG_STATE_HOME="$H/state" PATH="$fake:$PATH" \
    sh "$ROOT/dotfiles/home/.local/bin/lock" >/dev/null 2>&1
wait_pad "$W false" 5 || ko "no probe from the lock surface"
sleep 1
echo "$allowed" > "$H/status"
wait_pad "$W true" 5 && ok "a failed read of the state is tried again: the grid shows" \
    || ko "the grid stayed hidden after a failed read of the state"

# 2. The password is required now and a screen is plugged in (docked after a resume): every screen reads it
echo "$required" > "$H/status"
niri msg create-virtual-output --name TEST-1 --width 1024 --height 768 >/dev/null 2>&1
sleep 0.5
W2=$(width_of TEST-1)
# Every screen's expected probe; a niri without create-virtual-output (the CI's) keeps one screen
want_both() {
    if [ -n "$W2" ]; then printf '%s %s\n%s %s\n' "$W" "$1" "$W2" "$1"; else printf '%s %s\n' "$W" "$1"; fi \
        | sort | tr '\n' ' ' | sed 's/ $//'
}
if [ -n "$W2" ]; then
    wait_pad "$(want_both false)" 5 && ok "a new screen reads the state again, on every screen" \
        || ko "a new screen did not read the state again"
else
    ok "a new screen reads the state again: skipped (no create-virtual-output in this niri)"
fi
# The grid still shows the state read before (hidden with a second screen, shown without one): the suspend brings the
# other state, which must be read again
if [ -n "$W2" ]; then during=$allowed after=true; else during=$required after=false; fi

# 3. A suspend: the process stopped 16 s, the state changed meanwhile
qs=$(cat "$H/run/fili-lock.pid" 2>/dev/null)
if [ -n "$qs" ] && kill -STOP "$qs" 2>/dev/null; then
    echo "$during" > "$H/status"
    sleep 16
    kill -CONT "$qs"
    wait_pad "$(want_both $after)" 5 && ok "after a suspend the state is read again" \
        || ko "the grid stayed hidden after a suspend"
else
    ko "fili-lock pid not found"
fi
[ ! -f "$tmp/swaylock-ran" ] && ok "no swaylock fallback" || ko "swaylock was started"

exit $fail
