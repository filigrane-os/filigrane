#!/bin/sh
# `bar-toggle night get` tells the three states of the night light (Displays pane of Réglages): off (no wlsunset), auto
# (wlsunset by the sun) and on (forced 4500 K, -T 4501); `night auto` starts it by the sun again. Fake pgrep/pkill/wlsunset,
# nothing of the session is touched.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
fail=0
ok() { echo "ok - $1"; }
ko() { echo "not ok - $1"; fail=1; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home/.local/bin"
# The fake wlsunset is a line in $FAKE_PROC: pgrep -x looks for the name, pgrep -f matches the line
cat > "$tmp/bin/pgrep" <<'X'
#!/bin/sh
[ -s "$FAKE_PROC" ] || exit 1
[ "$1" = -f ] && { grep -q -- "$2" "$FAKE_PROC"; exit $?; }
exit 0
X
printf '#!/bin/sh\n: > "$FAKE_PROC"\n' > "$tmp/bin/pkill"
printf '#!/bin/sh\necho "wlsunset $*" > "$FAKE_PROC"\n' > "$tmp/bin/wlsunset"
printf '#!/bin/sh\nexit 0\n' > "$tmp/home/.local/bin/fili-shell"
chmod +x "$tmp/bin/"* "$tmp/home/.local/bin/fili-shell"
for c in sh cat grep setsid sleep echo; do ln -sf "$(command -v "$c")" "$tmp/bin/$c"; done
night() { HOME="$tmp/home" PATH="$tmp/bin" FAKE_PROC="$tmp/proc" XDG_RUNTIME_DIR="$tmp" \
    sh "$ROOT/dotfiles/home/.local/bin/bar-toggle" night "$@" 2>/dev/null; }
settle() { i=0; while [ $i -lt 20 ]; do [ -s "$tmp/proc" ] && return; i=$((i + 1)); sleep 0.1; done; }

: > "$tmp/proc"
[ "$(night get)" = off ] && ok "no wlsunset: off" || ko "no wlsunset should read off"
night on; settle
[ "$(night get)" = on ] && ok "forced 4500 K: on" || ko "forced 4500 K should read on ($(cat "$tmp/proc"))"
night auto; settle
[ "$(night get)" = auto ] && ok "by the sun: auto" || ko "night auto should read auto ($(cat "$tmp/proc"))"
night off
[ "$(night get)" = off ] && ok "turned off: off" || ko "night off should read off"
exit $fail
