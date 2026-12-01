#!/bin/sh
# T2 trackpad reset: the menu entry, the resume hook written by setup.sh and the installed script agree on one path,
# and the script refuses to run without root.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
H="$ROOT/hardware/mac-t2"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - t2 trackpad reset: $1"; else echo "not ok - t2 trackpad reset: $1"; fail=1; fi; }
grep -q 'install -m 0755 "$HERE/t2-trackpad-reset" /usr/local/bin/t2-trackpad-reset' "$H/setup.sh" \
    && check "setup.sh installs the script" ok || check "setup.sh installs the script" no
grep -q '^/usr/local/bin/t2-trackpad-reset --wait .*&$' "$H/setup.sh" \
    && check "resume hook calls it in the background" ok || check "resume hook calls it in the background" no
grep -q '| sudo /usr/local/bin/t2-trackpad-reset$' "$H/dotfiles/config/menu/entries.d/t2-trackpad" \
    && check "menu entry Trackpad: Reset" ok || check "menu entry Trackpad: Reset" no
if [ "$(id -u)" != 0 ]; then
    "$H/t2-trackpad-reset" 2>/dev/null; [ $? = 1 ] && check "refuses without root" ok || check "refuses without root" no
fi
exit $fail
