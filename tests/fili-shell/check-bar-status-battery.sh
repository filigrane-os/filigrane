#!/bin/sh
# bar-status batwatch (low battery alert) against a fake battery, notify-send and gdbus:
# - below 10 % on battery: one alert, its id kept;
# - charger plugged in: the alert is closed (CloseNotification with its id) and the state re-armed.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
BIN="$ROOT/dotfiles/home/.local/bin/bar-status"
mkdir -p "$T/bin" "$T/bat" "$T/ac" "$T/run"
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
export PATH="$T/bin:$PATH" XDG_RUNTIME_DIR="$T/run" FILI_BAT="$T/bat" FILI_AC="$T/ac" FAKE_LOG="$T/log"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - bar-status battery: $1"; else echo "not ok - bar-status battery: $1"; fail=1; fi; }

echo 0 > "$T/ac/online"
echo 8 > "$T/bat/capacity"; echo Discharging > "$T/bat/status"
"$BIN" batwatch >/dev/null
"$BIN" batwatch >/dev/null
[ "$(grep -c '^notify' "$T/log")" = 1 ] && check "one low battery alert" ok || check "one low battery alert" no
[ "$(cat "$T/run/battery-notified")" = 42 ] && check "alert id kept" ok || check "alert id kept" no
echo 1 > "$T/ac/online"; echo Charging > "$T/bat/status"
"$BIN" batwatch >/dev/null
grep -q 'CloseNotification 42$' "$T/log" && check "charger plugged in: alert closed" ok || check "charger plugged in: alert closed" no
[ ! -e "$T/run/battery-notified" ] && check "alert re-armed" ok || check "alert re-armed" no
# Weak charger: plugged in while the status flips, no new alert
: > "$T/log"
for s in Discharging Charging Discharging; do echo "$s" > "$T/bat/status"; "$BIN" batwatch >/dev/null; done
[ ! -s "$T/log" ] && check "weak charger: no repeated alert" ok || check "weak charger: no repeated alert" no
echo 0 > "$T/ac/online"
# The level is now / full like the fili-bar, not the kernel "capacity" (9 % here for 11 % of the current full)
echo 9 > "$T/bat/capacity"; echo Discharging > "$T/bat/status"
echo 435000 > "$T/bat/charge_now"; echo 3870000 > "$T/bat/charge_full"
: > "$T/log"
"$BIN" batwatch >/dev/null
[ ! -s "$T/log" ] && check "11 % of the current full: no alert" ok || check "11 % of the current full: no alert" no
echo 387000 > "$T/bat/charge_now"
"$BIN" batwatch >/dev/null
grep -q '^notify.*10%' "$T/log" && check "alert shows the level of the bar" ok || check "alert shows the level of the bar" no
# Weak charger alert (bar-stats decides): shown, then closed on unplug
: > "$T/log"
"$BIN" charger warn
grep -q '^notify.*-a fili-battery' "$T/log" && check "weak charger alert" ok || check "weak charger alert" no
"$BIN" charger close
grep -q 'CloseNotification 42$' "$T/log" && [ ! -e "$T/run/charger-notified" ] && check "weak charger alert closed" ok || check "weak charger alert closed" no
exit $fail
