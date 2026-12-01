#!/bin/sh
# fili-region CLI (list, set, get) and what fili-lang writes for the applications, in an isolated home
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BIN="$ROOT/dotfiles/home/.local/bin"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CONFIG_HOME="$T/home/.config" XDG_STATE_HOME="$T/home/.local/state"
unset WAYLAND_DISPLAY LC_ALL LANG
mkdir -p "$HOME"
KDL="$XDG_CONFIG_HOME/niri/locale.kdl"
fail=0
check() { if eval "$2"; then echo "ok - fili-region: $1"; else echo "not ok - fili-region: $1"; fail=1; fi; }
# a region that exists on this machine (the CI image has en_US at least; without any, the test cannot run)
reg="$(locale -a | sed -n 's/^\([a-z][a-z]*_[A-Z][A-Z]*\)\.\(utf8\|UTF-8\)$/\1/p' | head -1)"
if [ -z "$reg" ]; then echo "ok - fili-region: skipped (no language_COUNTRY locale installed)"; exit 0; fi

check "the formats follow the language by default" '[ -z "$("$BIN/fili-region" get)" ]'
check "list offers the installed locales and none is current" '"$BIN/fili-region" list | jq -e --arg r "$reg.UTF-8" "map(select(.locale == \$r)) | length == 1 and all(.current == false)" > /dev/null'
"$BIN/fili-region" set "$reg"
check "set records the region" '[ "$("$BIN/fili-region" get)" = "$reg.UTF-8" ]'
check "the applications get the formats, without the keyboard" 'for v in LC_TIME LC_NUMERIC LC_MONETARY LC_MEASUREMENT LC_PAPER; do grep -q "^    $v \"$reg.UTF-8\"$" "$KDL" || exit 1; done; ! grep -qi -E "xkb|keyboard" "$KDL"'
check "the language is left alone by the region (no LANG line without a language chosen)" '! grep -q "LANG " "$KDL"'
check "list marks the current region" '"$BIN/fili-region" list | jq -e --arg r "$reg.UTF-8" "map(select(.current)) | .[0].locale == \$r" > /dev/null'
"$BIN/fili-lang" set en > /dev/null
check "changing the language keeps the region" 'grep -q "LC_TIME \"$reg.UTF-8\"" "$KDL" && grep -q "LANG " "$KDL"'
"$BIN/fili-region" set language
check "set language gives the formats back to the language" '[ -z "$("$BIN/fili-region" get)" ] && ! grep -q "LC_TIME" "$KDL"'
check "set refuses a region that is not installed" '! "$BIN/fili-region" set xx_XX 2> /dev/null'
check "zone prints a time zone name" '[ -n "$("$BIN/fili-region" zone)" ]'
# time zone
mkdir -p "$T/zi/Europe" "$T/zi/Asia"
: > "$T/zi/Europe/Paris"; : > "$T/zi/Asia/Tokyo"
printf '#c\ncode\tcoord\tTZ\tcomment\nFR,MC\t+4852+00220\tEurope/Paris\tMost of France\nJP\t+353916+1394441\tAsia/Tokyo\tJapan\n' > "$T/zi/zone1970.tab"
export FILI_ZONEINFO="$T/zi" FILI_LOCALTIME="$T/localtime" FILI_REGION_SUDO=env
# The personal layer of the test, never the one of the repository (zone-set and ntp write to it)
printf 'TIMEZONE="${TIMEZONE:-Europe/Paris}"\n' > "$T/layer.env"
export FILI_LAYER_ENV="$T/layer.env"
ln -s "$T/zi/Europe/Paris" "$T/localtime"
check "zone reads the current time zone" '[ "$("$BIN/fili-region" zone)" = Europe/Paris ]'
check "zones lists the zones of the table with their country and place" '"$BIN/fili-region" zones | grep -q "^Asia/Tokyo	JP	Japan$" && "$BIN/fili-region" zones | grep -q "^Europe/Paris	FR	Most of France$" && "$BIN/fili-region" zones | grep -q "^UTC"'
"$BIN/fili-region" zone-set Asia/Tokyo
check "zone-set changes /etc/localtime (through the privileged command)" '[ "$("$BIN/fili-region" zone)" = Asia/Tokyo ]'
check "zone-set refuses a zone that does not exist, and a path that leaves the folder" '! "$BIN/fili-region" zone-set Mars/Base 2> /dev/null && ! "$BIN/fili-region" zone-set ../../etc/passwd 2> /dev/null && ! "$BIN/fili-region" zone-set /etc/passwd 2> /dev/null && [ "$("$BIN/fili-region" zone)" = Asia/Tokyo ]'
check "zone-set keeps the zone in the personal layer of the test" 'grep -qx "TIMEZONE=\"Asia/Tokyo\"" "$T/layer.env"'
# date and time: network time (a fake chronyd), automatic time zone (a fake answer of the network)
mkdir -p "$T/sv/chronyd"
cat > "$T/apply" << APPLY
#!/bin/sh
echo "\$*" >> "$T/apply.log"
case "\$1 \$2" in "ntp on") ln -sfn "$T/sv/chronyd" "$T/ntp" ;; "ntp off") rm -f "$T/ntp" ;; esac
APPLY
chmod +x "$T/apply"
export FILI_TIME_APPLY="$T/apply" FILI_NTP_LINK="$T/ntp" FILI_NTP_SV="$T/sv/chronyd"
check "time reports the settings as JSON" '"$BIN/fili-region" time | jq -e ".zone == \"Asia/Tokyo\" and .auto_zone == false and .ntp == false and .ntp_available" > /dev/null'
"$BIN/fili-region" ntp on
check "ntp on turns network time on" '[ "$("$BIN/fili-region" ntp)" = on ] && grep -qx "NTP=\"yes\"" "$T/layer.env"'
check "time-set is refused while network time is on" '! "$BIN/fili-region" time-set "2026-12-24 18:30" 2> /dev/null && ! grep -q "^set" "$T/apply.log"'
"$BIN/fili-region" ntp off
check "ntp off is kept in the personal layer" '[ "$("$BIN/fili-region" ntp)" = off ] && grep -qx "NTP=\"no\"" "$T/layer.env"'
check "time-set refuses what is not a date" '! "$BIN/fili-region" time-set "tomorrow; reboot" 2> /dev/null'
"$BIN/fili-region" time-set "2026-12-24 18:30"
check "time-set passes the date to the helper" 'grep -qx "set 2026-12-24 18:30" "$T/apply.log"'
printf 'Europe/Paris\n' > "$T/answer"
export FILI_ZONE_URL="file://$T/answer"
"$BIN/fili-region" auto-check
check "auto-check does nothing while the automatic time zone is off" '[ "$("$BIN/fili-region" zone)" = Asia/Tokyo ]'
"$BIN/fili-region" auto on > /dev/null
check "auto on is kept in region.toml and sets the zone of the network" 'grep -qx "auto_zone = true" "$XDG_CONFIG_HOME/filigrane/region.toml" && [ "$("$BIN/fili-region" zone)" = Europe/Paris ]'
check "the automatic zone is not written to the personal layer" 'grep -qx "TIMEZONE=\"Asia/Tokyo\"" "$T/layer.env"'
printf '../../etc/passwd\n' > "$T/answer"
check "auto-check refuses an answer that is not a zone" '! "$BIN/fili-region" auto-check 2> /dev/null && [ "$("$BIN/fili-region" zone)" = Europe/Paris ]'
"$BIN/fili-region" auto off
check "auto off" '[ "$("$BIN/fili-region" auto)" = off ] && "$BIN/fili-region" time | jq -e ".auto_zone == false" > /dev/null'
exit $fail
