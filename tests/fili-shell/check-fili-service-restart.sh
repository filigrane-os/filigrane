#!/bin/bash
# fili-service-restart: the right runit service restarted, result notified, sudo refusal falls back to pkexec (fakes)
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
S="$ROOT/dotfiles/home/.local/bin/fili-service-restart"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
check() { if eval "$2"; then echo "ok - fili-service-restart: $1"; else echo "not ok - fili-service-restart: $1"; fail=1; fi; }
mkdir -p "$T/bin"
printf '#!/bin/sh\necho "sudo $*" >> "%s/log"\n[ -z "$FAKE_SUDO_FAIL" ]\n' "$T" > "$T/bin/sudo"
printf '#!/bin/sh\necho "pkexec $*" >> "%s/log"\n[ -z "$FAKE_PKEXEC_FAIL" ]\n' "$T" > "$T/bin/pkexec"
printf '#!/bin/sh\necho "notify $*" >> "%s/log"\n' "$T" > "$T/bin/notify-send"
printf '#!/bin/sh\n[ -n "$FAKE_BT_OFF" ] || echo "Powered: yes"\n' > "$T/bin/bluetoothctl"
# audio: wireplumber killed and started again by the guard, a playback of silence that may hang
for c in pkill pgrep wpctl; do printf '#!/bin/sh\nexit 0\n' > "$T/bin/$c"; done
printf '#!/bin/sh\ncat >/dev/null\n[ -z "$FAKE_STUCK" ] || exit 124\n' > "$T/bin/pacat"
chmod +x "$T"/bin/*
run() { : > "$T/log"; PATH="$T/bin:$PATH" "$S" "$@" >/dev/null 2>&1; }

run wifi; check "wifi restarts iwd" "grep -q 'sudo -n sv restart iwd' $T/log"
run bluetooth; check "bluetooth restarts bluetoothd" "grep -q 'sudo -n sv restart bluetoothd' $T/log"
FAKE_SUDO_FAIL=1 run wifi; check "sudo refused: pkexec" "grep -q 'pkexec sv restart iwd' $T/log"
FAKE_SUDO_FAIL=1 FAKE_PKEXEC_FAIL=1 run wifi; rc=$?
check "both refused: critical notification" "grep -q 'notify.* -u critical' $T/log"
run nonsense; check "unknown target refused" "[ $? -eq 2 ] || ! grep -q sv $T/log"
states() { PATH="$T/bin:$PATH" FILI_RESTART_TRIES=1 "$S" --progress bluetooth 2>/dev/null | tr '\n' ' '; }
: > "$T/log"; out=$(states)
check "progress: restarting, waiting, ready" '[ "$out" = "restarting waiting ready " ]'
check "progress: no notification" "! grep -q notify $T/log"
out=$(FAKE_BT_OFF=1 states); check "progress: not usable -> offline" '[ "$out" = "restarting waiting offline " ]'
out=$(FAKE_SUDO_FAIL=1 FAKE_PKEXEC_FAIL=1 states); check "progress: restart refused -> failed" '[ "$out" = "restarting failed " ]'
audio() { PATH="$T/bin:$PATH" FILI_RESTART_TRIES=1 "$S" --progress audio 2>/dev/null | tr '\n' ' '; }
out=$(audio); check "progress: audio that plays -> ready" '[ "$out" = "restarting waiting ready " ]'
out=$(FAKE_STUCK=1 audio); check "progress: audio listed but stuck -> offline" '[ "$out" = "restarting waiting offline " ]'
exit $fail
