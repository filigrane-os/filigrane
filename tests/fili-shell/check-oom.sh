#!/bin/sh
# Applications killed for lack of memory: the log reader of bar-stats (unit tests), then `fili-incident oom` writes an
# incident that follows the format and notifies without offering a GitHub report.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cargo test -q --manifest-path "$ROOT/apps/bar-stats/Cargo.toml" oom >"$T/log" 2>&1 || { echo "not ok - bar-stats: memory kills read from the log"; tail -20 "$T/log"; exit 1; }
echo "ok - bar-stats: memory kills read from the log"
cargo build -q --manifest-path "$ROOT/apps/fili-incident/Cargo.toml" --target-dir "$T/target" >"$T/log" 2>&1 || { tail -20 "$T/log"; exit 1; }
mkdir "$T/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s/sent"\n' "$T" > "$T/bin/notify-send"
printf '#!/bin/sh\n' > "$T/bin/fili-event"
chmod +x "$T/bin/"*
HOME="$T" XDG_STATE_HOME="$T/state" PATH="$T/bin:$PATH" "$T/target/debug/fili-incident" oom chrome 1472
f=$(echo "$T"/state/filigrane/incidents/*.json)
python3 -I "$ROOT/dotfiles/home/.local/bin/fili-api-lint" incident "$f" >"$T/log" 2>&1 || { echo "not ok - fili-incident oom: incident format"; cat "$T/log"; exit 1; }
echo "ok - fili-incident oom: incident format"
if grep -q 'chrome was closed: memory full' "$T/sent" && ! grep -q '^report=' "$T/sent"; then
    echo "ok - fili-incident oom: notification, no GitHub report"
else
    echo "not ok - fili-incident oom: notification, no GitHub report"; cat "$T/sent"; exit 1
fi
# fili-stats about the whole computer (heat): the title does not blame a program called "machine"
HOME="$T" XDG_STATE_HOME="$T/state" PATH="$T/bin:$PATH" "$T/target/debug/fili-incident" usage machine "Too hot."
if grep -qx 'The computer is slowed down' "$T/sent"; then
    echo "ok - fili-incident usage: the whole computer"
else
    echo "not ok - fili-incident usage: the whole computer"; cat "$T/sent"; exit 1
fi
# fili-doctor about the computer itself (the sound): its own title, no GitHub report, once an hour for the same message
HOME="$T" XDG_STATE_HOME="$T/state" PATH="$T/bin:$PATH" "$T/target/debug/fili-incident" system sound "No default output."
HOME="$T" XDG_STATE_HOME="$T/state" PATH="$T/bin:$PATH" "$T/target/debug/fili-incident" system sound "No default output."
n=$(grep -l '"kind": *"system"' "$T"/state/filigrane/incidents/*.json | wc -l)
if grep -qx 'The sound has a problem' "$T/sent" && ! grep -q '^report=' "$T/sent" && [ "$n" = 1 ]; then
    echo "ok - fili-incident system: the sound, once an hour"
else
    echo "not ok - fili-incident system: the sound, once an hour ($n incidents)"; cat "$T/sent"; exit 1
fi

