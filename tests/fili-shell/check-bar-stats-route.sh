#!/bin/sh
# Network module of the fili-bar: a network with an IPv6 default route but no IPv4 one yet (DHCPv4 pending, router
# advertisements in) still reaches the internet, so bar-stats does not show it "offline" (unit tests of the route reader).
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
if cargo test -q --manifest-path "$ROOT/apps/bar-stats/Cargo.toml" default_route >"$T/log" 2>&1; then
    echo "ok - bar-stats: an IPv6-only network is not offline"
else
    echo "not ok - bar-stats: an IPv6-only network is not offline"; tail -20 "$T/log"; exit 1
fi
