#!/bin/sh
# bar-status batwatch (low battery alert) against a fake battery, notify-send and gdbus:
# - below 10 % on battery: one alert, its id kept;
# - charger plugged in: the alert is closed (CloseNotification with its id) and the state re-armed.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
BIN="$ROOT/dotfiles/home/.local/bin/bar-status"
mkdir -p "$T/bin" "$T/bat" "$T/run"
cat > "$T/bin/notify-send" <<'F'
#!/bin/sh
echo "notify $*" >> "$FAKE_LOG"
echo 42
F
cat > "$T/bin/gdbus" <<'F'
#!/bin/sh
echo "gdbus $*" >> "$FAKE_LOG"
F
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" XDG_RUNTIME_DIR="$T/run" FILI_BAT="$T/bat" FAKE_LOG="$T/log"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - bar-status battery: $1"; else echo "not ok - bar-status battery: $1"; fail=1; fi; }

echo 8 > "$T/bat/capacity"; echo Discharging > "$T/bat/status"
"$BIN" batwatch >/dev/null
"$BIN" batwatch >/dev/null
[ "$(grep -c '^notify' "$T/log")" = 1 ] && check "one low battery alert" ok || check "one low battery alert" no
[ "$(cat "$T/run/battery-notified")" = 42 ] && check "alert id kept" ok || check "alert id kept" no
echo Charging > "$T/bat/status"
"$BIN" batwatch >/dev/null
grep -q 'CloseNotification 42$' "$T/log" && check "charger plugged in: alert closed" ok || check "charger plugged in: alert closed" no
[ ! -e "$T/run/battery-notified" ] && check "alert re-armed" ok || check "alert re-armed" no
exit $fail
