#!/bin/sh
# Sismographe, the pinned version (its unit tests run in its own CI): a made-up history where `looper` keeps a core busy:
# `findings` names it, `check` turns it into one incident that follows the format, once, without a GitHub report.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "not ok - $1"; shift; cat "$@" 2>/dev/null; exit 1; }
# The pinned version (or FILI_SRC_FILI_STATS); its core crate alone, the window needs Qt
stats=$("$ROOT/scripts/upstream-dir" fili-stats) || fail "fili-stats: pinned source"
for m in "$stats/core" "$ROOT/apps/fili-incident"; do
    a=$(basename "$m")
    cargo build -q --manifest-path "$m/Cargo.toml" --target-dir "$T/target" >"$T/log" 2>&1 || fail "$a: build" "$T/log"
done
mkdir -p "$T/bin" "$T/state/filigrane/fili-stats"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >> "%s/sent"\n' "$T" > "$T/bin/notify-send"
printf '#!/bin/sh\n' > "$T/bin/fili-event"
chmod +x "$T/bin/"*
export HOME="$T" XDG_STATE_HOME="$T/state" PATH="$T/target/debug:$T/bin:$PATH"
D="$T/state/filigrane/fili-stats"
# One sample per 30 s over the last 40 minutes, split by UTC day like the collector does
now=$(date +%s)
t=$((now - 2400))
while [ "$t" -le "$now" ]; do
    f="$D/$(date -u -d "@$t" +%F).log"
    [ -s "$f" ] || printf 'H 1 100 0\n' > "$f"
    printf 'E %s version a:looper 1.2.0\nT %s 30000 1\nM 3000 24000 1 0 0 0 0 0 0 0 0 0 0 0\nG a looper 2950 1000 0 0 0 0 1 0\nG a quiet 3 1000 0 0 0 0 1 0\n' "$t" "$t" >> "$f"
    t=$((t + 30))
done
fili-stats findings > "$T/out"
grep -q '^! looper .*busy' "$T/out" && ! grep -q quiet "$T/out" || fail "fili-stats findings" "$T/out"
echo "ok - fili-stats findings: the busy application only"
fili-stats compare looper | grep -q '^1.2.0' || fail "fili-stats compare: versions"
echo "ok - fili-stats compare: versions"
# As the collector starts it: the children of `check` must still be able to wait for their own
fili-stats check
fili-stats check
i=0
while [ ! -s "$T/sent" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
set -- "$T"/state/filigrane/incidents/*.json
[ $# = 1 ] || fail "fili-stats check: one incident, got $#"
python3 -I "$ROOT/dotfiles/home/.local/bin/fili-api-lint" incident "$1" >"$T/log" 2>&1 || fail "fili-stats check: incident format" "$T/log"
grep -q 'looper uses a lot of resources' "$T/sent" && ! grep -q '^report=' "$T/sent" || fail "fili-stats check: notification" "$T/sent"
echo "ok - fili-stats check: one incident, no GitHub report"
