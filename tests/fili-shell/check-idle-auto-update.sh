#!/bin/sh
# swayidle started by `bar-toggle idle start` gives Arrivage its idle tick (automatic updates), only when fili-update is
# installed. Fake swayidle, nothing of the session is touched.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - $1"; }
ko() { echo "not ok - $1"; fail=1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/out" "$tmp/home/.local/bin"
printf '#!/bin/sh\necho "$@" > "$FAKE_OUT/swayidle"\n' > "$tmp/bin/swayidle"
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/pgrep"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/notify-send"
printf '#!/bin/sh\nexit 0\n' > "$tmp/home/.local/bin/fili-shell"
chmod +x "$tmp/bin/"* "$tmp/home/.local/bin/fili-shell"
# Only the tools bar-toggle needs here: a fili-update installed on the machine must not count
for c in sh sed head cat setsid sleep mkdir dirname; do ln -s "$(command -v "$c")" "$tmp/bin/$c"; done

start() { # start PATH
    rm -f "$tmp/out/swayidle"
    HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/config" PATH="$1" FAKE_OUT="$tmp/out" \
        sh "$ROOT/dotfiles/home/.local/bin/bar-toggle" idle start >/dev/null 2>&1
    i=0; while [ ! -s "$tmp/out/swayidle" ] && [ $i -lt 30 ]; do i=$((i + 1)); sleep 0.1; done
}

start "$tmp/bin"
if [ -s "$tmp/out/swayidle" ] && ! grep -q "fili-update" "$tmp/out/swayidle"; then ok "no tick without fili-update"; else ko "swayidle not started, or a tick without fili-update"; fi
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/fili-update"; chmod +x "$tmp/bin/fili-update"
start "$tmp/bin"
grep -q "timeout 900 fili-update auto tick --idle" "$tmp/out/swayidle" 2>/dev/null && ok "idle tick of the automatic updates" || ko "no idle tick for fili-update"
exit $fail
