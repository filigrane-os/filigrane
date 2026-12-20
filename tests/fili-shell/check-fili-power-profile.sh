#!/bin/sh
# Power mode (fili-power-profile, system/power/fili-power-apply) on a fake sysfs tree: modes written to the CPU energy
# preference and the platform profile, source mode on battery and on mains, a mode kept until the next boot
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FP="$ROOT/dotfiles/home/.local/bin/fili-power-profile" AP="$ROOT/system/power/fili-power-apply"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export FILI_POWER_SYSFS="$T/sys" FILI_POWER_STATE="$T/run/power-profile" FILI_POWER_APPLY="$AP"
for c in 0 1; do
    d="$T/sys/devices/system/cpu/cpu$c/cpufreq"; mkdir -p "$d"
    echo "default performance balance_performance balance_power power" > "$d/energy_performance_available_preferences"
    echo balance_performance > "$d/energy_performance_preference"
done
mkdir -p "$T/sys/firmware/acpi" "$T/sys/class/power_supply/ADP1" "$T/sys/class/power_supply/BAT0"
echo "low-power balanced performance" > "$T/sys/firmware/acpi/platform_profile_choices"; echo balanced > "$T/sys/firmware/acpi/platform_profile"
echo Mains > "$T/sys/class/power_supply/ADP1/type"; echo 0 > "$T/sys/class/power_supply/ADP1/online"; echo Battery > "$T/sys/class/power_supply/BAT0/type"
epp() { cat "$T/sys/devices/system/cpu/cpu$1/cpufreq/energy_performance_preference"; }
fail=0
check() { if eval "$2"; then echo "ok - fili-power-profile: $1"; else echo "not ok - fili-power-profile: $1"; fail=1; fi; }

check "status: available, balanced, not kept" '"$FP" status | jq -e ".v == 1 and .available and .profile == \"balanced\" and (.kept | not) and (.profiles | length) == 3" > /dev/null'
"$AP" auto
check "auto on battery: power-saver on every CPU and the platform profile" '[ "$(epp 0)" = balance_power ] && [ "$(epp 1)" = balance_power ] && [ "$(cat "$T/sys/firmware/acpi/platform_profile")" = low-power ] && [ "$("$FP")" = power-saver ]'
echo 1 > "$T/sys/class/power_supply/ADP1/online"; "$AP" auto
check "auto on mains: balanced" '[ "$(epp 0)" = balance_performance ] && [ "$("$FP")" = balanced ]'
"$FP" set performance
check "set performance: written and kept" '[ "$(epp 1)" = performance ] && [ "$(cat "$T/sys/firmware/acpi/platform_profile")" = performance ] && "$FP" status | jq -e ".profile == \"performance\" and .kept" > /dev/null'
echo 0 > "$T/sys/class/power_supply/ADP1/online"; "$AP" auto
check "a kept mode survives a change of source" '[ "$(epp 0)" = performance ]'
check "set and the helper refuse anything else than the three modes" '! "$FP" set turbo 2> /dev/null && ! "$AP" "x; id" 2> /dev/null && [ "$(epp 0)" = performance ]'
rm -rf "$T/sys/devices" "$T/sys/firmware"
check "without EPP or platform profile: not available, set refused" '"$FP" status | jq -e ".available | not" > /dev/null && ! "$FP" set balanced 2> /dev/null'
exit $fail
