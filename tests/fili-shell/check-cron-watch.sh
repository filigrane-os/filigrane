#!/bin/sh
# cron-watch and watch-void when the network comes back:
# - watch-void fails (exit 1) when the index cannot be refreshed, so cron-watch does not mark the task done;
# - cron-watch starts a round as soon as a default route appears, not at the end of its 30 min;
# - without a change of network, it waits for the end of the round;
# - a task with the interval "online" runs at the start and when the network comes back only.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"
CW=""
trap '[ -n "$CW" ] && kill "$CW" 2>/dev/null; rm -rf "$T"' EXIT
fail=0
check() { if [ "$2" = ok ]; then echo "ok - cron-watch: $1"; else echo "not ok - cron-watch: $1"; fail=1; fi; }

# watch-void against fake sudo / xbps-install / fili-shell / fili-restricted
mkdir -p "$T/home/.local/bin" "$T/bin"
for f in fili-shell fili-restricted; do printf '#!/bin/sh\nexit 0\n' > "$T/home/.local/bin/$f"; done
printf '#!/bin/sh\n[ "$FAKE_NET" = on ]\n' > "$T/bin/sudo"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/xbps-install"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/notify-send"
chmod +x "$T/home/.local/bin/"* "$T/bin/"*
WV="$ROOT/dotfiles/home/.local/bin/watch-void"
HOME="$T/home" PATH="$T/bin:$PATH" FAKE_NET=off "$WV" && r=0 || r=$?
[ "$r" != 0 ] && check "watch-void fails offline (task tried again)" ok || check "watch-void fails offline (task tried again)" no
HOME="$T/home" PATH="$T/bin:$PATH" FAKE_NET=on "$WV" && check "watch-void succeeds online" ok || check "watch-void succeeds online" no

# cron-watch: one job that logs each run and fails (as offline); rounds of 60 s, the route read every second
mkdir -p "$T/cfg/cron-watch/jobs.d"
printf '#!/bin/sh\necho run >> "%s/log"\nexit 1\n' "$T" > "$T/job"
chmod +x "$T/job"
printf '#!/bin/sh\necho run >> "%s/olog"\n' "$T" > "$T/ojob"
chmod +x "$T/ojob"
printf 'job:1:%s/job:\nnet:online:%s/ojob:\n' "$T" "$T" > "$T/cfg/cron-watch/jobs.d/00-test"
header='Iface	Destination	Gateway	Flags	RefCnt	Use	Metric	Mask	MTU	Window	IRTT'
printf '%s\nwlan0\t0010A8C0\t00000000\t0001\t0\t0\t600\t00FFFFFF\t0\t0\t0\n' "$header" > "$T/routes"
runs() { [ -f "$T/log" ] && wc -l < "$T/log" | tr -d ' ' || echo 0; }
oruns() { [ -f "$T/olog" ] && wc -l < "$T/olog" | tr -d ' ' || echo 0; }
HOME="$T/home" XDG_CONFIG_HOME="$T/cfg" CRON_WATCH_ROUND=60 CRON_WATCH_STEP=1 CRON_WATCH_SETTLE=0 CRON_WATCH_ROUTES="$T/routes" \
    bash "$ROOT/dotfiles/home/.local/bin/cron-watch" &
CW=$!
sleep 2.5
[ "$(runs)" = 1 ] && check "first round at start" ok || check "first round at start (runs: $(runs))" no
sleep 2.5
[ "$(oruns)" = 1 ] && check "online task: runs at start" ok || check "online task: runs at start (runs: $(oruns))" no
[ "$(runs)" = 1 ] && check "offline: waits for the end of the round" ok || check "offline: waits for the end of the round (runs: $(runs))" no
printf '%s\nwlan0\t00000000\t0100A8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0\n' "$header" > "$T/routes"
sleep 2.5
[ "$(runs)" = 2 ] && check "network back: new round at once" ok || check "network back: new round at once (runs: $(runs))" no
sleep 2.5
[ "$(oruns)" = 2 ] && check "online task: runs again when the network comes back" ok || check "online task: runs again when the network comes back (runs: $(oruns))" no
[ "$(runs)" = 2 ] && check "still online: no extra round" ok || check "still online: no extra round (runs: $(runs))" no
exit $fail
