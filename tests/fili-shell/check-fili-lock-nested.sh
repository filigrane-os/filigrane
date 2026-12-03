#!/bin/sh
# fili-lock for real, in a nested niri (a window on the current Wayland session for a few seconds; skipped without one):
# - ~/.local/bin/lock locks, the unlock ends the fili-lock process, and a second lock locks again (the process
#   used to stay after the unlock, so lock saw it alive and did nothing);
# - a wrong password keeps the session locked.
# The config is a copy of dotfiles/config/fili-lock whose PAM is pam_permit or pam_deny and which submits a password
# by itself; the fili-ui kit is the one linked in ~/.local/share/fili-ui (bootstrap.sh).
# Opt-in in run.sh (FILI_LOCK_NESTED=1) since it opens a window.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - fili-lock nested: $1"; }
ko() { echo "not ok - fili-lock nested: $1"; fail=1; }

if [ -z "$WAYLAND_DISPLAY" ] || ! command -v niri >/dev/null || ! command -v quickshell >/dev/null; then
    echo "ok - fili-lock nested: skipped (no Wayland session, niri or quickshell)"
    exit 0
fi
kit="$HOME/.local/share/fili-ui"
[ -d "$kit/qml/Fili/UI" ] || kit=$("$ROOT/scripts/upstream-dir" fili-ui) || { ko "fili-ui kit not found"; exit 1; }

tmp=$(mktemp -d)
nest=
cleanup() {
    [ -n "$nest" ] && kill "$nest" 2>/dev/null
    pkill -f "quickshell -p $tmp/" 2>/dev/null
    rm -rf "$tmp"
}
trap cleanup EXIT

# home: config copy (PAM given by $1: permit or deny), kit, runtime dir of its own (pid and ready files)
make_home() { # make_home DIR PAM_MODULE
    mkdir -p "$1/.config" "$1/.local/share" "$1/run" "$1/pam"
    chmod 700 "$1/run"
    cp -r "$ROOT/dotfiles/config/fili-lock" "$1/.config/fili-lock"
    ln -s "$kit" "$1/.local/share/fili-ui"
    printf 'auth required %s\n' "$2" > "$1/pam/swaylock"
    python3 -I - "$1" <<'EOF'
import sys
home = sys.argv[1]
p = home + "/.config/fili-lock/LockState.qml"
s = open(p).read()
s = s.replace('config: "swaylock"', 'config: "swaylock"\n        configDirectory: "%s/pam"' % home, 1)
s = s.replace("    function selectLayout(i) {",
              '    Timer { interval: 800; running: true; onTriggered: root.submit("test") }\n    function selectLayout(i) {', 1)
open(p, "w").write(s)
EOF
}

printf 'hotkey-overlay { skip-at-startup; }\n' > "$tmp/niri.kdl"
niri -c "$tmp/niri.kdl" > "$tmp/niri.log" 2>&1 &
nest=$!
i=0
while [ $i -lt 50 ]; do
    sock=$(ls "$XDG_RUNTIME_DIR" 2>/dev/null | grep "^niri\.wayland-[0-9]*\.$nest\.sock$")
    [ -n "$sock" ] && break
    sleep 0.1; i=$((i + 1))
done
[ -n "$sock" ] || { ko "nested niri did not start"; exit 1; }
disp=$(echo "$sock" | sed 's/^niri\.\(wayland-[0-9]*\)\..*/\1/')
# absolute: lock runs with a runtime dir of its own
export WAYLAND_DISPLAY="$XDG_RUNTIME_DIR/$disp" NIRI_SOCKET="$XDG_RUNTIME_DIR/$sock"
count() { sed 's/\x1b\[[0-9;]*m//g' "$tmp/niri.log" | grep -c "niri::niri: $1 session"; }
wait_for() { # wait_for WHAT N: until niri logged N lockings/unlockings (5 s)
    j=0
    while [ "$(count "$1")" -lt "$2" ] && [ $j -lt 50 ]; do sleep 0.1; j=$((j + 1)); done
    [ "$(count "$1")" -ge "$2" ]
}
fake=$tmp/bin
mkdir -p "$fake"
printf '#!/bin/sh\necho swaylock >> "%s/swaylock-ran"\n' "$tmp" > "$fake/swaylock"
printf '#!/bin/sh\nexit 0\n' > "$fake/swayidle"
chmod +x "$fake/"*
run_lock() { # run_lock HOME
    HOME="$1" XDG_RUNTIME_DIR="$1/run" XDG_STATE_HOME="$1/state" PATH="$fake:$PATH" \
        sh "$ROOT/dotfiles/home/.local/bin/lock" >/dev/null 2>&1
}

# Right password, twice
make_home "$tmp/good" pam_permit.so
run_lock "$tmp/good"
wait_for locking 1 && ok "lock locks" || ko "lock did not lock"
wait_for unlocking 1 && ok "the right password unlocks" || ko "no unlock with the right password"
pid=$(cat "$tmp/good/run/fili-lock.pid" 2>/dev/null)
j=0
while [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && [ $j -lt 30 ]; do sleep 0.1; j=$((j + 1)); done
[ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null && ok "fili-lock quits after the unlock" || ko "fili-lock still running after the unlock"
run_lock "$tmp/good"
wait_for locking 2 && ok "a second lock locks again" || ko "the second lock did nothing"
wait_for unlocking 2 || ko "no unlock after the second lock"
[ ! -f "$tmp/swaylock-ran" ] && ok "no swaylock fallback" || ko "swaylock was started"

# Wrong password: stays locked
make_home "$tmp/bad" pam_deny.so
run_lock "$tmp/bad"
wait_for locking 3 || ko "lock did not lock (wrong password case)"
sleep 2
[ "$(count unlocking)" -eq 2 ] && ok "a wrong password keeps the session locked" || ko "unlocked with a wrong password"
pid=$(cat "$tmp/bad/run/fili-lock.pid" 2>/dev/null)
[ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && ok "fili-lock stays after a wrong password" || ko "fili-lock gone after a wrong password"

exit $fail
