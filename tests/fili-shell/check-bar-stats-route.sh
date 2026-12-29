#!/bin/sh
# Network module of the fili-bar: a network with an IPv6 default route but no IPv4 one yet (DHCPv4 pending, router
# advertisements in) still reaches the internet, so bar-stats does not show it "offline" (unit tests of the route reader).
# And a hung Wi-Fi driver only affects the network icon: bar-stats runs with an `iw` that never answers.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
if cargo test -q --manifest-path "$ROOT/apps/bar-stats/Cargo.toml" default_route >"$T/log" 2>&1; then
    echo "ok - bar-stats: an IPv6-only network is not offline"
else
    echo "not ok - bar-stats: an IPv6-only network is not offline"; tail -20 "$T/log"; exit 1
fi

# The network reads have their own thread: the other modules and the cards keep coming, and the icon says it
if cargo test -q --manifest-path "$ROOT/apps/bar-stats/Cargo.toml" hung_network >"$T/log" 2>&1; then
    echo "ok - bar-stats: a hung network read is reported once"
else
    echo "not ok - bar-stats: a hung network read is reported once"; tail -20 "$T/log"; exit 1
fi
wifi=
for i in $(awk '$2 == "00000000" { print $1 }' /proc/net/route); do [ -d "/sys/class/net/$i/wireless" ] && wifi=1; done
[ -n "$wifi" ] || { echo "ok - bar-stats: hung driver skipped (no Wi-Fi route here)"; exit 0; }
cargo build -q --manifest-path "$ROOT/apps/bar-stats/Cargo.toml" || exit 1
mkdir "$T/bin"; printf '#!/bin/sh\nexec sleep 30\n' >"$T/bin/iw"; chmod +x "$T/bin/iw"; mkfifo "$T/pipe"
bin="${CARGO_TARGET_DIR:-$ROOT/apps/bar-stats/target}/debug/bar-stats"
{ sleep 2; echo "info power"; sleep 11; } | LC_ALL=C LANG=C PATH="$T/bin:$PATH" timeout 13 "$bin" "$T/pipe" >"$T/out"
if grep -q '^stat cpu' "$T/out" && grep -q '^stat backup' "$T/out" && grep -q '^info power' "$T/out"; then
    echo "ok - bar-stats: a hung Wi-Fi driver does not hold the other modules"
else
    echo "not ok - bar-stats: a hung Wi-Fi driver does not hold the other modules"; cut -c1-120 "$T/out"; exit 1
fi
if [ "$(sed -n 's/^stat net //p' "$T/out" | jq -r '[.class, .text] | join(" ")')" = "stuck $(printf '\357\201\261')" ]; then
    echo "ok - bar-stats: a hung Wi-Fi driver shows on the network icon"
else
    echo "not ok - bar-stats: a hung Wi-Fi driver shows on the network icon"; cut -c1-120 "$T/out"; exit 1
fi
