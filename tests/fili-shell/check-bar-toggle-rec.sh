#!/bin/sh
# bar-toggle rec (screen recording) against fake wf-recorder / pgrep / pkill / notify-send:
# the end notification offers Open, which opens the recorded file with its default application.
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
BIN="$ROOT/dotfiles/home/.local/bin/bar-toggle"
mkdir -p "$T/bin" "$T/run" "$T/home/.local/bin"
printf '#!/bin/sh\nexit 0\n' > "$T/home/.local/bin/fili-shell"
printf '#!/bin/sh\necho "wf-recorder $*" >> "$FAKE_LOG"\n' > "$T/bin/wf-recorder"
printf '#!/bin/sh\n[ -e "$FAKE_REC" ]\n' > "$T/bin/pgrep"
printf '#!/bin/sh\nrm -f "$FAKE_REC"\n' > "$T/bin/pkill"
printf '#!/bin/sh\necho "notify $*" >> "$FAKE_LOG"\ncase "$*" in *-A*) echo open ;; esac\n' > "$T/bin/notify-send"
printf '#!/bin/sh\necho "xdg-open $*" >> "$FAKE_LOG"\n' > "$T/bin/xdg-open"
printf '#!/bin/sh\n[ "$1" = -f ] && shift\n"$@"\n' > "$T/bin/setsid"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"
chmod +x "$T/bin/"* "$T/home/.local/bin/"*
export PATH="$T/bin:$PATH" HOME="$T/home" XDG_RUNTIME_DIR="$T/run" FAKE_LOG="$T/log" FAKE_REC="$T/recording"
fail=0
check() { if [ "$2" = ok ]; then echo "ok - bar-toggle rec: $1"; else echo "not ok - bar-toggle rec: $1"; fail=1; fi; }

"$BIN" rec; sleep 0
file="$(sed -n 's/^wf-recorder -f //p' "$T/log")"
[ -n "$file" ] && [ "$(cat "$T/run/bar-rec-file")" = "$file" ] && check "start: file noted" ok || check "start: file noted" no
: > "$T/recording"; : > "$T/log"
"$BIN" rec
grep -q -- '-A open=' "$T/log" && grep -q "^xdg-open $file$" "$T/log" && check "stop: Open opens the file with its default application" ok || check "stop: Open opens the file with its default application" no
[ ! -e "$T/run/bar-rec-file" ] && check "stop: note cleared" ok || check "stop: note cleared" no
exit $fail
