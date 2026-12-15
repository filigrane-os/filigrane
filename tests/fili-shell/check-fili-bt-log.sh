#!/bin/sh
# fili-bt-log against a fake bluetoothctl and logger: a device that appears is logged as connected, one that
# goes away as disconnected (with its name), an unchanged list logs nothing.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
printf '#!/bin/sh\ncat "$FAKE_DEVICES"\n' > "$T/btctl"
printf '#!/bin/sh\necho "$*" >> "$T_LOGGED"\n' > "$T/logger"
chmod +x "$T/btctl" "$T/logger"
export T_LOGGED="$T/logged" FILI_BTCTL="$T/btctl" FILI_BT_LOGGER="$T/logger" FILI_BT_LOG_STATE="$T/run/bt-connected" FILI_BT_LOG_WAIT=0 FAKE_DEVICES="$T/devices"
S="$ROOT/system/bluetooth/fili-bt-log"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }

printf 'Device AA:00:00:00:00:01 MX Master\nDevice AA:00:00:00:00:02 Keyboard\n' > "$T/devices"; "$S"
grep -q 'connected AA:00:00:00:00:01 MX Master' "$T/logged" && grep -q 'connected AA:00:00:00:00:02 Keyboard' "$T/logged" && ! grep -q disconnected "$T/logged" \
    && check "fili-bt-log: new devices are logged as connected, with their name" ok || check "fili-bt-log: new devices are logged as connected, with their name" no
: > "$T/logged"; "$S"
[ ! -s "$T/logged" ] && check "fili-bt-log: no change, nothing logged" ok || check "fili-bt-log: no change, nothing logged" no
printf 'Device AA:00:00:00:00:02 Keyboard\n' > "$T/devices"; "$S"
[ "$(cat "$T/logged")" = 'disconnected AA:00:00:00:00:01 MX Master' ] && check "fili-bt-log: a device that went away is logged as disconnected" ok || check "fili-bt-log: a device that went away is logged as disconnected" no
exit $fail
