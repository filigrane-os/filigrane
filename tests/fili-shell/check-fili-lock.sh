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

# Wrong password: the field shakes (a Translate, so the centring anchor stays) and comes back to its place
if awk '/function onFailed/,/^        }/' "$DIR/LockSurface.qml" | grep -q 'shake.restart()' \
    && grep -q 'transform: Translate { id: nudge }' "$DIR/LockSurface.qml" \
    && grep -A6 'id: shake' "$DIR/LockSurface.qml" | tail -1 | grep -q 'to: 0;'; then ok "the field shakes on a wrong password"; else ko "no shake on a wrong password"; fi

# A sign refused because the password is required now (fili-lock-auth sign check exits 3) says why, not "Wrong sign"
if awk '/id: signCheck/,/function checkSign/' "$DIR/LockState.qml" | grep -q 'code === 3 ? '; then ok "a sign refused for the password says why"; else ko "a sign refused for the password reads \"Wrong sign\""; fi

# Readable whatever the wallpaper: with the veil and the band of LockSurface.qml over a white and a black
# wallpaper, the dimmest text (text_secondary) keeps a 4.5:1 contrast; no text is made translucent
kit=$("$ROOT/scripts/upstream-dir" fili-ui 2>/dev/null)
if [ -f "$kit/demo/theme.json" ]; then
    res=$(python3 -I - "$DIR/LockSurface.qml" "$kit/demo/theme.json" <<'PY'
import json, re, sys
qml = open(sys.argv[1]).read()
veil = float(re.search(r"property real veil: ([0-9.]+)", qml).group(1))
band = float(re.search(r"property real band: ([0-9.]+)", qml).group(1))
theme = json.load(open(sys.argv[2]))["dark"]
rgb = lambda h: [int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)]
mix = lambda a, b, t: [x * (1 - t) + y * t for x, y in zip(a, b)]
def lum(c):
    c = [x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4 for x in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
def contrast(a, b):
    la, lb = sorted((lum(a), lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)
night, secondary = rgb(theme["background"]), rgb(theme["text_secondary"])
worst = 99
for wall in ([1, 1, 1], [0, 0, 0]):
    under = mix(mix(wall, night, veil), night, band)
    worst = min(worst, contrast(secondary, under))
if re.search(r"^\s*opacity:", qml.split("Column {", 1)[1], re.M):
    worst = 0
print("%.2f" % worst)
PY
)
    if python3 -I -c 'import sys; sys.exit(0 if float(sys.argv[1]) >= 4.5 else 1)' "$res"; then ok "texts keep $res:1 on a white or black wallpaper"; else ko "contrast $res:1 below 4.5 on a white or black wallpaper"; fi
else
    ko "fili-ui kit theme not found (contrast check)"
fi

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

# The log tells which locker ran: a sign that does not show after a sleep is either the fallback or the password rule
log="$tmp/state/filigrane/logs/fili-lock.log"
if sed -n 1p "$log" 2>/dev/null | grep -q 'manual: fili-lock in [0-9.]* s, password required: '; then ok "logs a lock by fili-lock"; else ko "no log line for fili-lock"; fi
if sed -n 2p "$log" 2>/dev/null | grep -q 'not ready after 5 s, swaylock (no sign), password required: '; then ok "logs the swaylock fallback and its cause"; else ko "no log line for the fallback"; fi

exit $fail
