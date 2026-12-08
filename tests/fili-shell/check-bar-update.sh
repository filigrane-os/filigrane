#!/bin/sh
# bar-update steps aside while the module of Arrivage is linked into the bar, and comes back without it
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/bin" "$T/home/.local/bin"
printf '#!/bin/sh\necho "foo-1.0_1 update"\n' > "$T/bin/xbps-install"
chmod +x "$T/bin/xbps-install"
run() { HOME="$T/home" XDG_CONFIG_HOME="$T/config" PATH="$T/bin:$PATH" "$ROOT/dotfiles/home/.local/bin/bar-update"; }
fail() { echo "not ok - $1"; exit 1; }
run | grep -q ' 1"' || fail "bar-update counts without Arrivage"
mkdir -p "$T/shipped" "$T/config/quickshell/bar/modules"
: > "$T/shipped/module.toml"
ln -s "$T/shipped" "$T/config/quickshell/bar/modules/updates"
[ "$(run)" = '{"text":""}' ] || fail "bar-update steps aside with the module of Arrivage"
rm "$T/shipped/module.toml"
run | grep -q ' 1"' || fail "bar-update comes back when the package is removed"
echo "ok - bar-update: counts, steps aside for Arrivage, comes back without it"
