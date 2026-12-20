#!/bin/sh
# fili-bt-autoconnect against a fake bluetoothctl: connects trusted+paired devices that are
# disconnected, skips connected ones, retries a failure, waits for the adapter. Like the real
# bluetoothctl, `connect` exits 0 when its timeout runs out without a connection: only
# "Connected: yes" in info counts. Input devices (mouse) are tried longer than headsets.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/btctl" <<'F'
#!/bin/sh
echo "$*" >> "$FAKE_LOG"
st() { [ -e "$FAKE_DIR/up-$1" ] && echo "Connected: yes" || echo "Connected: no"; }
case "$*" in
  show) echo "Powered: $FAKE_POWER" ;;
  "devices Trusted") echo "Device AA:00:00:00:00:01 Keyboard"; echo "Device AA:00:00:00:00:02 Mouse"
                     echo "Device AA:00:00:00:00:03 Unpaired"; echo "Device AA:00:00:00:00:04 Headset" ;;
  "info AA:00:00:00:00:01") echo "Icon: input-keyboard"; echo "Paired: yes"; st 01 ;;
  "info AA:00:00:00:00:02") echo "Icon: input-mouse"; echo "Paired: yes"; st 02 ;;
  "info AA:00:00:00:00:03") echo "Paired: no"; echo "Connected: no" ;;
  "info AA:00:00:00:00:04") echo "Icon: audio-headset"; echo "Paired: yes"; st 04 ;;
  *connect\ AA:00:00:00:00:0*)
    d="0${*##*:0}"
    # FAKE_DOWN lists the devices that never answer: exit 0 anyway (timeout), stay disconnected
    case " $FAKE_DOWN " in *" $d "*) ;; *) : > "$FAKE_DIR/up-$d" ;; esac
    # FAKE_SELF: the device that connects by itself (moved mouse) on the 3rd call
    if [ -n "$FAKE_SELF" ]; then
      c=$(grep -c "connect AA:00:00:00:00:0$FAKE_SELF" "$FAKE_LOG")
      [ "$c" -ge 3 ] && : > "$FAKE_DIR/up-0$FAKE_SELF"
    fi ;;
esac
exit 0
F
printf '#!/bin/sh\necho "$*" >> "$T_LOGGED"\n' > "$T/logger"
chmod +x "$T/btctl" "$T/logger"
export T_LOGGED="$T/logged" FILI_BT_LOGGER="$T/logger" FILI_BTCTL="$T/btctl" FAKE_LOG="$T/log" FAKE_DIR="$T"
export FILI_BT_TRIES=3 FILI_BT_INPUT_TRIES=5 FILI_BT_DELAY=0 FILI_BT_TIMEOUT=1 FAKE_POWER=yes
S="$ROOT/dotfiles/home/.local/bin/fili-bt-autoconnect"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }
reset() { : > "$T/log"; : > "$T/logged"; rm -f "$T"/up-*; }
calls() { grep -c "connect AA:00:00:00:00:0$1" "$T/log"; }

reset; : > "$T/up-02"; "$S"
[ "$(calls 1)" = 1 ] && [ "$(calls 4)" = 1 ] && check "fili-bt-autoconnect: connects a disconnected device" ok || check "fili-bt-autoconnect: connects a disconnected device" no
[ "$(calls 2)" = 0 ] && [ "$(calls 3)" = 0 ] && check "fili-bt-autoconnect: skips connected and unpaired" ok || check "fili-bt-autoconnect: skips connected and unpaired" no
grep -q "done" "$T/logged" && check "fili-bt-autoconnect: done once all are connected" ok || check "fili-bt-autoconnect: done once all are connected" no

# The mouse never answers: connect exits 0 (timeout), which must not count as connected
reset; FAKE_DOWN="02" "$S"
! grep -q "AA:00:00:00:00:02 connected" "$T/logged" && grep -q "try 1: AA:00:00:00:00:02 failed" "$T/logged" && check "fili-bt-autoconnect: a timed-out connect is a failure" ok || check "fili-bt-autoconnect: a timed-out connect is a failure" no
[ "$(calls 2)" = 5 ] && grep -q "giving up after 5 tries" "$T/logged" && check "fili-bt-autoconnect: retries an input device, then gives up" ok || check "fili-bt-autoconnect: retries an input device, then gives up" no

# The headset is away: called for the common rounds only, the mouse longer
reset; FAKE_DOWN="02 04" "$S"
[ "$(calls 4)" = 3 ] && [ "$(calls 2)" = 5 ] && check "fili-bt-autoconnect: input devices are tried longer than headsets" ok || check "fili-bt-autoconnect: input devices are tried longer than headsets" no
reset; FAKE_DOWN="04" "$S"
[ "$(calls 4)" = 3 ] && grep -q "giving up after 3 tries" "$T/logged" && check "fili-bt-autoconnect: gives up a headset after the common rounds" ok || check "fili-bt-autoconnect: gives up a headset after the common rounds" no

# The mouse comes back by itself (moved) while it is being called: logged as connected
reset; FAKE_DOWN="02" FAKE_SELF=2 "$S"
[ "$(calls 2)" = 3 ] && grep -q "try 3: AA:00:00:00:00:02 connected" "$T/logged" && grep -q "done" "$T/logged" && check "fili-bt-autoconnect: a device that comes back is logged" ok || check "fili-bt-autoconnect: a device that comes back is logged" no

reset; FAKE_POWER=no "$S"
! grep -q "connect" "$T/log" && grep -q "power on" "$T/log" && check "fili-bt-autoconnect: no adapter, no connect" ok || check "fili-bt-autoconnect: no adapter, no connect" no
exit $fail
