#!/bin/sh
# menu › Capture › Screen recording is Cassette's: it starts and stops with the same command, and says when it cannot.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home"
printf '#!/bin/sh\necho "fili-recorder $*" >> "$FAKE_LOG"\n[ ! -e "$FAKE_FAIL" ]\n' > "$T/bin/fili-recorder"
printf '#!/bin/sh\necho "notify $*" >> "$FAKE_LOG"\n' > "$T/bin/notify-send"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" HOME="$T/home" XDG_RUNTIME_DIR="$T" FAKE_LOG="$T/log" FAKE_FAIL="$T/fail" LANG=C LC_ALL=C
fail=0
check() { if [ "$2" = ok ]; then echo "ok - menu screen recording: $1"; else echo "not ok - menu screen recording: $1"; fail=1; fi; }
"$ROOT/dotfiles/home/.local/bin/menu" capture "Screen recording" >/dev/null 2>&1
check "Cassette toggles the whole screen" "$(grep -qx 'fili-recorder toggle --screen screen' "$T/log" && ! grep -q '^notify' "$T/log" && echo ok)"
: > "$T/log"; : > "$FAKE_FAIL"
"$ROOT/dotfiles/home/.local/bin/menu" capture "Screen recording" >/dev/null 2>&1
check "a failure is notified" "$(grep -q '^notify' "$T/log" && echo ok)"
exit $fail
