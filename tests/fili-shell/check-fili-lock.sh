#!/bin/sh
# fili-lock (dotfiles/config/fili-lock) and ~/.local/bin/lock:
# - every string of the lock screen has its French translation;
# - lock gives Quickshell the fili-ui kit (~/.local/share/fili-ui/qml);
# - lock uses fili-lock and does not start swaylock once fili-lock reports the lock;
# - lock falls back to swaylock when fili-lock does not lock.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIR="$ROOT/dotfiles/config/fili-lock"
fail=0
ok() { echo "ok - fili-lock: $1"; }
ko() { echo "not ok - fili-lock: $1"; fail=1; }

missing=$(grep -oh 'tr("[^"]*")' "$DIR"/*.qml | sed 's/^tr("//; s/")$//' | sort -u | while IFS= read -r s; do
    python3 -I -c 'import json,sys; sys.exit(0 if sys.argv[2] in json.load(open(sys.argv[1])) else 1)' "$DIR/i18n/fr.json" "$s" || echo "$s"
done)
[ -z "$missing" ] && ok "French catalog covers the lock screen" || ko "untranslated: $missing"

# Once unlocked the process must quit (otherwise lock sees it alive and no longer locks): the unlock starts a
# timer that calls Qt.quit() (Qt.quit() in onLockedChanged left the process running)
if grep -q 'quit.start()' "$DIR/shell.qml" && grep -q 'onTriggered: Qt.quit()' "$DIR/shell.qml"; then ok "quits after the unlock"; else ko "does not quit after the unlock"; fi

# The password field blends into the wallpaper: no background, a neutral border (no accent, no red: error in words)
if grep -q 'color: "transparent"' "$DIR/LockSurface.qml" && ! grep -q 'error: root.error' "$DIR/LockSurface.qml"; then ok "neutral password field without background"; else ko "password field coloured or with a background"; fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home/.config/fili-lock" "$tmp/run"
: > "$tmp/home/.config/fili-lock/shell.qml"
# Fake quickshell: reports the lock when FAKE_LOCK=ok, then lives a moment like a locker
cat > "$tmp/bin/quickshell" <<'EOF'
#!/bin/sh
[ "$FAKE_LOCK" = ok ] && echo locked > "$FILI_LOCK_READY"
echo "$@" > "$FAKE_OUT/quickshell"
echo "$QML_IMPORT_PATH" > "$FAKE_OUT/qml-path"
sleep 1
EOF
printf '#!/bin/sh\necho "$@" > "$FAKE_OUT/swaylock"\n' > "$tmp/bin/swaylock"
printf '#!/bin/sh\nexit 0\n' > "$tmp/bin/swayidle"
chmod +x "$tmp/bin/"*

run_lock() { # run_lock MODE OUT
    mkdir -p "$2"
    rm -f "$tmp/run/fili-lock.pid"
    HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" XDG_STATE_HOME="$tmp/state" PATH="$tmp/bin:$PATH" \
        FAKE_LOCK="$1" FAKE_OUT="$2" sh "$ROOT/dotfiles/home/.local/bin/lock" >/dev/null 2>&1
    sleep 0.3
}

run_lock ok "$tmp/ok"
if [ -f "$tmp/ok/quickshell" ] && [ ! -f "$tmp/ok/swaylock" ]; then ok "locks with fili-lock"; else ko "fili-lock not used, or swaylock started too"; fi
grep -q -- "-p $tmp/home/.config/fili-lock" "$tmp/ok/quickshell" 2>/dev/null && ok "starts the fili-lock config" || ko "quickshell not started on ~/.config/fili-lock"

grep -q "^$tmp/home/.local/share/fili-ui/qml" "$tmp/ok/qml-path" 2>/dev/null && ok "imports the fili-ui kit linked by bootstrap" || ko "QML_IMPORT_PATH does not reach the fili-ui kit"

run_lock fail "$tmp/fail"
[ -f "$tmp/fail/swaylock" ] && ok "falls back to swaylock when fili-lock does not lock" || ko "no swaylock fallback"
[ ! -f "$tmp/run/fili-lock.pid" ] && ok "no stale pid file after the fallback" || ko "pid file left after the fallback"

exit $fail
