#!/bin/sh
# fili-bt against a fake bluetoothctl: the devices as JSON (paired first, battery, quotes in a name), the changes it
# runs, a failure bluetoothctl reports in its output only, and bad input refused.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cat > "$T/btctl" <<'F'
#!/bin/sh
echo "$*" >> "$FAKE_LOG"
case "$*" in
  show) [ -n "$FAKE_NOADAPTER" ] && { echo "No default controller available"; exit 0; }
        printf 'Controller AA:00:00:00:00:FF (public)\n\tName: BlueZ 5.88\n\tPowered: yes\n\tDiscovering: no\n' ;;
  "devices Paired") printf 'Device AA:00:00:00:00:02 Magic Keyboard\nDevice AA:00:00:00:00:03 WH-1000XM4\n' ;;
  devices) printf 'Device AA:00:00:00:00:01 Speaker "Kitchen"\nDevice AA:00:00:00:00:03 WH-1000XM4\nDevice AA:00:00:00:00:02 Magic Keyboard\n' ;;
  "info AA:00:00:00:00:02") printf 'Device AA:00:00:00:00:02 (public)\n\tName: Magic Keyboard\n\tAlias: Magic Keyboard\n\tIcon: input-keyboard\n\tPaired: yes\n\tTrusted: yes\n\tConnected: yes\n\tBREDR.Connected: yes\n' ;;
  "info AA:00:00:00:00:03") printf 'Device AA:00:00:00:00:03 (public)\n\tName: WH-1000XM4\n\tAlias: WH-1000XM4\n\tIcon: audio-headset\n\tPaired: yes\n\tTrusted: yes\n\tConnected: no\n\tBattery Percentage: 0x50 (80)\n' ;;
  "info AA:00:00:00:00:01") printf 'Device AA:00:00:00:00:01 (random)\n\tName: Speaker "Kitchen"\n\tAlias: Speaker "Kitchen"\n\tPaired: no\n\tTrusted: no\n\tConnected: no\n' ;;
  "connect AA:00:00:00:00:03") echo "Attempting to connect to AA:00:00:00:00:03"; echo "Connection successful" ;;
  "disconnect AA:00:00:00:00:02") echo "Successful disconnected" ;;
  "remove AA:00:00:00:00:01") echo "Device has been removed" ;;
  "power off") echo "Changing power off succeeded" ;;
  "connect AA:00:00:00:00:01") echo "Failed to connect: org.bluez.Error.Failed br-connection-page-timeout" ;;
esac
exit 0
F
chmod +x "$T/btctl"
printf '#!/bin/sh\necho "pair $*" >> "$FAKE_LOG"\n' > "$T/pair"; chmod +x "$T/pair"
export FILI_BTCTL="$T/btctl" FILI_BT_PAIR="$T/pair" FAKE_LOG="$T/log" FILI_LANG=en
B="$ROOT/dotfiles/home/.local/bin/fili-bt"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - $1"; else echo "not ok - $1"; fail=1; fi; }

j="$("$B" list --json)"
[ "$(printf '%s' "$j" | jq -c '[.available, .powered, .discovering, [.devices[].address]]')" = '[true,true,false,["AA:00:00:00:00:02","AA:00:00:00:00:03","AA:00:00:00:00:01"]]' ] && check "fili-bt: adapter state, paired devices first, each once" ok || check "fili-bt: adapter state, paired devices first, each once" no
[ "$(printf '%s' "$j" | jq -c '.devices[1] | [.name, .icon, .connected, .battery]')" = '["WH-1000XM4","audio-headset",false,80]' ] && check "fili-bt: name, icon, connection and battery" ok || check "fili-bt: name, icon, connection and battery" no
[ "$(printf '%s' "$j" | jq -c '.devices[2] | [.name, .paired, .battery]')" = '["Speaker \"Kitchen\"",false,null]' ] && check "fili-bt: a device nearby, quotes in its name" ok || check "fili-bt: a device nearby, quotes in its name" no
[ "$(FAKE_NOADAPTER=1 "$B" list --json | jq -c .available)" = false ] && check "fili-bt: no adapter" ok || check "fili-bt: no adapter" no

: > "$T/log"
"$B" connect AA:00:00:00:00:03 && "$B" disconnect AA:00:00:00:00:02 && "$B" forget AA:00:00:00:00:01 && "$B" power off && "$B" pair AA:00:00:00:00:01
[ "$(tr '\n' ';' < "$T/log")" = 'connect AA:00:00:00:00:03;disconnect AA:00:00:00:00:02;remove AA:00:00:00:00:01;power off;pair AA:00:00:00:00:01;' ] && check "fili-bt: connect, disconnect, forget, power, pair" ok || check "fili-bt: connect, disconnect, forget, power, pair" no
err="$("$B" connect AA:00:00:00:00:01 2>&1)"; rc=$?
[ $rc = 1 ] && case "$err" in *"could not connect AA:00:00:00:00:01"*) true ;; *) false ;; esac && check "fili-bt: a failure in the output of bluetoothctl, exit 1" ok || check "fili-bt: a failure in the output of bluetoothctl, exit 1" no

: > "$T/log"
"$B" connect 'x;rm' 2>/dev/null; a=$?
"$B" power maybe 2>/dev/null; b=$?
"$B" scan 999 2>/dev/null; c=$?
"$B" forget 2>/dev/null; d=$?
[ "$a$b$c$d" = 2222 ] && [ ! -s "$T/log" ] && check "fili-bt: bad address, state or duration refused, nothing run" ok || check "fili-bt: bad address, state or duration refused, nothing run" no
"$B" scan 5 > /dev/null && grep -q -- "^--timeout 5 scan on" "$T/log" && check "fili-bt: scan for a while, then list" ok || check "fili-bt: scan for a while, then list" no
exit $fail
