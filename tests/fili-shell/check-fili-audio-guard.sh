#!/bin/sh
# fili-audio-guard: restarts wireplumber, pipewire-pulse and pipewire when one stops, warns once on a crash loop, one
# instance per session, nothing restarted once the niri session is gone. Fakes only: the real sound stack is not touched.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
G="$ROOT/dotfiles/home/.local/bin/fili-audio-guard"
T="$(mktemp -d)"
cleanup() { [ -n "${GP:-}" ] && kill "$GP" 2>/dev/null; pkill -f "$T/" 2>/dev/null; sleep 0.2; pkill -9 -f "$T/" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
fail=0
check() { if eval "$2"; then echo "ok - fili-audio-guard: $1"; else echo "not ok - fili-audio-guard: $1"; fail=1; fi; }
# Waits up to 8 s for a condition
until_() { i=0; while [ "$i" -lt 80 ]; do eval "$1" && return 0; sleep 0.1; i=$((i + 1)); done; return 1; }

mkdir -p "$T/bin"
PWN="fakepw$$"; WPN="fakewp$$"
# Fake pipewire: alone it launches wireplumber and pipewire-pulse (context.exec), with -c pipewire-pulse.conf it is the pulse server
cat > "$T/bin/$PWN" << EOF
#!/bin/sh
[ "\${1:-}" = -c ] || { setsid -f "$T/bin/$WPN" >/dev/null 2>&1; setsid -f "$T/bin/$PWN" -c pipewire-pulse.conf >/dev/null 2>&1; }
while :; do sleep 0.2; done
EOF
# Fake wireplumber: dies at once while $T/crash exists
cat > "$T/bin/$WPN" << EOF
#!/bin/sh
[ -e "$T/crash" ] && { echo "fake wireplumber: crash" >&2; exit 1; }
while :; do sleep 0.2; done
EOF
printf '#!/bin/sh\necho "$*" >> "%s/notified"\n' "$T" > "$T/bin/notify-send"
# Fake fili-doctor: notes that the guard asked for a check of the sound after a restart
printf '#!/bin/sh\necho "$*" >> "%s/doctor"\n' "$T" > "$T/bin/fili-doctor"
chmod +x "$T/bin/"*

export PATH="$T/bin:/usr/bin:/bin" XDG_STATE_HOME="$T/state" XDG_RUNTIME_DIR="$T/run"
export FILI_AUDIO_PIPEWIRE="$T/bin/$PWN" FILI_AUDIO_WIREPLUMBER="$T/bin/$WPN" FILI_AUDIO_GUARD_NO_SHELL=1 FILI_LANG=en
export FILI_AUDIO_GUARD_GRACE=0 FILI_AUDIO_GUARD_CHECK=0 FILI_AUDIO_GUARD_SETTLE=0.5 FILI_AUDIO_GUARD_POLL=0.2 FILI_AUDIO_GUARD_BACKOFF=30
unset NIRI_SOCKET
mkdir -p "$XDG_RUNTIME_DIR"
uid="$(id -u)"
pw() { pgrep -n -u "$uid" -f "/$PWN\$"; }
pu() { pgrep -n -u "$uid" -f "/$PWN -c pipewire-pulse\\.conf\$"; }
wp() { pgrep -n -u "$uid" -f "/$WPN\$"; }
# shellcheck disable=SC2034 # used inside check strings
LOG="$T/state/filigrane/logs/audio-guard.log"

setsid -f "$T/bin/$PWN" >/dev/null 2>&1
until_ '[ -n "$(wp)" ] && [ -n "$(pu)" ]'
"$G" run & GP=$!
sleep 0.5
"$G" run; check "a second guard in the same session exits at once" '[ $? -eq 0 ]'

old="$(wp)"; kill "$old"
check "wireplumber stopped: started again" 'until_ "[ -n \"\$(wp)\" ] && [ \"\$(wp)\" != $old ]"'
check "the restart is logged" 'grep -q "wireplumber was not running" "$LOG"'
check "the restarted program does not hold the lock of the guard (a new guard could not start)" \
    '! ls -l "/proc/$(wp)/fd" 2>/dev/null | grep -q "fili-audio-guard/lock"'
check "after a restart, Synoptique checks the sound and reports what is still wrong" \
    'until_ "grep -qsx \"check sound --incident\" \"$T/doctor\""'

old="$(pu)"; kill "$old"
check "pipewire-pulse stopped: started again" 'until_ "[ -n \"\$(pu)\" ] && [ \"\$(pu)\" != $old ]"'

kill "$(pw)" "$(wp)" "$(pu)"
check "the whole stack stopped: pipewire started again, which brings the other two" \
    'until_ "[ -n \"\$(pw)\" ] && [ -n \"\$(wp)\" ] && [ -n \"\$(pu)\" ]"'
sleep 1
check "pipewire launches its clients itself: no second wireplumber" '[ "$(pgrep -c -u "$uid" -f "/$WPN\$")" = 1 ]'

"$G" status > "$T/status"
check "status lists the three components and the restarts" \
    'grep -q "^wireplumber: running" "$T/status" && grep -q "pipewire-pulse$" "$T/status"'

touch "$T/crash"; kill "$(wp)"
check "crash loop: one notification" 'until_ "[ -s \"$T/notified\" ]"'
check "the notification names wireplumber" 'grep -q "wireplumber keeps stopping" "$T/notified"'
sleep 1
check "then it waits (backoff): no more restarts" '[ "$(grep -c "wireplumber was not running" "$LOG")" -le 4 ] && [ "$(wc -l < "$T/notified")" = 1 ]'
check "the stderr of the restarted program lands in the log" 'grep -q "fake wireplumber: crash" "$LOG"'
kill "$GP" 2>/dev/null; wait "$GP" 2>/dev/null; pkill -f "$T/bin/" 2>/dev/null; rm -f "$T/crash"

# Session gone (the niri of NIRI_SOCKET no longer exists): nothing restarted, the guard leaves
sleep 0.3; rm -rf "$XDG_RUNTIME_DIR"; mkdir -p "$XDG_RUNTIME_DIR"
NIRI_SOCKET="$T/niri.wayland-1.999999999.sock" "$G" run & GP=$!
check "session gone: the guard exits" 'until_ "! kill -0 $GP 2>/dev/null"'
check "session gone: nothing started" '[ -z "$(pw)" ]'

exit "$fail"
